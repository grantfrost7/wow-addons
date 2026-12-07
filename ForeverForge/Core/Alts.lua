--[[---------------------------------------------------------------------------
    ForeverForge - Core/Alts.lua

    F.Alts: everything the suite knows about your other characters, asked
    one way. Modules never read the saved data themselves; they ask here
    (nil-checked, so they still run on an older core):

        if F.Alts and F.Alts.Who then local w = F.Alts:Who(itemID) ... end

    Where it comes from: this account's characters (Core/Inventory.lua's
    counts plus Core/AltStore.lua's records), and your linked accounts'
    (Core/Accounts.lua - counts only, tagged with the account's name).
    One merged view per character, rebuilt when something is read or synced
    (FG_ALTS_CHANGED), never while a tooltip is being drawn.

    Scope: everything follows the faction you're playing - the other
    faction's characters only show where something asks for "all". Each
    character can be left out (Include), one per faction can be the bank
    (only a name tag: "Brandy Mae (Bank)"), and gear for an alt counts up
    to its level window above its level.

    Freshness: every alt fact has the age of its own read (Age, AgeText);
    you never do. Old ages tint red (alts.staleDays). Unknown is never
    yes: a character whose gear, skills or level were never read gets "can't
    tell", never an arrow or a route.

    Settings (core, account-wide; Core/Init.lua registers them, these are
    the fallbacks): alts.enabled, alts.staleDays, alts.detailKey,
    alts.levelWindow, alts.includeDays. Per character, in
    ForeverForgeAltsDB.meta[key]: include, bank, color, levelWindow, stats.
    The focus alt is per playing character: ForeverForgeCharDB.altFocus.

    Where an item should go (for Bags and Auction):
        F.Alts:AddIntent(itemID, toKey, source)   bought for an alt (Auction's
            "shopping for"); account-wide in ForeverForgeAltsDB.intents,
            gone after 7 days. PeekIntent(itemID) -> toKey, source, at;
            TakeIntent(itemID) -> toKey, source (and removes it).
        F.Alts:Destination(item, opts) -> toKey, reason, detail, rule: the
            one included same-faction alt an item goes to (never you, never
            when it can't be mailed, never on "can't tell"). Rules by
            priority: "intent" 89 (bought for), "upgrade" 88 (best gain
            within the level window; an upgrade for you stays with you),
            then whatever modules add with RegisterDestinationRule(name,
            priority, fn). Destinations(item, opts): every answer, ranked
            (bought-for answers only with opts.intents). "unknown" while
            the item, or an alt's worn gear, is still loading: ask again.
        F.Alts:MatsFor(key, opts) -> { [itemID] = skillLine }: what that
            character's crafting professions use (Core/ProfMats.lua plus the
            recipes Training saved from its windows). Gathering uses nothing.
            ProfessionsForItem(itemID) -> { {skillLine, name}, ... };
            CraftersFor(item, opts) -> the alts whose professions use it.
        F.Alts:LearnersFor(item, opts) -> the alts who can learn a recipe
            item (its profession, their skill, the skill it needs);
            opts.knows also lists the ones that know it already, last.

    Linked accounts (Core/Accounts.lua): counts always; with sync v2 also
    each character's gear, level, professions, mail and auctions, every part
    with the age of its own read. Their rows keep countsOnly (never
    forgotten from here, bags/bank ages are "counts") and get synced = true
    when details came along.

    "Mail me" requests (plan MAIL-07): F.Alts:AddRequest{ from, to, items,
    source, note } - "Brandy Mae, send me 2 Coarse Stone". Account-wide in
    ForeverForgeAltsDB.requests, gone after 14 days or once sent (Core/
    Mail.lua takes them off as the letter goes, and says what's asked at
    the giver's mailbox). Requests(opts), RemoveRequest(from, to, item).

    More about each character (wave 4; each "nil" when never read, every
    answer with the age of its read): GearOn / GearCount (weapons and armor
    by item string), UpgradesForMe, UpgradeCandidates (with why an alt
    can't have it), WornFor, UseCheck, BagSizes / BiggerBagFor, SkillRank /
    WeaponSkill, LockNeed / Openers, EnchantersFor, Guild, Durability,
    Hearth, Position, Lockouts, Played, FlightPaths / KnowsFlight,
    Currencies / CurrencyHolders, CollectionScope / MountOwners, Social /
    IgnoreMissing / CopyIgnores, GoldHistory / GoldChange, Missed, Waiting,
    BestProfession, SkillUpMats, RecipesToLearn, DisenchantSkill /
    Disenchanters / DisenchantValue (dust against the AH, with Auction),
    QuestNeeds, Wants, AccountBank, GuildBanks, Ammo. Roles
    (Role, Roles, SetRole, WithRole: main, bank, de, crafter), stat edits
    for an alt (Stats, SetStats), the focus picker's rows (FocusChoices,
    FocusLabel), the age banner (AgeBanner, BannerText), "Don't suggest
    for alts" (NoSuggest, SetNoSuggest). More Destination rules: "altquest"
    74, "altde" 64 (once the probe confirms the skill table; with Auction,
    never when the AH pays more than the dust), "altammo"
    63, "altrecipe" 21, "altconsumable" 20 - each off with alts.rule.<name>.
    D:/AddonVersions/AltAware/API_wave4_coredata.md lists them all.

    Who you're mailing or trading right now (never saved, never the focus):
    F.Alts:SetRecipient(key | nil, "mailing" | "trading"), Recipient() ->
    key, how. Mass Mail & Trade says so; the event is FG_ALT_RECIPIENT.

    Events (F.Registry): FG_ALTS_CHANGED(key, section),
    FG_ALT_FOCUS_CHANGED(value), FG_ALT_FORGOTTEN(key),
    FG_ALT_RENAMED(old, new), FG_ALT_SETTINGS_CHANGED(key, what),
    FG_ALT_RECIPIENT(key | nil, how). FG_ALT_RENAMED also fires once when
    this character's key, saved for a moment under its first name only
    ("Walord-Realm", the surname not read yet), settles on the full one.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local AS = F.AltStore
local Alts = {}
F.Alts = Alts

-- Settings fallbacks (Walord's decisions, 10-11).
local DEFAULTS = {
    ["alts.enabled"] = false, ["alts.staleDays"] = 7, ["alts.detailKey"] = "shift",
    ["alts.levelWindow"] = 5, ["alts.includeDays"] = 30,
}

local LEVEL_WINDOW_MAX = 60
local LINKED_CHECK = 30          -- seconds between looks at the linked accounts

-- Why a character can't be sent something, in words for muted text.
Alts.REASON_TEXT = {
    self = "you", faction = "other faction, can't mail", realm = "other realm",
    soulbound = "soulbound", quest = "quest item", hardcore = "hardcore, dead",
    selffound = "self-found", ruleset = "other ruleset", unknown = "can't tell yet",
    level = "level too low", class = "other class", armor = "can't wear that armor",
    weapon = "can't use that weapon", pickup = "binds when picked up",
}

-- The sections Age() knows: where each one's stamp lives.
local INV_STAMP = { bags = "bagsStamp", keys = "bagsStamp", bank = "bankStamp" }

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

local function opt(path)
    local fallback = DEFAULTS[path]
    local C = F.Config
    if not (C and C.GetStore) then return fallback end
    local v = C:GetStore("core"):Get(path, fallback)
    if v == nil then return fallback end
    return v
end

local function broadcast(event, ...)
    local R = F.Registry
    if R and R.Broadcast then R:Broadcast(event, ...) end
end

local function myFaction() return call(UnitFactionGroup, "player") end

local function stripRealm(key) return (string.gsub(tostring(key or ""), "%-[^%-]*$", "")) end

------------------------------------------------------------------- Views

-- key -> merged view of one character; rebuilt as a whole when anything
-- changes (`dirty`). Views share the saved count tables: read-only.
local views
local dirty = true
local rebuildViews          -- (below) the views alone, without the answers that outlive them
local upgradeCache = {}     -- key -> { [link] = result }
local linkedSig             -- the linked accounts as last seen

-- Who's rows by its options, kept until something changes (or a minute
-- goes by: Include follows the days since each character was seen), so a
-- tooltip doesn't sort the roster each time it's drawn.
local whoRows, whoRowsAt = {}, 0

-- Destination's candidates and MatsFor's sets, kept the same way.
local destRows, destRowsAt = nil, 0
local matsCache = {}
local questCache = {}       -- QuestNeeds' answers by item

-- List's rows by its options (read-only, shared by the calls here), kept
-- like Who's: until the views are rebuilt, a setting moves, or a minute
-- goes by (Include follows the days since each character was seen).
local listCache, listCacheAt, listCacheMe = {}, 0, nil

-- Indexes that outlive a rebuild of the views: each is dropped only when
-- what it was built from changes (markDirty below), and checks its own
-- source table too. questIndex: key -> { src (that view's quests table),
-- [itemID] = { entries } }. equipIDs: a view's worn-items table -> {
-- [itemID] = copies worn }. training: every Training record, once.
local questIndex = {}
local equipIDs = setmetatable({}, { __mode = "k" })
local training

-- The answers every rebuild of the views makes stale (cheap to ask again).
local function dropViewAnswers()
    wipe(whoRows)
    wipe(listCache)
    destRows = nil
    wipe(questCache)
end

-- What a change to each part can make stale besides the views, so a loot
-- (your "bags") or a letter to an alt ("pending") doesn't throw away what
-- took long to work out. Parts read live and never summed into the views
-- ("light") don't rebuild them either: the view takes the new value in
-- place.
local LIGHT = { pending = true, mail = true, ah = true, requests = true, cooldowns = true, intents = true,
    missed = true }
local UPGRADE_INPUTS = { equip = true, level = true, stats = true, skills = true, prof = true }
-- Parts nothing below is worked out from (counts, money, places and facts
-- read live from the views): only the views are rebuilt.
local VIEWS_ONLY = { bags = true, bank = true, inventory = true, keys = true, gear = true, money = true,
    free = true, rules = true, rep = true, repair = true, guild = true, bind = true, dur = true, lockouts = true,
    social = true, taxi = true, currency = true, mounts = true, played = true, accountBank = true,
    guildBank = true, macros = true }
-- Changes to the whole picture: every cache goes.
local EVERYTHING = { linked = true, forgotten = true, renamed = true }

local function dropUpgrades(key)
    if key == nil then wipe(upgradeCache) return end
    upgradeCache[key] = nil
    local to = AS.Resolve and AS.Resolve(key)
    if to and to ~= key then upgradeCache[to] = nil end
end

local function dropMats(key)
    if key == nil then wipe(matsCache) return end
    local to = AS.Resolve and AS.Resolve(key) or key
    for _, k in ipairs({ key, to }) do
        matsCache[k] = nil
        matsCache[k .. "|c"] = nil
    end
end

local function dropQuests(key)
    if key == nil then wipe(questIndex) return end
    questIndex[key] = nil
    local to = AS.Resolve and AS.Resolve(key)
    if to then questIndex[to] = nil end
end

local function scheduleRebuild()
    if C_Timer and C_Timer.After and not Alts.rebuildQueued then
        Alts.rebuildQueued = true
        C_Timer.After(0, function()
            Alts.rebuildQueued = nil
            if dirty then rebuildViews() end
        end)
    end
end

-- A light part of one character's record, copied into its view as it is
-- now (Rebuild copies module parts the same way). False when there's no
-- view to patch: then the whole thing is rebuilt.
local function patchView(key, section)
    if dirty or not views or type(key) ~= "string" then return false end
    local v = views[key]
    local d = AS.DB()
    local r = d and d.chars and d.chars[key]
    if not v or type(r) ~= "table" or v.countsOnly then return false end
    -- (A part Inventory also fills is never light: it would win there.)
    v[section] = r[section]
    if type(r.at) == "table" then v.at = r.at end
    if type(r.est) == "table" then v.est = r.est end
    -- (Saving your own part says you were seen now: the roster's rows
    -- carry that.)
    if r.seen ~= nil and r.seen ~= v.seen then
        v.seen = r.seen
        dropViewAnswers()
    end
    return true
end

--- Something changed: section (and whose, key) says what, so only what
--- rests on it is worked out again. No section: everything.
local function markDirty(section, key)
    if section ~= nil and LIGHT[section] then
        -- Requests, intents and missed play aren't in the views at all.
        if section == "requests" or section == "intents" or section == "missed" then return end
        if key ~= nil and patchView(key, section) then return end
        -- No view to patch (a rebuild is already queued, or none yet): the
        -- views are rebuilt, but nothing long-lived is worked out from
        -- these parts, so every answer stays.
        dirty = true
        dropViewAnswers()
        scheduleRebuild()
        return
    end
    dirty = true
    dropViewAnswers()
    if section == nil or EVERYTHING[section] or key == nil and section ~= "recipes" then
        wipe(upgradeCache)
        wipe(matsCache)
        wipe(questIndex)
        wipe(equipIDs)
        training = nil
    elseif UPGRADE_INPUTS[section] then
        dropUpgrades(key)
        if section == "equip" then wipe(equipIDs) end
    elseif section == "profs" then
        dropMats(key)
    elseif section == "recipes" then
        -- Training's records (any character's) moved: every set goes.
        training = nil
        wipe(matsCache)
    elseif section == "quests" then
        dropQuests(key)
    elseif not VIEWS_ONLY[section] then
        -- A part not known here: that character's answers go, to be safe.
        dropUpgrades(key)
        dropMats(key)
        dropQuests(key)
        wipe(equipIDs)
    end
    scheduleRebuild()
end

-- The fields copied from Inventory's record and from the AltsDB record.
local INV_FIELDS = { "name", "realm", "faction", "class", "money", "stamp", "bags", "keys", "bank",
    "bagsStamp", "bagsEst", "bankStamp", "guid", "epoch" }
local CHAR_FIELDS = { "guid", "prevKeys", "firstSeen", "seen", "race", "level", "xp", "xpMax", "rested",
    "resting", "logoutAt", "rules", "at", "est", "free", "equip", "prof", "profs" }

local function linkedHidden(r)
    -- After launch, a linked account's records from the beta are gone too
    -- (its own core clears them; the sync just hasn't said so yet).
    if AS.Epoch() ~= "live" then return false end
    local t = type(r) == "table" and (r.stamp or r.bankStamp)
    return type(t) ~= "number" or t < AS.Launch()
end

-- Build every character's merged view. Runs after a change, not on hover.
rebuildViews = function()
    dirty = false
    local out = {}
    local inv = AS.Inventory() or {}
    local d = AS.DB()
    local chars = d and d.chars or {}
    local me = F.PlayerKey()

    local function view(key)
        local v = out[key]
        if not v then
            v = { key = key }
            out[key] = v
        end
        return v
    end

    for key, r in pairs(inv) do
        if type(key) == "string" and type(r) == "table" then
            local v = view(key)
            for _, f in ipairs(INV_FIELDS) do v[f] = r[f] end
        end
    end
    for key, r in pairs(chars) do
        if type(key) == "string" and type(r) == "table" then
            local v = view(key)
            for _, f in ipairs(CHAR_FIELDS) do
                if r[f] ~= nil then v[f] = r[f] end
            end
            -- Module sections (SetSection) ride along under their own names.
            for k, x in pairs(r) do
                if v[k] == nil and not AS.RESERVED[k] then v[k] = x end
            end
            for _, f in ipairs({ "name", "realm", "faction", "class" }) do
                if v[f] == nil then v[f] = r[f] end
            end
        end
    end
    -- Linked accounts: counts, and with sync v2 the details too (gear,
    -- level, professions, mail, auctions... each with its own read stamp).
    local ACC = F.Accounts
    if ACC and ACC.Characters then
        for _, c in ipairs(call(ACC.Characters, ACC) or {}) do
            local key, r = c.key, c.record
            if type(key) == "string" and type(r) == "table" and not out[key] and not linkedHidden(r) then
                local v = view(key)
                for _, f in ipairs(INV_FIELDS) do v[f] = r[f] end
                -- The v1 sync carries no bag stamp: last online stands in
                -- for it, as an estimate (as for this account's old records).
                if v.bagsStamp == nil and type(v.stamp) == "number" and type(v.bags) == "table" then
                    v.bagsStamp, v.bagsEst = v.stamp, true
                end
                v.account = c.account
                -- Still "counts only" for what that means here: never
                -- forgotten from this account, its bags' ages are the sync's.
                v.countsOnly = true
                local s = c.sections
                if type(s) == "table" then
                    for _, f in ipairs(CHAR_FIELDS) do
                        if s[f] ~= nil and f ~= "guid" and f ~= "prevKeys" and f ~= "firstSeen" then v[f] = s[f] end
                    end
                    for k, x in pairs(s) do
                        if v[k] == nil and not AS.RESERVED[k] then v[k] = x end
                    end
                    v.synced = true
                end
            end
        end
    end
    for key, v in pairs(out) do
        v.isMe = key == me
        v.seen = v.seen or v.stamp
        v.name = (type(v.name) == "string" and v.name ~= "") and v.name or stripRealm(key)
        if type(v.at) ~= "table" then v.at = {} end
        if type(v.est) ~= "table" then v.est = {} end
        v.meta = d and type(d.meta[key]) == "table" and d.meta[key] or nil
    end
    views = out
    dropViewAnswers()
    return out
end

--- Build every view again and forget every answer worked out from them
--- (the public Rebuild: a caller asking for it wants it all fresh).
function Alts:Rebuild()
    wipe(upgradeCache)
    wipe(matsCache)
    wipe(questIndex)
    wipe(equipIDs)
    training = nil
    return rebuildViews()
end

local function allViews()
    if dirty or not views then rebuildViews() end
    return views
end

local function viewOf(key)
    if type(key) ~= "string" then return nil end
    local v = allViews()[key]
    if not v and AS.Resolve then
        local to = AS.Resolve(key)
        if to ~= key then v = allViews()[to] end
    end
    return v
end

------------------------------------------------------------- The basics

--- The master switch ("Alt-aware features").
function Alts:Enabled() return opt("alts.enabled") ~= false end

--- This character's key.
function Alts:Me() return F.PlayerKey() end

--- One character's merged record (counts, saved sections, settings), or
--- nil. Read-only: it shares the saved tables.
function Alts:Get(key) return viewOf(key) end

--- Is this character counted (its Include box)? Unset: characters seen in
--- the last alts.includeDays days. You always are.
function Alts:IsIncluded(key)
    if key == F.PlayerKey() then return true end
    local m = AS.Meta(key)
    if m and m.include ~= nil then return m.include and true or false end
    -- The bank character is the one played least: marking it Bank keeps it
    -- counted (an explicit Include box still wins).
    if m and m.bank then return true end
    local v = viewOf(key)
    if not v then return false end
    local days = tonumber(opt("alts.includeDays")) or 30
    if days <= 0 then return true end
    local seen = tonumber(v.seen)
    return seen ~= nil and (F.Now() - seen) <= days * 86400
end

function Alts:SetIncluded(key, on)
    local m = AS.Meta(key, true)
    if not m then return end
    m.include = on and true or false
    markDirty()
    broadcast("FG_ALT_SETTINGS_CHANGED", key, "include")
end

--- The bank character of a faction (yours when left out), or nil.
function Alts:Bank(faction)
    faction = faction or myFaction()
    local d = AS.DB()
    if not d then return nil end
    for key, m in pairs(d.meta) do
        if type(m) == "table" and m.bank then
            local v = viewOf(key)
            if v and (v.faction == faction or (v.faction == nil and faction == nil)) then return key end
        end
    end
    return nil
end

--- Make `key` its faction's bank (the old one is unchecked), or with
--- SetBank(key, false) / SetBank(nil, faction) leave the faction without one.
function Alts:SetBank(key, on, faction)
    local d = AS.DB()
    if not d then return end
    if key == nil then
        -- SetBank(nil, faction)
        faction = on or faction or myFaction()
        local old = self:Bank(faction)
        if old and d.meta[old] then d.meta[old].bank = nil end
        markDirty()
        broadcast("FG_ALT_SETTINGS_CHANGED", old, "bank")
        return
    end
    local v = viewOf(key)
    local fac = v and v.faction or faction
    if on == false then
        if d.meta[key] then d.meta[key].bank = nil end
    else
        for k, m in pairs(d.meta) do
            if k ~= key and type(m) == "table" and m.bank then
                local kv = viewOf(k)
                if not kv or kv.faction == fac then m.bank = nil end
            end
        end
        AS.Meta(key, true).bank = true
    end
    markDirty()
    broadcast("FG_ALT_SETTINGS_CHANGED", key, "bank")
end

function Alts:IsBank(key)
    local m = AS.Meta(key)
    return m and m.bank and true or false
end

--- Levels above a character's own that gear for it still counts (its own
--- setting, else alts.levelWindow). 0: only gear it can wear now.
function Alts:LevelWindow(key)
    local m = AS.Meta(key)
    local n = m and tonumber(m.levelWindow)
    if n == nil then n = tonumber(opt("alts.levelWindow")) or 5 end
    return math.max(0, math.min(LEVEL_WINDOW_MAX, math.floor(n)))
end

--- This character's own level window, or nil when it follows the global
--- value (for the settings page).
function Alts:LevelWindowOverride(key)
    local m = AS.Meta(key)
    local n = m and tonumber(m.levelWindow)
    if n == nil then return nil end
    return math.max(0, math.min(LEVEL_WINDOW_MAX, math.floor(n)))
end

--- n for this character only, or nil to follow the global value.
function Alts:SetLevelWindow(key, n)
    local m = AS.Meta(key, true)
    if not m then return end
    n = tonumber(n)
    m.levelWindow = n and math.max(0, math.min(LEVEL_WINDOW_MAX, math.floor(n))) or nil
    upgradeCache[key] = nil
    -- (The roster's rows carry each level window.)
    dropViewAnswers()
    broadcast("FG_ALT_SETTINGS_CHANGED", key, "levelWindow")
end

--- This character's own border color { r, g, b }, or nil.
function Alts:Color(key)
    local m = AS.Meta(key)
    local c = m and m.color
    if type(c) == "table" and tonumber(c[1]) then return { r = c[1], g = c[2], b = c[3], c[1], c[2], c[3] } end
    return nil
end

function Alts:SetColor(key, r, g, b)
    local m = AS.Meta(key, true)
    if not m then return end
    if type(r) == "table" then r, g, b = r.r or r[1], r.g or r[2], r.b or r[3] end
    if tonumber(r) and tonumber(g) and tonumber(b) then
        m.color = { tonumber(r), tonumber(g), tonumber(b) }
    else
        m.color = nil
    end
    markDirty()
    broadcast("FG_ALT_SETTINGS_CHANGED", key, "color")
end

--------------------------------------------------------------- Reachable

local function ruleOf(v, k) return type(v.rules) == "table" and v.rules[k] or nil end

-- The item's own half of CanReach, the same for every alt: true, or false
-- and "soulbound" / "quest", or nil, "unknown" while its info loads.
local function itemReach(fromKey, item)
    local link = item
    if type(item) == "table" then
        if item.bound then return false, "soulbound", "bound" end
        if item.bag and item.slot and fromKey == F.PlayerKey() then
            local get = (C_Container and C_Container.GetContainerItemInfo) or F.API.GetContainerItemInfo
            local info = call(get, item.bag, item.slot)
            if type(info) == "table" and info.isBound then return false, "soulbound", "bound" end
        end
        link = item.link or item.itemID or item.id
    end
    if link == nil then return true end
    local ok, name, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(F.API.GetItemInfo, link)
    if not ok or not name then return nil, "unknown" end
    -- Bind on pickup: a copy in your bags is bound; one only looked at
    -- (a loot window, the AH, a link) binds when picked up (third value).
    if bindType == 1 then return false, "soulbound", "pickup" end
    if bindType == 4 then return false, "quest" end
    return true
end

--- Can `fromKey` (you when nil) send `item` to `toKey`? ok, or false and
--- why ("self", "faction", "realm", "soulbound", "quest", "hardcore",
--- "selffound", "ruleset"), or nil, "unknown" when it can't be told. For
--- "soulbound" a third value says which: "bound" (that copy is) or
--- "pickup" (bind on pickup, not picked up yet).
--- `item`: an ID, link, or { link, bound, bag, slot } (bag/slot: one of
--- your own bag slots, read for "soulbound").
function Alts:CanReach(fromKey, toKey, item)
    fromKey = fromKey or F.PlayerKey()
    if fromKey == toKey then return false, "self" end
    local to = viewOf(toKey)
    if not to then return nil, "unknown" end
    local from = viewOf(fromKey)
    local fromFaction = from and from.faction or (fromKey == F.PlayerKey() and myFaction()) or nil
    if fromFaction and to.faction and fromFaction ~= to.faction then return false, "faction" end
    local fromRealm = from and from.realm or (fromKey == F.PlayerKey() and F.RealmKey()) or nil
    if fromRealm and to.realm and not F.SameRealm(fromRealm, to.realm) then return false, "realm" end
    if ruleOf(to, "hc") and ruleOf(to, "dead") then return false, "hardcore" end
    if ruleOf(to, "sf") or (from and ruleOf(from, "sf")) then return false, "selffound" end
    if from and (ruleOf(from, "hc") and true or false) ~= (ruleOf(to, "hc") and true or false)
        and type(from.rules) == "table" and type(to.rules) == "table" then
        return false, "ruleset"
    end
    if item == nil then return true end
    return itemReach(fromKey, item)
end

------------------------------------------------------------------ Roster

--- Characters as rows. opts:
---   faction          "mine" (default) or "all"
---   includeMe        your own row too (first)
---   includeExcluded  characters whose Include is off too
---   accounts         linked accounts' characters (default true)
---   mailableOnly     only those you can mail
---   sort             "seen" (default), "name", "level"
---   max              at most this many
--- row: { key, name, display, class, level, faction, realm, account, isMe,
---        included, bank, mailable, reason, seen, color, levelWindow,
---        countsOnly (a linked account's), synced (its details came too) }
local function buildList(self, opts, me, faction, realm)
    local out = {}
    for key, v in pairs(views) do
        local isMe = key == me
        local keep = true
        if isMe and not opts.includeMe then keep = false end
        if keep and v.realm and not F.SameRealm(v.realm, realm) then keep = false end
        if keep and (opts.faction or "mine") ~= "all" and faction and v.faction and v.faction ~= faction then keep = false end
        if keep and opts.accounts == false and v.account then keep = false end
        local included = self:IsIncluded(key)
        if keep and not isMe and not included and not opts.includeExcluded then keep = false end
        local mailable, reason = false, "self"
        if keep and not isMe then
            local ok, why = self:CanReach(me, key)
            mailable, reason = ok == true, why
        end
        if keep and opts.mailableOnly and not mailable then keep = false end
        if keep then
            local bank = self:IsBank(key)
            out[#out + 1] = {
                key = key, name = v.name, display = v.name .. (bank and " (Bank)" or ""),
                class = v.class, level = v.level, faction = v.faction, realm = v.realm,
                account = v.account, isMe = isMe, included = included, bank = bank,
                mailable = mailable, reason = (not mailable) and reason or nil,
                seen = v.seen, color = self:Color(key), levelWindow = self:LevelWindow(key),
                countsOnly = v.countsOnly, synced = v.synced,
            }
        end
    end
    local sort = opts.sort or "seen"
    table.sort(out, function(a, b)
        if a.isMe ~= b.isMe then return a.isMe end
        -- This account's characters before linked accounts'.
        if (a.account ~= nil) ~= (b.account ~= nil) then return a.account == nil end
        if sort == "name" then
            if a.name ~= b.name then return a.name < b.name end
        elseif sort == "level" then
            if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
        else
            if (a.seen or 0) ~= (b.seen or 0) then return (a.seen or 0) > (b.seen or 0) end
        end
        return a.key < b.key
    end)
    if opts.max and #out > opts.max then
        for i = #out, opts.max + 1, -1 do out[i] = nil end
    end
    return out
end

-- List's rows, shared: the same table for the same options until
-- something changes. Read-only (Alts.lua's own loops); List hands out
-- copies.
local function listRows(self, opts)
    opts = opts or {}
    allViews()
    local me = F.PlayerKey()
    local faction = myFaction()
    local realm = F.RealmKey()
    local clock = GetTime and GetTime() or 0
    -- Kept for this character, faction and realm, and these functions (one
    -- hooked or replaced answers differently).
    local k = listCacheMe
    if clock - listCacheAt > 60 or not k or k[1] ~= me or k[2] ~= faction or k[3] ~= realm
        or k[4] ~= self.CanReach or k[5] ~= self.IsIncluded then
        wipe(listCache)
        listCacheAt, listCacheMe = clock, { me, faction, realm, self.CanReach, self.IsIncluded }
    end
    local sig = tostring(opts.faction) .. "|" .. tostring(opts.includeMe and true) .. "|"
        .. tostring(opts.includeExcluded and true) .. "|" .. tostring(opts.accounts) .. "|"
        .. tostring(opts.mailableOnly and true) .. "|" .. tostring(opts.sort) .. "|" .. tostring(opts.max)
    local rows = listCache[sig]
    if not rows then
        rows = buildList(self, opts, me, faction, realm)
        listCache[sig] = rows
    end
    return rows
end

function Alts:List(opts)
    -- Each call gets its own rows: a caller may sort or mark them.
    local out = {}
    for i, row in ipairs(listRows(self, opts)) do
        local copy = {}
        for k, v in pairs(row) do copy[k] = v end
        out[i] = copy
    end
    return out
end

--- "Brandy Mae (Bank)" in the class color. opts.plain: no color;
--- opts.noBank: no tag; opts.tag: the linked account's tag too.
function Alts:Name(keyOrRow, opts)
    opts = opts or {}
    local key = type(keyOrRow) == "table" and keyOrRow.key or keyOrRow
    local v = viewOf(key)
    local row = type(keyOrRow) == "table" and keyOrRow or nil
    local name = (row and row.name) or (v and v.name) or stripRealm(key)
    local text = name
    if not opts.noBank and self:IsBank(key) then text = text .. " (Bank)" end
    local account = (row and row.account) or (v and v.account)
    if opts.tag and account then text = text .. " [" .. account .. "]" end
    if opts.plain then return text end
    local class = (row and row.class) or (v and v.class)
    local c = class and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[class]
    if type(c) == "table" and c.r then
        return string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, text)
    end
    return text
end

--- Forget a character (FORGET): its saved bags, bank, gear and settings.
--- Never this one or a linked account's. They come back when it logs in.
function Alts:Forget(key)
    local v = viewOf(key)
    if not v or v.isMe or v.countsOnly then return false end
    if not AS.Forget(key) then return false end
    local c = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB or nil
    if c and c.altFocus == key then c.altFocus = nil end
    markDirty()
    broadcast("FG_ALT_FORGOTTEN", key)
    broadcast("FG_ALTS_CHANGED", key, "forgotten")
    return true
end

------------------------------------------------------------------ Ages

local function stampOf(v, src)
    if src == "seen" then return v.seen, v.seen and "read" or "never" end
    local f = INV_STAMP[src]
    if f then
        local t = v[f]
        if v.countsOnly then return t, "counts" end
        if not t then return nil, "never" end
        if src ~= "bank" and v.bagsEst then return t, "est" end
        return t, "read"
    end
    local t = v.at and v.at[src]
    if not t then
        if v.countsOnly then return nil, "counts" end
        return nil, "never"
    end
    return t, (v.est and v.est[src]) and "est" or "read"
end

--- How old one part of a character's data is: seconds (or nil) and its
--- state: "live" (you; your bank while it's open), "read", "est" (an
--- estimate), "never" (never read), "counts" (a linked account's: counts
--- only). src: "seen", "bags", "bank", "keys", "equip", "mail", "ah",
--- "profs", or any section a module saves.
function Alts:Age(key, src)
    src = src or "seen"
    local v = viewOf(key)
    if not v then return nil, "never" end
    if v.isMe then
        if src ~= "bank" then return 0, "live" end
        local INV = F.Inventory
        if INV and INV.IsBankOpen and INV:IsBankOpen() then return 0, "live" end
    end
    local t, state = stampOf(v, src)
    if not t then return nil, state end
    return math.max(0, F.Now() - t), state
end

--- When `t` (a stamp) was: "12m", "2h", "6d", "5w" short; "12 min ago",
--- "6 days ago" long. A future stamp is "now".
function Alts:Ago(t, short)
    if type(t) ~= "number" then return short and "?" or "unknown" end
    local s = F.Now() - t
    if s < 60 then return short and "now" or "just now" end
    if s < 3600 then
        local m = math.floor(s / 60)
        return short and (m .. "m") or (m .. " min ago")
    end
    if s < 86400 then
        local h = math.floor(s / 3600)
        return short and (h .. "h") or (h .. (h == 1 and " hour ago" or " hours ago"))
    end
    local days = math.floor(s / 86400)
    if days < 14 then return short and (days .. "d") or (days .. (days == 1 and " day ago" or " days ago")) end
    local w = math.floor(days / 7)
    return short and (w .. "w") or (w .. " weeks ago")
end

--- Older than the "Mark alt info older than" setting? Never when it's Off.
function Alts:IsStale(t)
    if type(t) ~= "number" then return false end
    local days = tonumber(opt("alts.staleDays"))
    if not days or days <= 0 then return false end
    return F.Now() - t > days * 86400
end

--- The color for an age: red when stale, else muted. r, g, b, "|cffRRGGBB",
--- stale.
function Alts:AgeColor(t)
    if self:IsStale(t) then return 1, 0.35, 0.35, "|cffff5959", true end
    local M = F.Media
    local c = M and M.color and M.color.textMuted
    local r, g, b = 0.6, 0.6, 0.6
    if type(c) == "table" and tonumber(c[1]) then r, g, b = c[1], c[2], c[3] end
    return r, g, b, string.format("|cff%02x%02x%02x", r * 255, g * 255, b * 255), false
end

local NEVER_LONG = {
    bank = "Bank not seen yet: open it once on %s", bags = "Bags not seen yet: log in on %s once",
    keys = "Keyring not seen yet: log in on %s once", equip = "Gear not seen yet: log in on %s once",
    mail = "Mail not seen yet: open the mailbox once on %s", profs = "Professions not seen yet: log in on %s once",
    ah = "Auctions not seen yet: open the auction house once on %s",
    spells = "Spells not seen yet: log in on %s once", talents = "Talents not seen yet: log in on %s once",
    recipes = "Recipes not seen yet: open each profession once on %s",
}
local NEVER_SHORT = {
    bags = "bags not seen yet", keys = "keyring not seen yet", bank = "bank not seen yet",
    equip = "gear not seen yet", mail = "mail not seen yet", ah = "auctions not seen yet",
    profs = "professions not seen yet", seen = "never logged in",
    spells = "spells not seen yet", talents = "talents not seen yet", recipes = "recipes not seen yet",
}

--- The age of one part as text: "" while live, "6d" / "6 days ago", "~6d"
--- for an estimate, "bank not seen yet", "counts only". opts.long: the long
--- form; opts.color: tinted (red when stale).
function Alts:AgeText(key, src, opts)
    opts = opts or {}
    src = src or "seen"
    local _, state = self:Age(key, src)
    if state == "live" then return "" end
    local v = viewOf(key)
    local t = v and stampOf(v, src)
    local text
    if state == "never" then
        if opts.long then
            text = string.format(NEVER_LONG[src] or ("Not seen yet: log in on %s once"), v and v.name or stripRealm(key))
        else
            text = NEVER_SHORT[src] or "not seen yet"
        end
    elseif state == "counts" and not t then
        text = opts.long and ("Counts only: log in on " .. (v and v.name or stripRealm(key)) .. " once to update") or "counts only"
    else
        text = self:Ago(t, not opts.long)
        if state == "est" then text = opts.long and ("about " .. text .. " (estimate)") or ("~" .. text) end
    end
    if opts.color and t then
        local _, _, _, hex = self:AgeColor(t)
        text = hex .. text .. "|r"
    end
    return text
end

--- Rested XP now, worked out from what was saved: rested, its share of
--- the level (0-1.5), estimate (true for an alt). Rests 5% of a level per
--- 8 hours resting, a quarter of that elsewhere, up to 150%.
function Alts:Rested(key)
    local v = viewOf(key)
    if not v then return nil end
    if v.isMe then
        local r = call(_G.GetXPExhaustion) or 0
        local max = call(UnitXPMax, "player") or 0
        return r, max > 0 and r / max or 0, false
    end
    local max = tonumber(v.xpMax)
    if not max or max <= 0 or v.rested == nil then return nil end
    local since = v.logoutAt or (v.at and v.at.xp)
    local r = tonumber(v.rested) or 0
    if since then
        local hours = math.max(0, F.Now() - since) / 3600
        local rate = max * 0.05 / 8 * (v.resting and 1 or 0.25)
        r = math.min(max * 1.5, r + hours * rate)
    end
    return r, r / max, true
end

------------------------------------------------------------------- Items

local itemID = AS.ItemID

-- Worn copies of an item, from each worn-items table's item IDs (counted
-- once per table: Who asks every character on every hover).
local function equipCount(v, id)
    local e = v.equip
    if type(e) ~= "table" then return 0 end
    local ids = equipIDs[e]
    if not ids then
        ids = {}
        for _, s in pairs(e) do
            local i = itemID(s)
            if i then ids[i] = (ids[i] or 0) + 1 end
        end
        equipIDs[e] = ids
    end
    return ids[id] or 0
end

local function countsFor(v, id)
    local bags = type(v.bags) == "table" and v.bags[id] or 0
    local bank = type(v.bank) == "table" and v.bank[id] or 0
    local keys = type(v.keys) == "table" and v.keys[id] or 0
    local equip = equipCount(v, id)
    return bags, bank, keys, equip, bags + bank + keys + equip
end

--- How many of an item one character has: where = "bags", "bank", "keys",
--- "equip" or "all" (default).
function Alts:Count(item, key, where)
    local id, v = itemID(item), viewOf(key or F.PlayerKey())
    if not id or not v then return 0 end
    local bags, bank, keys, equip, total = countsFor(v, id)
    if where == "bags" then return bags end
    if where == "bank" then return bank end
    if where == "keys" then return keys end
    if where == "equip" then return equip end
    return total
end

--- Who has this item. You apart from your alts, never added together:
--- { you = { bags, bank, keys, equip, total },
---   alts = { { key, name, display, bags, bank, keys, equip, total,
---              ages = { seen, bags, bank }, account, faction, mailable,
---              reason, countsOnly, synced }, ... most first },
---   altTotal, oldest (the oldest stamp counted), hiddenTotal (in
---   characters left out: other faction or not included), hiddenChars
---   (how many of those characters) }
--- opts: faction = "all", includeExcluded, accounts = false.
function Alts:Who(item, opts)
    opts = opts or {}
    local id = itemID(item)
    local out = { you = { bags = 0, bank = 0, keys = 0, equip = 0, total = 0 }, alts = {}, altTotal = 0, hiddenTotal = 0,
        hiddenChars = 0 }
    if not id then return out end
    local me = F.PlayerKey()
    local mine = viewOf(me)
    if mine then
        local y = out.you
        y.bags, y.bank, y.keys, y.equip, y.total = countsFor(mine, id)
    end
    local sig = tostring(opts.faction) .. "|" .. tostring(opts.includeExcluded) .. "|" .. tostring(opts.accounts)
    local clock = GetTime and GetTime() or 0
    if clock - whoRowsAt > 60 then
        wipe(whoRows)
        whoRowsAt = clock
    end
    local wanted = whoRows[sig]
    if not wanted then
        wanted = {}
        for _, row in ipairs(listRows(self, { faction = opts.faction, includeExcluded = opts.includeExcluded, accounts = opts.accounts })) do
            wanted[row.key] = row
        end
        whoRows[sig] = wanted
    end
    for key, v in pairs(allViews()) do
        if key ~= me then
            local bags, bank, keys, equip, total = countsFor(v, id)
            if total > 0 then
                local row = wanted[key]
                if row then
                    local e = {
                        key = key, name = row.name, display = row.display, bags = bags, bank = bank,
                        keys = keys, equip = equip, total = total, account = row.account, faction = row.faction,
                        mailable = row.mailable, reason = row.reason, countsOnly = row.countsOnly, synced = row.synced,
                        ages = { seen = v.seen, bags = v.bagsStamp, bank = v.bankStamp, equip = v.at and v.at.equip },
                    }
                    out.alts[#out.alts + 1] = e
                    out.altTotal = out.altTotal + total
                    local function older(t) if t and (not out.oldest or t < out.oldest) then out.oldest = t end end
                    if bags + keys > 0 then older(v.bagsStamp or v.stamp) end
                    if bank > 0 then older(v.bankStamp) end
                    if equip > 0 then older(v.at and v.at.equip) end
                elseif not v.realm or F.SameRealm(v.realm, F.RealmKey()) then
                    out.hiddenTotal = out.hiddenTotal + total
                    out.hiddenChars = out.hiddenChars + 1
                end
            end
        end
    end
    table.sort(out.alts, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.name < b.name
    end)
    return out
end

--- How many there are: pool "self" (you), "alt" (your counted alts) or
--- "all" (default). Returns the total, then yours and the alts' apart.
function Alts:Totals(item, opts)
    local pool = opts and opts.pool or "all"
    local w = self:Who(item, opts)
    local you, alts = w.you.total, w.altTotal
    if pool == "self" then return you, you, 0 end
    if pool == "alt" then return alts, 0, alts end
    return you + alts, you, alts
end

---------------------------------------------------------------- Upgrades

--- What Core/Upgrade.lua needs to judge gear for a character:
--- { key, class, level, prof, stats = { s1, s2, s3 }, equip, window, live,
--- skills ({ [skillID] = "rank:max" }: weapon skills...) }.
--- You: read live. nil for a character with no saved record.
function Alts:Profile(key)
    local UP = F.Upgrade
    key = key or F.PlayerKey()
    if key == F.PlayerKey() then
        local p = UP and UP.Me and UP.Me() or { key = key, live = true }
        p.window = 0
        return p
    end
    local v = viewOf(key)
    if not v then return nil end
    local stats
    local m = v.meta
    if m and type(m.stats) == "table" then
        stats = { m.stats.s1, m.stats.s2, m.stats.s3 }
    elseif v.synced and type(v.stats) == "table" then
        -- A linked account's character: the stat picks its sync sent.
        stats = { v.stats.s1, v.stats.s2, v.stats.s3 }
    else
        -- That character's own settings copy (Core/Config.lua keeps one).
        local c = type(ForeverForgeDB) == "table" and type(ForeverForgeDB.chars) == "table"
            and ForeverForgeDB.chars[key]
        local up = type(c) == "table" and type(c.core) == "table" and c.core.upgrades
        if type(up) == "table" then stats = { up.stat1, up.stat2, up.stat3 } end
    end
    return {
        key = key, class = v.class, level = v.level, prof = v.prof, stats = stats,
        equip = v.equip, window = self:LevelWindow(key), live = false,
        skills = type(v.skills) == "table" and v.skills or nil,
    }
end

--- Can this character use it? "yes", "no" or "unknown", the reason
--- ("level", "class", "armor", "weapon", "recipe", "unknown") and detail.
function Alts:CanUse(key, item)
    local p = self:Profile(key)
    if not p then return "unknown", "unknown" end
    local link = type(item) == "table" and (item.link or item.itemID) or item
    local ok, name, _, _, _, minLevel, _, _, _, _, _, _, classID = pcall(F.API.GetItemInfo, link)
    if not ok or not name then return "unknown", "unknown" end
    if classID == ((Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9) then
        return "unknown", "recipe", "recipes not read yet"
    end
    local UP = F.Upgrade
    if not (UP and UP.CanWearFor) then return "unknown", "unknown" end
    local wear, why = UP.CanWearFor(link, p, 0)
    if wear == true then return "yes" end
    if wear == false then
        return "no", why, why == "level" and ("needs level " .. tostring(minLevel)) or self.REASON_TEXT[why]
    end
    return "unknown", why or "unknown"
end

--- Is it gear an upgrade for this character? A table:
--- { key, verdict = "up" | "down" | nil, deltas, pending, reason,
---   reqLevel, later (levels until it can wear it, 0 = now), window }.
--- reason when there's no verdict: "unknown", "level", "class", "armor",
--- "weapon", or nil (not gear, or no different).
function Alts:Upgrade(key, link)
    local UP = F.Upgrade
    local res = { key = key }
    if not link or not (UP and UP.CompareFor) then res.reason = "unknown" return res end
    local cache = upgradeCache[key]
    if cache and cache[link] then return cache[link] end
    local p = self:Profile(key)
    if not p then res.reason = "unknown" return res end
    res.window = p.window
    local ok, name, _, _, _, minLevel = pcall(F.API.GetItemInfo, link)
    if ok and name then res.reqLevel = tonumber(minLevel) or 0 end
    local v, pending, deltas, why = UP:VerdictFor(link, p)
    if pending then
        res.pending = true
        return res      -- not remembered: asked again once it loads
    end
    res.verdict, res.deltas, res.reason = v, deltas, why
    if res.reqLevel and p.level then res.later = math.max(0, res.reqLevel - p.level) end
    upgradeCache[key] = cache or {}
    upgradeCache[key][link] = res
    return res
end

-- { key, result } entries, the biggest gain first (first stat decides).
local function byGain(a, b)
    local UP = F.Upgrade
    local da, db = a.result.deltas or {}, b.result.deltas or {}
    if UP and UP.Better then
        if UP.Better(da, db) then return true end
        if UP.Better(db, da) then return false end
    end
    return a.key < b.key
end

--- The characters this gear is an upgrade for, best first: { { key,
--- result }, ... }. Only gear they can wear within their level window, and
--- (unless opts.reach == false) only characters it can be mailed to.
--- opts: faction, includeExcluded, includeMe, max.
function Alts:BestUpgrades(link, opts)
    opts = opts or {}
    local out = {}
    if not link then return out end
    -- CanReach in two halves: the alt's (the roster row's "mailable") and
    -- the item's, asked once.
    local itemOk
    for _, row in ipairs(listRows(self, { faction = opts.faction, includeExcluded = opts.includeExcluded,
        includeMe = opts.includeMe })) do
        local reachable = row.isMe or opts.reach == false
        if not reachable and row.mailable then
            if itemOk == nil then itemOk = itemReach(F.PlayerKey(), link) == true end
            reachable = itemOk
        end
        if reachable then
            local res = self:Upgrade(row.key, link)
            if res.verdict == "up" then out[#out + 1] = { key = row.key, result = res } end
        end
    end
    table.sort(out, byGain)
    if opts.max and #out > opts.max then
        for i = #out, opts.max + 1, -1 do out[i] = nil end
    end
    return out
end

------------------------------------------------------------- Professions

--- One profession of a character: { s, m, at, n } or nil.
function Alts:Prof(key, skillLine)
    local v = viewOf(key or F.PlayerKey())
    local p = v and type(v.profs) == "table" and v.profs[skillLine]
    if type(p) ~= "table" then return nil end
    return p
end

--- A character's professions: { { skillLine, s, m, at, n }, ... }, highest
--- skill first.
function Alts:Profs(key)
    local v = viewOf(key or F.PlayerKey())
    local out = {}
    if not v or type(v.profs) ~= "table" then return out end
    for line, p in pairs(v.profs) do
        if type(p) == "table" then
            out[#out + 1] = { skillLine = line, s = p.s, m = p.m, at = p.at, n = p.n }
        end
    end
    table.sort(out, function(a, b)
        if (a.s or 0) ~= (b.s or 0) then return (a.s or 0) > (b.s or 0) end
        return a.skillLine < b.skillLine
    end)
    return out
end

------------------------------------------------------------------- Focus

local FOCUS_WORDS = { auto = true, me = true, any = true }

local function charDB()
    if type(ForeverForgeCharDB) ~= "table" then return nil end
    return ForeverForgeCharDB
end

--- The focus setting as stored: "auto", "me", "any" or a key.
function Alts:FocusValue()
    local c = charDB()
    local v = c and c.altFocus
    if v == nil or v == "" then return "auto" end
    return v
end

--- Which alt one-alt views follow: key (or nil for "only you") and why
--- ("me", "fixed", "upgrade", "recent", "any", "none"). With an item, Auto
--- and Any take the alt it's the biggest upgrade for; without one, Auto
--- takes the alt played most recently that you can mail and isn't the bank.
function Alts:Focus(context, item)
    local v = self:FocusValue()
    if v == "me" then return nil, "me" end
    if not FOCUS_WORDS[v] then
        local to = AS.Resolve(v)
        local view = viewOf(to)
        if view and not view.isMe then return to, "fixed" end
        -- Forgotten or gone: back to Auto, quietly.
        local c = charDB()
        if c then c.altFocus = nil end
        v = "auto"
    end
    if item then
        local best = self:BestUpgrades(item, { max = 1 })[1]
        if best then return best.key, "upgrade" end
    end
    if v == "any" then return nil, "any" end
    for _, row in ipairs(listRows(self, { mailableOnly = true })) do
        if not row.bank then return row.key, "recent" end
    end
    return nil, "none"
end

function Alts:SetFocus(value)
    local c = charDB()
    if not c then return end
    if value == nil or value == "" then value = "auto" end
    if not FOCUS_WORDS[value] and not viewOf(value) then return end
    c.altFocus = (value ~= "auto") and value or nil
    broadcast("FG_ALT_FOCUS_CHANGED", value)
end

---------------------------------------------------------- The detail key

--- The key that shows every alt in tooltips: "shift", "alt" or "always",
--- and true when it was swapped because the Auction tooltip uses the
--- chosen one for its own details.
function Alts:DetailKey()
    local key = string.lower(tostring(opt("alts.detailKey") or "shift"))
    if key ~= "alt" and key ~= "always" then key = "shift" end
    if key == "always" then return key, false end
    local R = F.Registry
    if R and R.Get and R:Get("auction") then
        local a = F.Config:GetStore("auction")
        if a:Get("tooltip.enabled", true) then
            local theirs = string.lower(tostring(a:Get("tooltip.expandKey", "CTRL")))
            if theirs == key then return key == "shift" and "alt" or "shift", true end
        end
    end
    return key, false
end

--- Is the key held now (always true for "always")?
function Alts:KeyHeld()
    local key = self:DetailKey()
    if key == "always" then return true end
    if key == "alt" then return IsAltKeyDown and IsAltKeyDown() and true or false end
    return IsShiftKeyDown and IsShiftKeyDown() and true or false
end

--- "Shift", "Alt" or "Always", for hint text; second value as DetailKey.
function Alts:KeyName()
    local key, swapped = self:DetailKey()
    return (key == "alt" and "Alt") or (key == "always" and "Always") or "Shift", swapped
end

------------------------------------------------------- Module sections

local sections = {}

--- A module's section of data (Auction's listings...): spec = { sync,
--- encode, decode }. Kept for the sync to come; saving needs no spec.
function Alts:RegisterSection(name, spec)
    if type(name) ~= "string" or name == "" or AS.RESERVED[name] then return false end
    sections[name] = type(spec) == "table" and spec or {}
    return true
end

function Alts:Section(name) return sections[name] end

--- Save one section of a character's data, read at `at` (now). Only this
--- account's characters; never their identity fields.
function Alts:SetSection(key, section, value, at)
    if type(section) ~= "string" or AS.RESERVED[section] then return false end
    key = key or F.PlayerKey()
    local r
    if key == F.PlayerKey() then r = AS.Mine() else r = AS.Char(key) end
    if not r then return false end
    r[section] = value
    AS.Stamp(r, section, at)
    markDirty(section, key)
    broadcast("FG_ALTS_CHANGED", key, section)
    return true
end

------------------------------------------------------------- Buy intents

-- "Bought for Brandy Mae": a choice the player made at the auction house,
-- kept until the item turns up (TakeIntent) or 7 days go by (the plan's
-- BAGS-09: the mail may wait for the next session). Account-wide, but
-- each one belongs to the character who bought it: the item lands in that
-- character's mailbox, so only it takes it.
local INTENT_LIFE = 7 * 24 * 3600
local INTENT_MAX = 200

local function intentList(create)
    local d = AS.DB()
    if not d then return nil end
    local list = d.intents
    -- Anything but a plain list (an older or broken shape) starts over.
    if type(list) ~= "table" or (#list == 0 and next(list) ~= nil) then
        if not create and type(list) ~= "table" then return nil end
        list = {}
        d.intents = list
    end
    return list
end

-- Drop the expired and the broken ones (oldest stay first).
local function pruneIntents(list)
    local now = F.Now()
    for i = #list, 1, -1 do
        local e = list[i]
        if type(e) ~= "table" or type(e.id) ~= "number" or type(e.to) ~= "string" or type(e.at) ~= "number"
            or now - e.at > INTENT_LIFE or e.at - now > INTENT_LIFE then
            table.remove(list, i)
        end
    end
end

-- The oldest live intent for this item that the playing character may
-- take (its own, or one with no buyer noted): index, entry.
local function findIntent(item, anyone)
    local id = itemID(item)
    local list = id and intentList(false)
    if not list then return nil end
    pruneIntents(list)
    local me = F.PlayerKey()
    for i, e in ipairs(list) do
        if e.id == id and (anyone or e.by == nil or AS.Resolve(e.by) == me) then return i, e end
    end
    return nil
end

--- The player bought `item` (an ID or link) for `toKey` ("shopping for"):
--- remembered for 7 days, or until TakeIntent. source: who said so
--- ("auction", ...). One call per purchase. True when it was saved.
function Alts:AddIntent(item, toKey, source)
    local id = itemID(item)
    if not id or type(toKey) ~= "string" or toKey == "" then return false end
    toKey = AS.Resolve(toKey)
    if toKey == F.PlayerKey() then return false end
    local list = intentList(true)
    if not list then return false end
    pruneIntents(list)
    list[#list + 1] = { id = id, to = toKey, src = source, at = F.Now(), by = F.PlayerKey() }
    while #list > INTENT_MAX do table.remove(list, 1) end
    broadcast("FG_ALTS_CHANGED", toKey, "intents")
    return true
end

--- Who this item was bought for, without using it up: toKey, source, at
--- (the stamp). nil when there's none (or it's 7 days old). anyone: the
--- other characters' purchases too.
function Alts:PeekIntent(item, anyone)
    local _, e = findIntent(item, anyone)
    if not e then return nil end
    return AS.Resolve(e.to), e.src, e.at
end

--- As PeekIntent, and removes it (one purchase: one item handed on).
function Alts:TakeIntent(item, anyone)
    local i, e = findIntent(item, anyone)
    if not i then return nil end
    table.remove(intentList(false), i)
    local to = AS.Resolve(e.to)
    broadcast("FG_ALTS_CHANGED", to, "intents")
    return to, e.src
end

------------------------------------------------------------- Destination

-- name -> { name, priority, fn }; ruleOrder: by priority, sorted on use.
local destRules = {}
local ruleOrder

--- Each rule can be switched off with the core setting "alts.rule.<name>"
--- (false; on when not set).
--- Add a rule for Destination: fn(item, ctx) returns toKey, reason,
--- detail (or a list { { key, reason, detail }, ... } best first). Higher
--- priority is asked first (the bag ladder: "intent" 89, "upgrade" 88).
--- The same name replaces a rule; fn = nil removes it. ctx: { item, link,
--- itemID, me, faction, opts, rows (the alts it may go to), Allowed(key) }.
--- An answer that isn't one of those alts is passed over.
function Alts:RegisterDestinationRule(name, priority, fn)
    if type(name) ~= "string" or name == "" then return false end
    if fn == nil then
        destRules[name] = nil
    elseif type(fn) == "function" then
        destRules[name] = { name = name, priority = tonumber(priority) or 50, fn = fn }
    else
        return false
    end
    ruleOrder = nil
    return true
end

-- The rules, highest priority first (sorted again after a change).
local function orderedRules()
    if not ruleOrder then
        ruleOrder = {}
        for _, r in pairs(destRules) do ruleOrder[#ruleOrder + 1] = r end
        table.sort(ruleOrder, function(a, b)
            if a.priority ~= b.priority then return a.priority > b.priority end
            return a.name < b.name
        end)
    end
    return ruleOrder
end

--- The rules, highest priority first: { { name, priority }, ... }.
function Alts:DestinationRules()
    local out = {}
    for _, r in ipairs(orderedRules()) do out[#out + 1] = { name = r.name, priority = r.priority } end
    return out
end

-- The included alts of your faction that anything could go to (not you,
-- not the other faction, not a character whose faction isn't known).
-- Kept like Who's rows: until something changes, or a minute.
local function destinationRows()
    local clock = GetTime and GetTime() or 0
    if destRows and clock - destRowsAt <= 60 then return destRows end
    local faction = myFaction()
    local rows = {}
    if faction then
        -- (List may rebuild the views, which clears destRows: fill a local.)
        for _, row in ipairs(listRows(Alts, { faction = "mine" })) do
            if not row.isMe and row.faction == faction then rows[#rows + 1] = row end
        end
    end
    destRows, destRowsAt = rows, clock
    return rows
end

-- Why nothing can take it, when several alts say different things:
-- "can't tell yet" first (ask again), then the item's own reasons (no alt
-- could take it), then the first alt's.
local function blockedWhy(old, why)
    if old == "unknown" or why == nil then return old end
    if why == "unknown" then return why end
    if why == "soulbound" or why == "quest" or not old then return why end
    return old
end

-- The game's class bits (an item's class line: "Classes: Mage").
local CLASS_BIT = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, DEATHKNIGHT = 32, SHAMAN = 64,
    MAGE = 128, WARLOCK = 256, MONK = 512, DRUID = 1024, DEMONHUNTER = 2048, EVOKER = 4096 }

--- Can a character of `class` (its file name, "MAGE") use the item at
--- all? false only when the item has a class line without that class; true
--- when it has none, or it can't be told. (Walord 10-17: a mage-only
--- scroll was sent to a paladin.)
function Alts:ClassAllows(item, class)
    local id, IX = itemID(item), F.ItemIndex
    local info = id and IX and IX.Info and call(IX.Info, IX, id)
    local mask = type(info) == "table" and tonumber(info.classMask)
    local bit = CLASS_BIT[string.upper(tostring(class or ""))]
    if mask and bit then return math.floor(mask / bit) % 2 == 1 end
    return true
end

local function destinationContext(self, item, opts)
    local me = F.PlayerKey()
    local link = item
    if type(item) == "table" then link = item.link or item.itemID or item.id end
    local ctx = { item = item, link = link, itemID = itemID(item), me = me, faction = myFaction(),
        opts = opts, alts = self, rows = {} }
    local allowed = {}
    -- The item itself (bound, quest, loaded) is asked once, not per alt.
    local itemOk, itemWhy, asked
    for _, row in ipairs(destinationRows()) do
        if not (opts.exclude and opts.exclude[row.key]) then
            -- The alt's own half of CanReach, as the roster row has it.
            local ok, why = row.mailable == true, row.reason
            if ok == true then
                if not asked then
                    itemOk, itemWhy = itemReach(me, item)
                    asked = true
                end
                ok, why = itemOk, itemWhy
            end
            -- Not for its class ("Classes: Mage"): no alt of another class.
            if ok == true and not self:ClassAllows(item, row.class) then ok, why = false, "class" end
            if ok == true then
                allowed[row.key] = row
                ctx.rows[#ctx.rows + 1] = row
            else
                ctx.blocked = blockedWhy(ctx.blocked, why)
            end
        end
    end
    function ctx.Allowed(key)
        if type(key) ~= "string" then return nil end
        return allowed[key] and key or (allowed[AS.Resolve(key)] and AS.Resolve(key)) or nil
    end
    return ctx
end

-- One rule's answers as a list of { key, reason, detail }.
local function answersOf(rule, item, ctx)
    local ok, a, b, c = pcall(rule.fn, item, ctx)
    if not ok or a == nil then return nil end
    if type(a) == "table" then return a end
    return { { key = a, reason = b, detail = c } }
end

--- Every place this item could go, best first: { { key, reason, detail,
--- rule, priority }, ... }, one per alt (its highest rule). Empty when it
--- can't be mailed or nobody fits; the second value then says why
--- ("soulbound", "quest", "unknown" - still loading, ask again - "none",
--- "off"). opts.exclude = { [key] = true } leaves those alts out;
--- opts.skip = { [rule] = true }. Bought-for answers ("intent") only with
--- opts.intents: a purchase still in the mail would otherwise claim the
--- copies you already had (Destination always asks it, for what arrives).
function Alts:Destinations(item, opts)
    opts = opts or {}
    local out = {}
    if not self:Enabled() then return out, "off" end
    if item == nil or not itemID(item) then return out, "unknown" end
    local ctx = destinationContext(self, item, opts)
    if #ctx.rows == 0 then return out, ctx.blocked or "none" end
    ctx.list = true
    -- "Don't suggest for alts": only a purchase for an alt still counts.
    local quiet = not opts.ignoreNoSuggest and self:NoSuggest(ctx.itemID) ~= nil
    local seen = {}
    for _, rule in ipairs(orderedRules()) do
        if not (opts.skip and opts.skip[rule.name]) and not (quiet and rule.name ~= "intent")
            and opt("alts.rule." .. rule.name) ~= false then
            for _, ans in ipairs(answersOf(rule, item, ctx) or {}) do
                local key = type(ans) == "table" and ctx.Allowed(ans.key)
                if key and not seen[key] then
                    seen[key] = true
                    out[#out + 1] = { key = key, reason = ans.reason or rule.name, detail = ans.detail,
                        rule = rule.name, priority = rule.priority }
                end
            end
        end
    end
    if #out == 0 then return out, ctx.pending and "unknown" or "none" end
    return out
end

--- Where this item should go: toKey, reason, detail, rule - or nil and why
--- not ("off", "soulbound", "quest", "unknown", "none"). "unknown": the
--- item, or an alt's worn gear, is still loading - ask again. item: an ID,
--- link or { link, bound, bag, slot } (see CanReach). Never you, never the
--- other faction, never a left-out character; "can't tell" is never
--- routed. opts: as Destinations (bought-for is always asked here).
function Alts:Destination(item, opts)
    opts = opts or {}
    if not self:Enabled() then return nil, "off" end
    if item == nil or not itemID(item) then return nil, "unknown" end
    local ctx = destinationContext(self, item, opts)
    if #ctx.rows == 0 then return nil, ctx.blocked or "none" end
    local quiet = not opts.ignoreNoSuggest and self:NoSuggest(ctx.itemID) ~= nil
    for _, rule in ipairs(orderedRules()) do
        if not (opts.skip and opts.skip[rule.name]) and not (quiet and rule.name ~= "intent")
            and opt("alts.rule." .. rule.name) ~= false then
            for _, ans in ipairs(answersOf(rule, item, ctx) or {}) do
                local key = type(ans) == "table" and ctx.Allowed(ans.key)
                if key then return key, ans.reason or rule.name, ans.detail, rule.name end
            end
        end
    end
    if ctx.pending then return nil, "unknown" end
    return nil, "none"
end

-- Bought for an alt: the player's own choice comes first. Matched by item
-- ID, so it is asked for what arrives (Destination), not for every copy
-- already in the bags (Destinations, unless opts.intents).
Alts:RegisterDestinationRule("intent", 89, function(_, ctx)
    if not ctx.itemID then return nil end
    if ctx.list and not (ctx.opts and ctx.opts.intents) then return nil end
    local to, source = Alts:PeekIntent(ctx.itemID)
    if to then return to, "intent", source end
end)

-- Not gear: nothing to compare (cloth, potions, bags, ammo...).
local NOT_GEAR = { [""] = true, INVTYPE_NON_EQUIP = true, INVTYPE_NON_EQUIP_IGNORE = true,
    INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true }

-- Is it better for you within your own level window (gear a level or two
-- ahead is common loot)? "up", "down", nil, or "pending" while it loads.
-- UP:Verdict judges only what you can wear now (window 0; its answers are
-- shared with the bag arrows), so the window is asked apart from it.
local function myVerdict(UP, link)
    local ok, mine, pending = pcall(UP.Verdict, UP, link)
    if not ok or pending then return "pending" end      -- can't tell: never routed
    if mine ~= nil then return mine end                   -- wearable now
    local window = Alts:LevelWindow(F.PlayerKey())
    if window <= 0 or not (UP.CanWearFor and UP.CompareFor) then return nil end
    local okW, wear, _, wearPending = pcall(UP.CanWearFor, link, nil, window)
    if not okW or wearPending then return "pending" end
    if wear ~= true then return nil end
    local okC, deltas, cmpPending = pcall(UP.CompareFor, UP, link, nil)
    if not okC or cmpPending then return "pending" end
    for _, d in ipairs(type(deltas) == "table" and deltas or {}) do
        local delta = type(d) == "table" and tonumber(d.delta) or 0
        if delta > 0.001 then return "up" end
        if delta < -0.001 then return "down" end
    end
    return nil
end

-- Gear that's an upgrade for an alt, within its level window, best gain
-- first. Better for you within your own window (or not known for you yet):
-- it stays with you. An alt whose answer is still loading (its worn item
-- not in the cache yet) makes the answer "unknown" when nobody else fits,
-- so the caller asks again.
Alts:RegisterDestinationRule("upgrade", 88, function(_, ctx)
    local link = ctx.link
    local UP = F.Upgrade
    if not link or not (UP and UP.Verdict) then return nil end
    local okInfo, name, _, _, _, _, _, _, _, equipLoc = pcall(F.API.GetItemInfo, link)
    if not okInfo then return nil end
    if not name then
        ctx.pending = true
        return nil
    end
    if type(equipLoc) ~= "string" or NOT_GEAR[equipLoc] then return nil end
    local mine = myVerdict(UP, link)
    if mine == "pending" then
        ctx.pending = true
        return nil
    end
    if mine == "up" then return nil end
    -- Only the alts it may go to (ctx.rows: included, your faction, mailable).
    local found = {}
    for _, row in ipairs(ctx.rows) do
        local res = Alts:Upgrade(row.key, link)
        if res.pending then
            ctx.pending = true
        elseif res.verdict == "up" then
            found[#found + 1] = { key = row.key, result = res }
        end
    end
    table.sort(found, byGain)
    local out = {}
    for _, e in ipairs(found) do
        out[#out + 1] = { key = e.key, reason = "upgrade", detail = e.result }
    end
    return out
end)

------------------------------------------------------- Materials (mats)

-- Gathering uses nothing (Core/ProfMats.lua's own list wins when there).
-- Mining isn't gathering here: smelting uses ore (ore goes to miners).
local GATHERING = { [182] = true, [356] = true, [393] = true }
local MATS_LIFE = 30        -- seconds: an older Training saves recipes without a word

local function profMats() return F.ProfMats end

local function lineOf(skillLine, name)
    local PM = profMats()
    local line = tonumber(skillLine)
    if line and PM and PM.Line then line = PM:Line(line) end
    if not line and type(name) == "string" and PM and type(PM.NAMES) == "table" then
        for l, n in pairs(PM.NAMES) do
            if n == name then line = l break end
        end
    end
    return line
end

local function isGathering(line)
    local PM = profMats()
    if PM and type(PM.GATHERING) == "table" then return PM.GATHERING[line] == true end
    return GATHERING[line] == true
end

local function profName(line, fallback)
    local PM = profMats()
    return (PM and PM.Name and PM:Name(line)) or fallback or ("Skill " .. tostring(line))
end

-- Every profession record Training saved: fn(name, rec), with the
-- character that saved it (rec.owner). Training's own EachRecord is the
-- real source (its per-character lists); then the copy in
-- ForeverForgeTrainingDB.professions, for a Training without EachRecord
-- or 1.x copies it couldn't move yet. Each profession and owner once.
local function walkTrainingRecords(fn)
    local T = _G.ForeverForgeTraining
    local P = type(T) == "table" and T.Profession or nil
    local done = {}
    if P and type(P.EachRecord) == "function" then
        pcall(P.EachRecord, function(name, rec)
            if type(rec) == "table" and type(rec.recipes) == "table" then
                local k = tostring(name) .. "|" .. tostring(rec.owner)
                if not done[k] then
                    done[k] = true
                    fn(name, rec)
                end
            end
        end)
    end
    local db = type(ForeverForgeTrainingDB) == "table" and ForeverForgeTrainingDB or nil
    local profs = db and db.professions
    if type(profs) ~= "table" then return end
    local function each(name, rec)
        local k = tostring(name) .. "|" .. tostring(rec.owner)
        if not done[k] then
            done[k] = true
            fn(name, rec)
        end
    end
    for name, rec in pairs(profs) do
        if type(rec) == "table" then
            if type(rec.recipes) == "table" then
                each(name, rec)
            else
                -- One per owner under the name (a later Training shape).
                for _, sub in pairs(rec) do
                    if type(sub) == "table" and type(sub.recipes) == "table" then each(name, sub) end
                end
            end
        end
    end
end

-- Does this Training say when its saved lists change (FG_ALTS_CHANGED
-- "recipes")? An older one doesn't: its records are read again now and
-- then instead.
local function trainingSays()
    local T = _G.ForeverForgeTraining
    local P = type(T) == "table" and T.Profession or nil
    return P ~= nil and type(P.SavedChanged) == "function"
end

-- The records, walked once: { list = { { name, rec }, ... }, byOwner = {
-- [owner's key] = { { name, rec }, ... } }, at }. Read again after a
-- "recipes" change (markDirty drops it), a rename, or - with an older
-- Training - MATS_LIFE seconds.
local function trainingRecords()
    local clock = GetTime and GetTime() or 0
    if training and (trainingSays() or clock - training.at <= MATS_LIFE) then return training end
    local t = { list = {}, byOwner = {}, at = clock }
    walkTrainingRecords(function(name, rec)
        local e = { name, rec }
        t.list[#t.list + 1] = e
        if type(rec.owner) == "string" then
            local owner = AS.Resolve(rec.owner)
            local mine = t.byOwner[owner]
            if not mine then mine = {} t.byOwner[owner] = mine end
            mine[#mine + 1] = e
        end
    end)
    -- (Read again on an older Training's timer: the sets made from the
    -- old ones go with them.)
    if training ~= nil then wipe(matsCache) end
    training = t
    return t
end

local function eachTrainingRecord(fn)
    for _, e in ipairs(trainingRecords().list) do fn(e[1], e[2]) end
end

-- Never materials, though recipes take them: 0 Consumable (potions, water,
-- bandages, oils), 2 Weapon, 4 Armor, 6 Projectile, 9 Recipe. You use those
-- yourself, and gear goes to an alt only by the upgrade check or a
-- purchase. (make_prof_mats.py leaves the same out of Core/ProfMats.lua.)
local NOT_MATS = { [0] = true, [2] = true, [4] = true, [6] = true, [9] = true }
local classCache = {}       -- itemID -> classID, or false when not known

local function itemClass(id)
    local c = classCache[id]
    if c == nil then
        c = false
        local IX = F.ItemIndex
        local info = IX and IX.Info and call(IX.Info, IX, id)
        if type(info) == "table" and tonumber(info.classID) then
            c = tonumber(info.classID)
        elseif C_Item and C_Item.GetItemInfoInstant then
            local ok, _, _, _, _, _, classID = pcall(C_Item.GetItemInfoInstant, id)
            if ok and tonumber(classID) then c = tonumber(classID) end
        end
        classCache[id] = c
    end
    return c or nil
end

-- The reagent item IDs of a saved record's learned recipes (materials
-- only): fn(itemID, recipe).
local function eachReagent(rec, fn)
    for _, r in ipairs(rec.recipes) do
        if type(r) == "table" and r.learned ~= false and type(r.reagents) == "table" then
            for _, g in ipairs(r.reagents) do
                local id = type(g) == "table" and tonumber(g[1] or g.itemID) or tonumber(g)
                if id and not NOT_MATS[itemClass(id) or -1] then fn(id, r) end
            end
        end
    end
end

--- What one character's crafting professions use: { [itemID] =
--- skillLine }, and its crafting professions { { skillLine, name, s, m },
--- ... }. From the game's recipe lists (Core/ProfMats.lua) and the
--- recipes Training saved on that character. opts.current: only items a
--- recipe still gives skill points for at its saved skill (and not its
--- gray recipes). Read-only: shared until something changes.
function Alts:MatsFor(key, opts)
    key = AS.Resolve(key or F.PlayerKey())
    local current = opts and opts.current and true or false
    -- Training's records as of now (an older Training's are read again
    -- every MATS_LIFE seconds, and the sets with them).
    local records = trainingRecords()
    local ck = tostring(key) .. (current and "|c" or "")
    local hit = matsCache[ck]
    -- (Each set also checks its character's professions are the ones it
    -- was made from.)
    local v = viewOf(key)
    local profsNow = v and v.profs
    if hit and hit[3] == profsNow then return hit[1], hit[2] end

    local set, profs, byLine = {}, {}, {}
    local function addLine(line, name, s, m)
        if not line or isGathering(line) then return nil end
        local p = byLine[line]
        if not p then
            p = { skillLine = line, name = profName(line, name), s = s, m = m }
            byLine[line] = p
            profs[#profs + 1] = p
        else
            p.s, p.m = p.s or s, p.m or m
        end
        return p
    end
    for _, p in ipairs(self:Profs(key)) do addLine(lineOf(p.skillLine, p.n), p.n, p.s, p.m) end
    local owned = {}
    for _, e in ipairs(records.byOwner[key] or {}) do
        local name, rec = e[1], e[2]
        local line = lineOf(rec.skillLine, name)
        if addLine(line, name, tonumber(rec.skill), tonumber(rec.max)) then owned[#owned + 1] = { line, rec } end
    end

    local PM = profMats()
    for _, p in ipairs(profs) do
        local items = PM and PM.Items and PM:Items(p.skillLine)
        for id, e in pairs(items or {}) do
            local gray = tonumber(e[2]) or 0
            if not current or not p.s or gray <= 0 or p.s < gray then
                if set[id] == nil then set[id] = p.skillLine end
            end
        end
    end
    for _, o in ipairs(owned) do
        -- Training saves grey = the skill where the recipe stops giving
        -- points (maxTrivialLevel): gray at this character's skill or not.
        local p = byLine[o[1]]
        local skill = (p and p.s) or tonumber(o[2].skill)
        eachReagent(o[2], function(id, r)
            local gray = tonumber(r.grey)
            local spent = current and gray and gray > 0 and skill and skill >= gray
            if not spent and set[id] == nil then set[id] = o[1] end
        end)
    end
    table.sort(profs, function(a, b)
        if (a.s or 0) ~= (b.s or 0) then return (a.s or 0) > (b.s or 0) end
        return a.skillLine < b.skillLine
    end)
    matsCache[ck] = { set, profs, profsNow }
    return set, profs
end

--- The crafting professions that use this item: { { skillLine, name },
--- ... } A-Z. From the game's recipe lists and any recipes Training saved.
function Alts:ProfessionsForItem(item)
    local id = itemID(item)
    local out = {}
    if not id then return out end
    local seen = {}
    local function add(line, name)
        if line and not seen[line] and not isGathering(line) then
            seen[line] = true
            out[#out + 1] = { skillLine = line, name = profName(line, name) }
        end
    end
    local PM = profMats()
    if PM and PM.LinesFor then
        for _, line in ipairs(PM:LinesFor(id)) do add(line) end
    end
    -- Training's recipes by reagent, indexed once per read of its records.
    local t = trainingRecords()
    if not t.reagents then
        local by = {}
        for _, e in ipairs(t.list) do
            local name, rec = e[1], e[2]
            local line = lineOf(rec.skillLine, name)
            if line then
                eachReagent(rec, function(rid)
                    local lines = by[rid]
                    if not lines then lines = {} by[rid] = lines end
                    lines[#lines + 1] = { line, name }
                end)
            end
        end
        t.reagents = by
    end
    for _, e in ipairs(t.reagents[id] or {}) do add(e[1], e[2]) end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

--- The alts whose crafting professions use this item, highest skill
--- first: { { key, skillLine, name (profession), s }, ... }. Only included
--- alts of your faction it can be mailed to (opts.includeMe: you too, first
--- when you use it). opts.current: as MatsFor.
function Alts:CraftersFor(item, opts)
    opts = opts or {}
    local id = itemID(item)
    local out = {}
    if not id or not self:Enabled() then return out end
    local me = F.PlayerKey()
    local function add(key)
        local set, profs = self:MatsFor(key, { current = opts.current })
        local line = set[id]
        if not line then return end
        local s
        for _, p in ipairs(profs) do if p.skillLine == line then s = p.s end end
        out[#out + 1] = { key = key, skillLine = line, name = profName(line), s = s, isMe = key == me or nil }
    end
    if opts.includeMe then add(me) end
    -- The item's own half (bound, quest) once; each alt's half per row.
    local itemOk
    for _, row in ipairs(destinationRows()) do
        if row.mailable then
            if itemOk == nil then itemOk = itemReach(me, item) == true end
            if not itemOk then break end
            add(row.key)
        end
    end
    table.sort(out, function(a, b)
        if (a.isMe and true or false) ~= (b.isMe and true or false) then return a.isMe and true or false end
        if (a.s or 0) ~= (b.s or 0) then return (a.s or 0) > (b.s or 0) end
        return a.key < b.key
    end)
    return out
end

--------------------------------------------------------- Recipe learners

-- Recipe items (class 9) by subclass: the profession they teach (as
-- ForeverForge Training's PA.RECIPE_LINES), when the item index has no
-- required skill for one.
local RECIPE_LINES = { [1] = 165, [2] = 197, [3] = 202, [4] = 164, [5] = 185, [6] = 171, [7] = 129, [8] = 333, [9] = 356 }
local RECIPE_CLASS = 9

-- Training's recipe helpers (T.ProfAlts), or nil without Training.
local function trainingRecipes()
    local T = _G.ForeverForgeTraining
    local PA = type(T) == "table" and T.ProfAlts or nil
    if PA and type(PA.RecipeItem) == "function" then return PA end
    return nil
end

-- What a recipe item teaches: { item, line, need, recipe } or nil. From
-- Training when it's there (it also knows the recipe's own ID), else from
-- the item index: the profession it requires and the skill.
local function recipeInfo(id)
    local PA = trainingRecipes()
    if PA then
        local ri = call(PA.RecipeItem, id)
        if type(ri) == "table" and ri.line then return ri end
    end
    local IX = F.ItemIndex
    local info = IX and IX.Info and call(IX.Info, IX, id)
    local classID, subID
    if type(info) == "table" then classID, subID = tonumber(info.classID), tonumber(info.subclassID) end
    if classID == nil and C_Item and C_Item.GetItemInfoInstant then
        local ok, _, _, _, _, _, c, s = pcall(C_Item.GetItemInfoInstant, id)
        if ok then classID, subID = tonumber(c), tonumber(s) end
    end
    if classID ~= RECIPE_CLASS then return nil end
    local line = type(info) == "table" and tonumber(info.skill) or nil
    if not line or line == 0 then line = RECIPE_LINES[subID or -1] end
    if not line then return nil end
    local need = type(info) == "table" and tonumber(info.skillRank) or nil
    -- The spell it teaches (the game's own item effects): Training's saved
    -- recipe lists are by that ID, so "knows it" can be told.
    local teaches = type(info) == "table" and tonumber(info.teaches) or nil
    return { item = id, line = line, need = (need and need > 0) and need or nil, recipe = teaches }
end

-- One character's skill in a profession line (its own read, else the
-- recipe summary Training saved), and when it was read.
local function skillIn(v, line)
    for l, p in pairs(type(v.profs) == "table" and v.profs or {}) do
        if type(p) == "table" and (l == line or lineOf(l, p.n) == line) and tonumber(p.s) then
            return tonumber(p.s), p.at or (v.at and v.at.profs)
        end
    end
    local r = type(v.recipes) == "table" and v.recipes[line]
    if type(r) == "table" and tonumber(r.s) then return tonumber(r.s), r.at or (v.at and v.at.recipes) end
    return nil
end

-- Does this character know the recipe, by its saved recipe list? true,
-- false, or nil when that can't be told (no list, or no recipe ID).
local function knowsRecipe(v, ri)
    if not ri.recipe then return nil end
    local r = type(v.recipes) == "table" and v.recipes[ri.line]
    local learned = type(r) == "table" and r.learned
    if type(learned) ~= "string" then return nil end
    for x in string.gmatch(learned, "%d+") do
        if tonumber(x) == ri.recipe then return true end
    end
    return false
end

local LEARN_RANK = { can = 1, skill = 2, low = 3, knows = 4 }

--- The recipe items a character could learn now (plan AH-08): { {
--- item, line, need, skill, recipe (spell) }, ... } - its professions,
--- enough skill, and its saved recipe list says it doesn't know them yet
--- (recipes nobody can tell about are left out). Reads the whole item
--- index: on demand only. opts.line: one profession.
function Alts:RecipesToLearn(key, opts)
    opts = opts or {}
    local out = {}
    local IX = F.ItemIndex
    local v = viewOf(key or F.PlayerKey())
    if not v or not (IX and IX.Each) then return out end
    pcall(IX.Each, IX, RECIPE_CLASS, function(info)
        local line = tonumber(info.skill) or RECIPE_LINES[info.subclassID or -1]
        if line and (not opts.line or opts.line == line) then
            local s = skillIn(v, line)
            local need = tonumber(info.skillRank) or 0
            if s and s >= need and info.teaches then
                local ri = { item = info.id, line = line, need = need, recipe = info.teaches }
                if knowsRecipe(v, ri) == false then
                    out[#out + 1] = { item = info.id, line = line, need = need, skill = s, recipe = info.teaches }
                end
            end
        end
    end)
    table.sort(out, function(a, b)
        if a.need ~= b.need then return a.need > b.need end
        return a.item < b.item
    end)
    return out
end

--- Who can learn this recipe item, best first: { { key, profession (its
--- name), skillLine, skill, need (nil: no skill needed or not known),
--- state, at (when that skill was read) }, ... }. state: "can" (enough
--- skill, and the saved recipe list says it isn't known), "skill" (enough
--- skill; whether it's known already can't be told), "low" (only with
--- opts.all: short of the skill), "knows" (only with opts.knows: its saved
--- recipe list says it has it - listed last). A character known to have it
--- already is never listed otherwise. Included alts of your faction it can
--- be mailed to (as CraftersFor; opts.reach = false: any of them),
--- opts.includeMe: you too.
--- Second value when the list is empty: "off", "unknown" (still loading),
--- "notRecipe", "soulbound", "quest", "none".
function Alts:LearnersFor(item, opts)
    opts = opts or {}
    local out = {}
    if not self:Enabled() then return out, "off" end
    local id = itemID(item)
    if not id then return out, "unknown" end
    local ri = recipeInfo(id)
    if not ri then return out, "notRecipe" end
    local PA = trainingRecipes()
    local me = F.PlayerKey()
    local name = profName(ri.line)

    -- "Brandy knows" (opts.knows, plan AH-13): a character whose saved
    -- recipe list has it already, with the skill it was read at.
    local function knowsRow(key, v, s, at)
        if not s then s, at = skillIn(v, ri.line) end
        out[#out + 1] = { key = key, profession = name, skillLine = ri.line, skill = tonumber(s), need = ri.need,
            state = "knows", at = at, isMe = key == me or nil }
    end

    local function consider(key)
        local v = viewOf(key)
        if not v then return end
        local s, at = skillIn(v, ri.line)
        local state
        if PA and type(PA.RecipeStatus) == "function" then
            local st, ts, _, tat = call(PA.RecipeStatus, key, ri)
            if st == "knows" then
                if opts.knows then knowsRow(key, v, ts, tat) end
                return
            end
            if st == "can" then state = "can" end
            if not s and tonumber(ts) then s, at = tonumber(ts), tat end
        end
        if not s then return end
        if ri.need and s < ri.need then
            if not opts.all then return end
            state = "low"
        else
            local knows = knowsRecipe(v, ri)
            if knows == true then
                if opts.knows then knowsRow(key, v, s, at) end
                return
            end
            state = state or (knows == false and "can") or "skill"
        end
        out[#out + 1] = { key = key, profession = name, skillLine = ri.line, skill = s, need = ri.need,
            state = state, at = at, isMe = key == me or nil }
    end

    if opts.includeMe then consider(me) end
    local blocked
    local itemOk, itemWhy
    for _, row in ipairs(destinationRows()) do
        if opts.reach == false then
            consider(row.key)
        elseif row.mailable then
            if itemOk == nil then
                itemOk, itemWhy = itemReach(me, item)
                itemOk = itemOk == true
            end
            if not itemOk then
                blocked = itemWhy or "unknown"
                break
            end
            consider(row.key)
        end
    end
    table.sort(out, function(a, b)
        -- Who knows it already goes last, you too.
        if (a.state == "knows") ~= (b.state == "knows") then return b.state == "knows" end
        if (a.isMe and true or false) ~= (b.isMe and true or false) then return a.isMe and true or false end
        if LEARN_RANK[a.state] ~= LEARN_RANK[b.state] then return LEARN_RANK[a.state] < LEARN_RANK[b.state] end
        if (a.skill or 0) ~= (b.skill or 0) then return (a.skill or 0) > (b.skill or 0) end
        return a.key < b.key
    end)
    if #out == 0 then return out, blocked or "none" end
    return out
end

----------------------------------------------------- "Mail me" requests

-- "Brandy Mae, send me 2 Coarse Stone": asked by one of your characters
-- (FROM ALTS in a profession window...) of another of them. Account-wide
-- (ForeverForgeAltsDB.requests, never synced), one entry per item. Gone
-- after 14 days, once the giver mails it (Core/Mail.lua), or when either
-- character is forgotten. Records from before launch go at launch.
local REQUEST_LIFE = 14 * 24 * 3600
local REQUEST_MAX = 100
local NOTE_MAX = 80

local function requestList(create)
    local d = AS.DB()
    if not d then return nil end
    local list = d.requests
    if type(list) ~= "table" or (#list == 0 and next(list) ~= nil) then
        if not create and type(list) ~= "table" then return nil end
        list = {}
        d.requests = list
    end
    return list
end

local function pruneRequests(list)
    local now = F.Now()
    local launch = AS.Launch and AS.Launch() or nil
    local live = launch and now >= launch
    for i = #list, 1, -1 do
        local e = list[i]
        if type(e) ~= "table" or type(e.id) ~= "number" or type(e.from) ~= "string" or type(e.to) ~= "string"
            or type(e.at) ~= "number" or (tonumber(e.n) or 0) < 1
            or now - e.at > REQUEST_LIFE or e.at - now > REQUEST_LIFE or (live and e.at < launch) then
            table.remove(list, i)
        end
    end
end

--- Ask one of your characters to mail you something: spec = { from (the
--- giver's key), to (who asked; you when nil), items = { [itemID] = n },
--- source ("training"...), note (a recipe name...) }. The same item asked
--- of the same character again takes the new amount. True when saved;
--- false and why ("bad", "self", "unknown", "account") when not. Never
--- sends or fills anything: the giver's mailbox only says so.
function Alts:AddRequest(spec)
    if type(spec) ~= "table" or type(spec.from) ~= "string" or spec.from == "" or type(spec.items) ~= "table" then
        return false, "bad"
    end
    local from = AS.Resolve(spec.from)
    local to = AS.Resolve((type(spec.to) == "string" and spec.to ~= "") and spec.to or F.PlayerKey())
    if from == to then return false, "self" end
    local fv, tv = viewOf(from), viewOf(to)
    if not fv or not tv then return false, "unknown" end
    -- A linked account's character never sees this account's requests.
    if fv.account or tv.account then return false, "account" end
    local list = requestList(true)
    if not list then return false, "unknown" end
    pruneRequests(list)
    local note = type(spec.note) == "string" and spec.note:sub(1, NOTE_MAX) or nil
    local src = type(spec.source) == "string" and spec.source:sub(1, 24) or nil
    local added = 0
    for item, n in pairs(spec.items) do
        local id = itemID(item)
        n = math.floor(tonumber(n) or 0)
        if id and id > 0 and n > 0 then
            for i = #list, 1, -1 do
                local e = list[i]
                if e.from == from and e.to == to and e.id == id then table.remove(list, i) end
            end
            list[#list + 1] = { id = id, n = math.min(n, 99999), from = from, to = to, at = F.Now(), src = src, note = note }
            added = added + 1
        end
    end
    if added == 0 then return false, "bad" end
    while #list > REQUEST_MAX do table.remove(list, 1) end
    broadcast("FG_ALTS_CHANGED", from, "requests")
    return true
end

--- The live requests, newest first, as copies: { { id, n, from, to, at,
--- src, note }, ... }. opts.from / opts.to: only those characters';
--- opts.item: only that item.
function Alts:Requests(opts)
    opts = opts or {}
    local out = {}
    local list = requestList(false)
    if not list then return out end
    pruneRequests(list)
    local from = opts.from and AS.Resolve(opts.from)
    local to = opts.to and AS.Resolve(opts.to)
    local id = opts.item and itemID(opts.item)
    for i = #list, 1, -1 do
        local e = list[i]
        if (not from or e.from == from) and (not to or e.to == to) and (not id or e.id == id) then
            out[#out + 1] = { id = e.id, n = e.n, from = e.from, to = e.to, at = e.at, src = e.src, note = e.note }
        end
    end
    return out
end

--- Take requests away: from `from` to `to` (either nil: anyone) for
--- `item` (nil: every item). How many went.
function Alts:RemoveRequest(from, to, item)
    local list = requestList(false)
    if not list then return 0 end
    from, to = from and AS.Resolve(from), to and AS.Resolve(to)
    local id = item and itemID(item)
    local n, keys = 0, {}
    for i = #list, 1, -1 do
        local e = list[i]
        if type(e) == "table" and (not from or e.from == from) and (not to or e.to == to) and (not id or e.id == id) then
            table.remove(list, i)
            n = n + 1
            keys[e.from] = true
        end
    end
    for k in pairs(keys) do broadcast("FG_ALTS_CHANGED", k, "requests") end
    return n
end

--- `from` mailed `to` these items ({ [itemID] = n }): the requests they
--- cover shrink or go. Returns { { id, n (what was asked), sent, done } }.
function Alts:RequestsSent(from, to, counts)
    local out = {}
    local list = requestList(false)
    if not list or type(counts) ~= "table" then return out end
    from, to = AS.Resolve(from or F.PlayerKey()), AS.Resolve(to)
    pruneRequests(list)
    for i = #list, 1, -1 do
        local e = list[i]
        local sent = e.from == from and e.to == to and tonumber(counts[e.id]) or 0
        if sent > 0 then
            local asked = e.n
            if sent >= e.n then
                table.remove(list, i)
            else
                e.n = e.n - sent
            end
            out[#out + 1] = { id = e.id, n = asked, sent = math.min(sent, asked), done = sent >= asked }
        end
    end
    if #out > 0 then broadcast("FG_ALTS_CHANGED", from, "requests") end
    return out
end

-------------------------------------------------- Who you're mailing now

-- { key, how } while you mail or trade one of your characters (Mass Mail &
-- Trade says so). Never saved, never the focus alt.
local recipient

--- Who the letter or trade open now is for: key, "mailing" | "trading" -
--- or nil.
function Alts:Recipient()
    if recipient then return recipient.key, recipient.how end
    return nil
end

--- Say who you're mailing / trading now (key, "mailing" or "trading"), or
--- that it's over (nil). Tells the suite: FG_ALT_RECIPIENT(key | nil, how).
function Alts:SetRecipient(key, how)
    if key ~= nil then
        if type(key) ~= "string" then return false end
        key = AS.Resolve(key)
        if not viewOf(key) then return false end
    end
    local old = recipient
    if key == nil and old == nil then return true end
    if old and key == old.key and how == old.how then return true end
    -- The same rule as Mass Mail & Trade's R.SetContext: the how given,
    -- else the one before (so a clear still says what ended).
    local h = key and how or (old and old.how) or how
    if old and key == old.key and h == old.how then return true end
    broadcast("FG_ALT_RECIPIENT", key, h)
    -- (The listener below keeps it, also when a module broadcasts itself;
    -- this stores the very same.)
    recipient = key and { key = key, how = h } or nil
    return true
end

------------------------------------------------- The Characters window

--- Open the Characters window (UI/AltsFind.lua) on one item: who has it.
function Alts:ShowItem(link)
    local AF = F.AltsFind
    if AF and AF.Open then return AF:Open("item", link) end
    return self:Open()
end

--- Open the Characters window on a tab ("find", "view", "item", "profs")
--- with its argument; Your characters when there's no such window.
function Alts:Open(tab, arg)
    local AF = F.AltsFind
    if AF and AF.Open then return AF:Open(tab, arg) end
    local P = F.AltsPage
    if P and P.Open then
        P:Open()
        return true
    end
    return nil
end

------------------------------------------------------------------- Roles

-- What a character is for (plan DATA-14, GAP-28): "main", "bank" (the
-- one-per-faction Bank box, SetBank), "de" (disenchanter) and "crafter".
-- Main is one per faction too; disenchanters and crafters can be several.
-- Saved in meta[key].roles; routing only reads roles the player set.
Alts.ROLES = { "main", "bank", "de", "crafter" }
Alts.ROLE_TEXT = { main = "Main", bank = "Bank alt", de = "Disenchanter", crafter = "Crafter" }
local ONE_PER_FACTION = { main = true }

--- Does this character have the role? (bank: its Bank box.)
function Alts:Role(key, role)
    if type(key) ~= "string" then return false end
    if role == "bank" then return self:IsBank(key) end
    local m = AS.Meta(AS.Resolve(key))
    return m and type(m.roles) == "table" and m.roles[role] and true or false
end

--- Every role a character has: { [role] = true }.
function Alts:Roles(key)
    local out = {}
    for _, r in ipairs(self.ROLES) do
        if self:Role(key, r) then out[r] = true end
    end
    return out
end

--- Give a character a role (on) or take it away. "bank" is SetBank; "main"
--- moves from whoever of that faction had it. True when saved.
function Alts:SetRole(key, role, on)
    if type(key) ~= "string" or not self.ROLE_TEXT[role] then return false end
    key = AS.Resolve(key)
    if role == "bank" then
        if on then self:SetBank(key) else self:SetBank(key, false) end
        return true
    end
    local d = AS.DB()
    local m = AS.Meta(key, true)
    if not d or not m then return false end
    if on then
        if ONE_PER_FACTION[role] then
            local v = viewOf(key)
            local fac = v and v.faction
            for k, om in pairs(d.meta) do
                if k ~= key and type(om) == "table" and type(om.roles) == "table" and om.roles[role] then
                    local kv = viewOf(k)
                    if not kv or kv.faction == fac then
                        om.roles[role] = nil
                        if next(om.roles) == nil then om.roles = nil end
                    end
                end
            end
        end
        m.roles = type(m.roles) == "table" and m.roles or {}
        m.roles[role] = true
    elseif type(m.roles) == "table" then
        m.roles[role] = nil
        if next(m.roles) == nil then m.roles = nil end
    end
    markDirty()
    broadcast("FG_ALT_SETTINGS_CHANGED", key, "roles")
    return true
end

--- The included characters of your faction with this role: { key, ... }
--- (opts: faction = "all", includeMe, includeExcluded).
function Alts:WithRole(role, opts)
    opts = opts or {}
    local out = {}
    for _, row in ipairs(listRows(self, { faction = opts.faction, includeMe = opts.includeMe,
        includeExcluded = opts.includeExcluded })) do
        if self:Role(row.key, role) then out[#out + 1] = row.key end
    end
    return out
end

--------------------------------------------------------- Stat rankings

--- The three stats a character ranks gear by, as saved: { s1, s2, s3, at,
--- by } - by is the key of the character the edit was made on ("self":
--- its own Core » Upgrades). nil when never saved.
function Alts:Stats(key)
    local m = AS.Meta(AS.Resolve(key or F.PlayerKey()))
    local st = m and type(m.stats) == "table" and m.stats or nil
    if not st then return nil end
    return { s1 = st.s1, s2 = st.s2, s3 = st.s3, at = st.editedAt or st.at, by = st.editedBy or st.by }
end

--- Set another character's three stats from here (plan GEAR-03): stamped
--- now, by you; that character takes them into its own settings at its
--- next login. No stats (all nil) = its class default. Your own key writes
--- your Core » Upgrades settings. True when saved.
function Alts:SetStats(key, s1, s2, s3)
    if type(key) ~= "string" then return false end
    key = AS.Resolve(key)
    local me = F.PlayerKey()
    local picks = { s1, s2, s3 }
    if key == me then
        local C = F.Config
        if not (C and C.Write) then return false end
        for i = 1, 3 do pcall(C.Write, C, "core", "upgrades.stat" .. i, picks[i], "char") end
        return true
    end
    local v = viewOf(key)
    if not v or v.countsOnly then return false end
    local m = AS.Meta(key, true)
    if not m then return false end
    m.stats = { s1 = s1, s2 = s2, s3 = s3, at = F.Now(), by = me }
    local UP = F.Upgrade
    if UP and UP.Forget then pcall(UP.Forget, UP, key) end
    upgradeCache[key] = nil
    markDirty()
    broadcast("FG_ALTS_CHANGED", key, "stats")
    return true
end

---------------------------------------------------------- Focus picker

local DOT = " \194\183 "

local function className(class)
    if type(class) ~= "string" then return nil end
    local t = _G.LOCALIZED_CLASS_NAMES_MALE
    if type(t) == "table" and type(t[class]) == "string" then return t[class] end
    return class:sub(1, 1) .. class:sub(2):lower()
end

--- "Warlock 24", "Warlock", "level 24" or "".
function Alts:ClassLevel(key)
    local v = viewOf(key)
    if not v then return "" end
    local c, l = className(v.class), tonumber(v.level)
    if c and l then return c .. " " .. l end
    return c or (l and ("level " .. l)) or ""
end

-- The alt Auto takes with no item: the one played most recently that you
-- can mail and isn't the bank.
local function recentAlt()
    for _, row in ipairs(listRows(Alts, { mailableOnly = true })) do
        if not row.bank then return row.key end
    end
    return nil
end

--- The rows a focus picker shows (W:AltPicker, plan 2.10), top to bottom:
--- { { value ("auto" | "me" | "any" | key), text, sub, age, key, class,
--- color, roles, selected }, ... } - Auto (with who it takes now), Only
--- you, Any alt, then the alts you can mail, most recently played first
--- (opts.all: every included alt of your faction).
function Alts:FocusChoices(opts)
    opts = opts or {}
    local cur = self:FocusValue()
    local out = {}
    local auto = recentAlt()
    out[#out + 1] = { value = "auto", text = "Auto", selected = cur == "auto",
        sub = auto and ("now: " .. self:Name(auto, { plain = true })) or "nobody yet" }
    out[#out + 1] = { value = "me", text = "Only you", selected = cur == "me" }
    out[#out + 1] = { value = "any", text = "Any alt", selected = cur == "any" }
    for _, row in ipairs(self:List({ mailableOnly = not opts.all })) do
        out[#out + 1] = { value = row.key, key = row.key, text = self:Name(row), plain = row.display,
            sub = self:ClassLevel(row.key), age = self:AgeText(row.key, "seen", { color = true }),
            class = row.class, color = row.color, roles = self:Roles(row.key), selected = cur == row.key }
    end
    return out
end

--- The picker's own label: "Auto (Brandy Mae)", "Only you", "Any alt" or
--- the alt's name (plain text).
function Alts:FocusLabel()
    local v = self:FocusValue()
    if v == "me" then return "Only you" end
    if v == "any" then return "Any alt" end
    if v == "auto" then
        local k = recentAlt()
        return k and ("Auto (" .. self:Name(k, { plain = true }) .. ")") or "Auto"
    end
    return self:Name(v, { plain = true })
end

------------------------------------------------------------ Age banner

Alts.BANNER_LOCS = { { "equip", "gear" }, { "bags", "bags" }, { "bank", "bank" }, { "mail", "mail" } }

--- The banner's words (plan DATA-16): "Viewing Brandy Mae · Warlock 24"
--- and "gear 2h · bags 2h · mail not seen yet" (each age tinted when old).
--- locs: { { src, label }, ... } (Alts.BANNER_LOCS by default). nil for
--- a character nobody knows.
function Alts:BannerText(key, locs)
    local v = viewOf(key)
    if not v then return nil end
    local cl = self:ClassLevel(key)
    local top = "Viewing " .. self:Name(key) .. (cl ~= "" and (DOT .. cl) or "")
    local parts = {}
    for _, L in ipairs(locs or self.BANNER_LOCS) do
        local src = type(L) == "table" and L[1] or L
        local label = type(L) == "table" and (L[2] or L[1]) or L
        local t = self:AgeText(key, src, { color = true })
        if t ~= "" then
            if t:find("not seen yet", 1, true) or t:find("counts only", 1, true) or t:find("never", 1, true) then
                parts[#parts + 1] = t
            else
                parts[#parts + 1] = label .. " " .. t
            end
        end
    end
    return top, table.concat(parts, DOT)
end

--- A one-line strip for a window that shows an alt's data: "| Viewing
--- Brandy Mae · Warlock 24 · gear 2h · bags 2h  [x]" - neutral, the left
--- edge in the class color, never shown for the playing character. Fixed
--- height (opts.height, 22): the caller keeps room for it, so nothing
--- moves when it hides (safe on frames locked in combat). opts.onBack(key):
--- the [x] ("Back to you") - clear only that window's own choice there.
--- Returns the frame: :SetKey(key, locs), :Refresh() -> shown.
function Alts:AgeBanner(parent, key, locs, opts)
    local M = F.Media
    if not (parent and M and M.Label and F.NewFrame) then return nil end
    opts = opts or {}
    local b = F.NewFrame("Frame", nil, parent)
    b:SetHeight(opts.height or 22)
    if M.CreatePanel then M:CreatePanel(b, "inset") end
    b.edge = b:CreateTexture(nil, "ARTWORK")
    b.edge:SetTexture((M.texture and M.texture.blank) or "Interface\\Buttons\\WHITE8X8")
    b.edge:SetWidth(3)
    b.edge:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    b.edge:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 1, 1)
    local color = M.color or {}
    b.text = M:Label(b, "", "body", 11, color.text)
    b.text:SetPoint("LEFT", b, "LEFT", 10, 0)
    b.text:SetPoint("RIGHT", b, "RIGHT", opts.onBack and -24 or -6, 0)
    b.text:SetJustifyH("LEFT")
    if b.text.SetWordWrap then b.text:SetWordWrap(false) end
    if opts.onBack then
        local x = F.NewFrame("Button", nil, b)
        x:SetSize(18, 18)
        x:SetPoint("RIGHT", b, "RIGHT", -3, 0)
        x.label = M:Label(x, "\195\151", "display", 13, color.textMuted)
        x.label:SetPoint("CENTER", 0, 0)
        x:SetScript("OnClick", function() pcall(opts.onBack, b.key) end)
        x:SetScript("OnEnter", function(self)
            if self.label.SetTextColor then self.label:SetTextColor(1, 1, 1) end
            local tip = _G.GameTooltip
            if tip then
                tip:SetOwner(self, "ANCHOR_TOP")
                tip:SetText("Back to you")
                tip:Show()
            end
        end)
        x:SetScript("OnLeave", function(self)
            local c = color.textMuted
            if type(c) == "table" and self.label.SetTextColor then self.label:SetTextColor(c[1], c[2], c[3]) end
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
        b.back = x
    end
    function b:SetKey(k, l)
        self.key = k
        if l then self.locs = l end
        return self:Refresh()
    end
    function b:Refresh()
        local A = F.Alts
        local k = self.key
        if not (A and k) or k == F.PlayerKey() or not A:Get(k) then
            self:Hide()
            return false
        end
        local top, ages = A:BannerText(k, self.locs)
        self.text:SetText(top .. ((ages and ages ~= "") and (DOT .. ages) or ""))
        local v = A:Get(k)
        local c = v and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[v.class]
        if type(c) == "table" and c.r then self.edge:SetVertexColor(c.r, c.g, c.b) else self.edge:SetVertexColor(0.5, 0.5, 0.5) end
        self:Show()
        return true
    end
    b.key, b.locs = key, locs
    b:Refresh()
    return b
end

------------------------------------------------------- Gear by item string

local GEAR_WHERE = { b = "bags", k = "bank", m = "mail" }

-- The link for a saved item string, or nil while it loads (asked for).
local function linkOfString(s)
    if type(s) ~= "string" then return nil end
    local ok, name, link = pcall(F.API.GetItemInfo, s)
    if ok and name and link then return link end
    local id = itemID(s)
    if id and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return nil
end
Alts.LinkOf = linkOfString

--- A character's weapons and armor (not worn) by item string, so a random
--- suffix stays itself (plan DATA-05): { { s, id, n, where ("bags" |
--- "bank" | "mail"), bound, at (that place's read) }, ... }. filter: {
--- where, unbound = true, id }.
function Alts:GearOn(key, filter)
    filter = filter or {}
    local v = viewOf(key or F.PlayerKey())
    local out = {}
    if not v or type(v.gear) ~= "table" or not AS.GearPlaces then return out end
    for s, packed in pairs(v.gear) do
        local id = type(s) == "string" and itemID(s)
        if id and (not filter.id or id == filter.id) then
            for _, p in ipairs(AS.GearPlaces(packed)) do
                local where = GEAR_WHERE[p.where]
                if where and (not filter.where or filter.where == where) and (not filter.unbound or not p.bound) then
                    out[#out + 1] = { s = s, id = id, n = p.n, where = where, bound = p.bound, at = (stampOf(v, where)) }
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.where ~= b.where then return a.where < b.where end
        return a.s < b.s
    end)
    return out
end

--- How many copies of exactly this item (suffix and all) a character holds,
--- worn left out; nil when its gear was never read.
function Alts:GearCount(key, link)
    local v = viewOf(key or F.PlayerKey())
    local s = AS.ItemString(link)
    if not v or not s or type(v.gear) ~= "table" then return nil end
    local n = 0
    for _, p in ipairs(AS.GearPlaces(v.gear[s])) do n = n + p.n end
    return n
end

--- Gear your alts hold that would be an upgrade for YOU (plan GEAR-05):
--- { { key, s, link, n, where, at, deltas }, ... } biggest gain first.
--- Only unbound copies, on included alts of your faction that can mail you.
--- Second value: true while some item is still loading (ask again).
function Alts:UpgradesForMe()
    local UP = F.Upgrade
    local out, pending = {}, false
    if not (UP and UP.Verdict) or not self:Enabled() then return out, false end
    local me = F.PlayerKey()
    for _, row in ipairs(listRows(self, {})) do
        if self:CanReach(row.key, me) == true then
            for _, g in ipairs(self:GearOn(row.key, { unbound = true })) do
                local link = linkOfString(g.s)
                if not link then
                    pending = true
                else
                    local ok, v, pend, deltas = pcall(UP.Verdict, UP, link)
                    if ok and pend then
                        pending = true
                    elseif ok and v == "up" then
                        out[#out + 1] = { key = row.key, s = g.s, link = link, n = g.n, where = g.where, at = g.at,
                            deltas = deltas }
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if UP.Better and UP.Better(a.deltas or {}, b.deltas or {}) then return true end
        if UP.Better and UP.Better(b.deltas or {}, a.deltas or {}) then return false end
        if a.key ~= b.key then return a.key < b.key end
        return a.s < b.s
    end)
    return out, pending
end

--- Every included alt of your faction this gear beats (plan GEAR-02),
--- with why it can't have it when it can't: { { key, verdict ("up" | nil),
--- deltas, blocked ("level" | "armor" | "weapon" | "class" | nil),
--- unreachable (a CanReach reason | nil), reachDetail ("pickup": binds when
--- picked up) }, ... } - wearable and mailable first, then by gain.
--- Second value: true while something is still loading.
function Alts:UpgradeCandidates(link, opts)
    opts = opts or {}
    local UP = F.Upgrade
    local out, pending = {}, false
    if not link or not (UP and UP.VerdictFor) then return out, false end
    local me = F.PlayerKey()
    local itemOk, itemWhy, itemDetail = itemReach(me, link)
    for _, row in ipairs(listRows(self, { faction = opts.faction, includeExcluded = opts.includeExcluded })) do
        local p = self:Profile(row.key)
        if p then
            local ok, v, pend, deltas, why, better, all = pcall(UP.VerdictFor, UP, link, p)
            if ok and pend then
                pending = true
            elseif ok and (v == "up" or (better and why and why ~= "unknown")) then
                local e = { key = row.key, verdict = v, deltas = deltas or all, blocked = v ~= "up" and why or nil }
                -- (The alt's half of CanReach: the roster row's.)
                local reach, rwhy, rdetail = row.mailable == true or false, row.reason, nil
                if reach == true and itemOk ~= true then reach, rwhy, rdetail = itemOk, itemWhy, itemDetail end
                if reach ~= true then e.unreachable, e.reachDetail = rwhy or "unknown", rdetail end
                out[#out + 1] = e
            end
        end
    end
    local function rank(e) return (e.verdict == "up" and 0 or 2) + (e.unreachable and 1 or 0) end
    table.sort(out, function(a, b)
        if rank(a) ~= rank(b) then return rank(a) < rank(b) end
        if UP.Better and UP.Better(a.deltas or {}, b.deltas or {}) then return true end
        if UP.Better and UP.Better(b.deltas or {}, a.deltas or {}) then return false end
        return a.key < b.key
    end)
    return out, pending
end

--- The worn item an alt would swap out for this one (the weaker of two
--- rings...): link (nil = empty slot), slot, its gear read stamp; nil,
--- nil, nil, true while loading.
function Alts:WornFor(key, link)
    local UP = F.Upgrade
    local p = self:Profile(key)
    if not (p and UP and UP.WornFor) then return nil end
    local worn, slot, pend = UP:WornFor(link, p)
    if pend then return nil, nil, nil, true end
    local v = viewOf(key)
    return worn, slot, v and v.at and v.at.equip or nil
end

------------------------------------------------------------ Can they use it

--- Which of an item's needs a character meets (plan TIP-06), in the order
--- class > level > armor/weapon skill > profession skill: { verdict =
--- "yes" | "no" | "partial" (some met, some can't be told) | "unknown",
--- reason (the first not met, or the first unknown), class, level, prof,
--- skill (each "yes" | "no" | "unknown", nil when the item doesn't ask),
--- needLevel, needSkill = { line, rank }, at (when that character was
--- read) }. Unknown is never yes.
function Alts:UseCheck(key, item)
    local out = { verdict = "unknown", reason = "unknown" }
    local p = self:Profile(key)
    local link = type(item) == "table" and (item.link or item.itemID) or item
    if not p or link == nil then return out end
    local v = viewOf(key)
    if v and not v.isMe then out.at = (v.at and (v.at.prof or v.at.xp)) or v.seen end
    local ok, name, _, _, _, minLevel, _, _, _, _, _, _, classID = pcall(F.API.GetItemInfo, link)
    if not ok or not name then return out end
    local UP = F.Upgrade
    -- Class.
    if UP and UP.ClassesOf then
        local okC, allowed, loading = pcall(UP.ClassesOf, link)
        if okC and loading then
            out.class = "unknown"
        elseif okC and type(allowed) == "table" then
            if not p.class then
                out.class = "unknown"
            else
                -- ClassesOf keys its set by lower-case name.
                local male, female = _G.LOCALIZED_CLASS_NAMES_MALE, _G.LOCALIZED_CLASS_NAMES_FEMALE
                local function has(n) return type(n) == "string" and allowed[string.lower(n)] or false end
                local fits = has(p.class) or has(className(p.class))
                    or (type(male) == "table" and has(male[p.class]))
                    or (type(female) == "table" and has(female[p.class]))
                out.class = fits and "yes" or "no"
            end
        end
    end
    -- Level.
    minLevel = tonumber(minLevel) or 0
    if minLevel > 1 then
        out.needLevel = minLevel
        if not tonumber(p.level) then out.level = "unknown"
        else out.level = tonumber(p.level) >= minLevel and "yes" or "no" end
    end
    -- Armor and weapon skill: asked as if level and class were met.
    if (classID == 2 or classID == 4) and UP and UP.CanWearFor then
        local probe = {}
        for k, x in pairs(p) do probe[k] = x end
        probe.level = math.max(tonumber(p.level) or 0, minLevel, 1)
        probe.class = p.class
        local okW, wear, why = pcall(UP.CanWearFor, link, probe, 0)
        if okW and wear == true then out.prof = "yes"
        elseif okW and wear == false and (why == "armor" or why == "weapon") then out.prof = "no"
        elseif okW and wear == false and why == "class" then out.class = "no"
        else out.prof = out.prof or "unknown" end
    end
    -- Profession skill (patterns, profession tools, crafted gear).
    local IX = F.ItemIndex
    local info = IX and IX.Info and call(IX.Info, IX, itemID(link))
    if type(info) == "table" and info.skill then
        out.needSkill = { line = info.skill, rank = info.skillRank or 0 }
        local s = v and skillIn(v, lineOf(info.skill) or info.skill)
        if s then
            out.skill = s >= (info.skillRank or 0) and "yes" or "no"
        elseif v and (type(v.profs) == "table" or v.isMe) then
            out.skill = "no"          -- its professions were read: it has none of that
        else
            out.skill = "unknown"
        end
    end
    local firstNo, firstUnknown, anyYes
    for _, part in ipairs({ "class", "level", "prof", "skill" }) do
        local s = out[part]
        if s == "no" and not firstNo then firstNo = part end
        if s == "unknown" and not firstUnknown then firstUnknown = part end
        if s == "yes" then anyYes = true end
    end
    if firstNo then
        out.verdict, out.reason = "no", firstNo
    elseif firstUnknown then
        out.verdict, out.reason = anyYes and "partial" or "unknown", firstUnknown
    else
        out.verdict, out.reason = "yes", nil
    end
    return out
end

--------------------------------------------------------------- Bag sizes

-- Bag families (the game's bits) -> who uses that kind of bag: a class or
-- a profession line.
local FAMILY_USERS = {
    [1] = { class = "HUNTER" }, [2] = { class = "HUNTER" }, [4] = { class = "WARLOCK" },
    [8] = { line = 165 }, [16] = { line = 773 }, [32] = { line = 182, line2 = 171 }, [64] = { line = 333 },
    [128] = { line = 202 }, [512] = { line = 755 }, [1024] = { line = 186 },
}
local bagCache = {}

-- "16 Slot Bag" -> 16, from the item's tooltip lines.
local function slotsFromTooltip(item)
    local TI = C_TooltipInfo
    local data
    if TI and TI.GetHyperlink and type(item) == "string" then data = call(TI.GetHyperlink, item)
    elseif TI and TI.GetItemByID then data = call(TI.GetItemByID, itemID(item)) end
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    local fmt = type(_G.CONTAINER_SLOTS) == "string" and _G.CONTAINER_SLOTS or "%d Slot %s"
    local pattern = "^" .. fmt:gsub("%%d", "(%%d+)"):gsub("%%s", ".+") .. "$"
    for _, line in ipairs(data.lines) do
        local text = type(line) == "table" and line.leftText
        if type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
            local n = tonumber(text:match(pattern)) or tonumber(text:match("^(%d+) Slot"))
            if n then return n end
        end
    end
    return nil
end

--- A bag item's size and family: slots, family (0 = any item), or nil
--- (not a bag, or not loaded yet - second value true then).
function Alts:BagInfoOf(item)
    local id = itemID(item)
    if not id then return nil end
    local hit = bagCache[id]
    if hit then return hit[1], hit[2] end
    if not (C_Item and C_Item.GetItemInfoInstant) then return nil end
    local ok, _, _, _, equipLoc, _, classID = pcall(C_Item.GetItemInfoInstant, id)
    if not ok or (equipLoc ~= "INVTYPE_BAG" and equipLoc ~= "INVTYPE_QUIVER" and classID ~= 1 and classID ~= 11) then
        return nil
    end
    local slots = slotsFromTooltip(type(item) == "string" and item or ("item:" .. id))
    if not slots then return nil, true end
    local family = tonumber(C_Item.GetItemFamily and call(C_Item.GetItemFamily, id)) or 0
    if equipLoc == "INVTYPE_QUIVER" and family == 0 then family = 1 end
    bagCache[id] = { slots, family }
    return slots, family
end

--- A character's bags as last read: { carried = { { bag, slots, family },
--- ... }, bank = { ... } | nil, at, bankAt } - an empty bag slot has 0
--- slots. nil when never read.
function Alts:BagSizes(key)
    local v = viewOf(key or F.PlayerKey())
    local f = v and type(v.free) == "table" and v.free
    if not f or type(f.sizes) ~= "string" then return nil end
    -- Only slots an ordinary bag fits: never the reagent bag slot (older
    -- reads saved it as an "empty slot").
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    local lastGeneral = _G.NUM_BAG_SLOTS or 4
    local function parse(s, carried)
        local list = {}
        for bag, n, fam in string.gmatch(s or "", "(%-?%d+):(%d+):(%d+)") do
            bag = tonumber(bag)
            if bag > 0 and bag ~= reagent and (not carried or bag <= lastGeneral) then
                list[#list + 1] = { bag = bag, slots = tonumber(n), family = tonumber(fam) }
            end
        end
        return list
    end
    return { carried = parse(f.sizes, true), bank = f.bankSizes and parse(f.bankSizes) or nil,
        at = v.at and v.at.free, bankAt = v.at and v.at.bankFree }
end

local function usesFamily(v, family)
    for bit, who in pairs(FAMILY_USERS) do
        if math.floor(family / bit) % 2 == 1 then
            if who.class and v.class == who.class then return true end
            for _, line in ipairs({ who.line, who.line2 }) do
                if line and skillIn(v, line) then return true end
            end
        end
    end
    return false
end

--- Who this bag would be bigger for (plan GEAR-07): { { key, from (its
--- smallest bag: 0 = an empty slot), to (this bag), where ("bags" |
--- "bank"), at }, ... } - empty slots first, then the biggest gain. Only
--- included alts of your faction you can mail; a special bag (quiver,
--- soul, herb, enchanting...) only for alts whose class or profession uses
--- it. Second value: true while the bag's size is loading.
function Alts:BiggerBagFor(item)
    local out = {}
    local slots, family = self:BagInfoOf(item)
    if not slots then return out, family == true end
    family = family or 0
    for _, row in ipairs(listRows(self, { mailableOnly = true })) do
        local v = viewOf(row.key)
        local sizes = v and self:BagSizes(row.key)
        if sizes and (family == 0 or usesFamily(v, family)) then
            local best
            for _, place in ipairs({ { "bags", sizes.carried, sizes.at }, { "bank", sizes.bank, sizes.bankAt } }) do
                local smallest
                for _, b in ipairs(place[2] or {}) do
                    -- An empty slot takes any bag; a bag of the same kind is replaced.
                    if b.slots == 0 or b.family == family then
                        if not smallest or b.slots < smallest then smallest = b.slots end
                    end
                end
                if smallest and smallest < slots and (not best or smallest < best.from) then
                    best = { key = row.key, from = smallest, to = slots, where = place[1], at = place[3] }
                end
            end
            if best then out[#out + 1] = best end
        end
    end
    table.sort(out, function(a, b)
        if (a.from == 0) ~= (b.from == 0) then return a.from == 0 end
        if (a.to - a.from) ~= (b.to - b.from) then return (a.to - a.from) > (b.to - b.from) end
        return a.key < b.key
    end)
    return out
end

------------------------------------------------------------ Skill ranks

--- A character's rank in a skill line (weapon skills, defense,
--- lockpicking...): rank, max, at - nil when never read.
function Alts:SkillRank(key, skillID)
    local v = viewOf(key or F.PlayerKey())
    local s = v and type(v.skills) == "table" and v.skills[tonumber(skillID) or skillID]
    if type(s) ~= "string" then return nil end
    local r, m = s:match("^(%d+):(%d+)")
    if not r then return nil end
    return tonumber(r), tonumber(m), v.at and v.at.skills
end

--- Its rank in the weapon skill this weapon uses (plan GEAR-08): rank,
--- max, skillID, at - nil when not a weapon or never read.
function Alts:WeaponSkill(key, link)
    local UP = F.Upgrade
    local id = UP and UP.WeaponSkillFor and UP.WeaponSkillFor(link)
    if not id then return nil end
    local r, m, at = self:SkillRank(key, id)
    if not r then return nil end
    return r, m, id, at
end

-------------------------------------------------------------- Lockboxes

-- Lockboxes and the Lockpicking they need (plan TIP-08), from the game's
-- own lock table (the item index's lockSkill).
local LOCKPICKING = 633

--- The Lockpicking a lockbox needs, or nil.
function Alts:LockNeed(item)
    local id = itemID(item)
    local IX = F.ItemIndex
    local info = id and IX and IX.Info and call(IX.Info, IX, id)
    return type(info) == "table" and tonumber(info.lockSkill) or nil
end

--- Who can open this lockbox: { { key, rank, need, can, at }, ... } -
--- characters with Lockpicking (you too, first, with opts.includeMe),
--- the ones who can first. Empty for an item that isn't a known lockbox.
function Alts:Openers(item, opts)
    opts = opts or {}
    local need = self:LockNeed(item)
    local out = {}
    if not need then return out end
    local me = F.PlayerKey()
    for _, row in ipairs(listRows(self, { includeMe = opts.includeMe })) do
        local r, _, at = self:SkillRank(row.key, LOCKPICKING)
        if r then out[#out + 1] = { key = row.key, rank = r, need = need, can = r >= need, at = at, isMe = row.key == me or nil } end
    end
    table.sort(out, function(a, b)
        if (a.isMe and true or false) ~= (b.isMe and true or false) then return a.isMe and true or false end
        if a.can ~= b.can then return a.can end
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.key < b.key
    end)
    return out
end

------------------------------------------------------------- Enchanters

-- Where gear goes -> the words its enchants start with ("Enchant Bracer -").
local ENCHANT_SLOT = {
    INVTYPE_WRIST = { "Bracer" }, INVTYPE_CHEST = { "Chest" }, INVTYPE_ROBE = { "Chest" },
    INVTYPE_CLOAK = { "Cloak" }, INVTYPE_FEET = { "Boots" }, INVTYPE_HAND = { "Gloves" },
    INVTYPE_SHIELD = { "Shield" }, INVTYPE_2HWEAPON = { "2H Weapon", "Weapon" },
    INVTYPE_WEAPON = { "Weapon" }, INVTYPE_WEAPONMAINHAND = { "Weapon" }, INVTYPE_WEAPONOFFHAND = { "Weapon" },
}
local ENCHANTING = 333

--- Enchanters who know an enchant for where this gear goes (plan GAP-03):
--- { { key, skill, enchants = { names }, at }, ... } best skill first.
--- From the recipes Training saved on each character; included alts of
--- your faction (opts.includeMe: you too).
function Alts:EnchantersFor(link, opts)
    opts = opts or {}
    local out = {}
    if not link or not (C_Item and C_Item.GetItemInfoInstant) then return out end
    local ok, _, _, _, equipLoc = pcall(C_Item.GetItemInfoInstant, link)
    local words = ok and ENCHANT_SLOT[equipLoc]
    if not words then return out end
    local allowed = {}
    for _, row in ipairs(listRows(self, { includeMe = opts.includeMe })) do allowed[row.key] = true end
    local byKey = {}
    eachTrainingRecord(function(name, rec)
        local owner = type(rec.owner) == "string" and AS.Resolve(rec.owner)
        if owner and allowed[owner] and lineOf(rec.skillLine, name) == ENCHANTING then
            for _, r in ipairs(rec.recipes) do
                if type(r) == "table" and r.learned ~= false and type(r.name) == "string" then
                    for _, w in ipairs(words) do
                        if r.name:find("^Enchant " .. w .. " %- ") then
                            local e = byKey[owner]
                            if not e then
                                e = { key = owner, skill = tonumber(rec.skill), enchants = {}, at = rec.at }
                                byKey[owner] = e
                                out[#out + 1] = e
                            end
                            e.enchants[#e.enchants + 1] = r.name
                            break
                        end
                    end
                end
            end
        end
    end)
    table.sort(out, function(a, b)
        if (a.skill or 0) ~= (b.skill or 0) then return (a.skill or 0) > (b.skill or 0) end
        return a.key < b.key
    end)
    return out
end

------------------------------------------------- More about each character

--- Guild and rank (plan GAP-08): name, rank, at - nil when never read;
--- false when it was read with no guild.
function Alts:Guild(key)
    local v = viewOf(key or F.PlayerKey())
    local g = v and v.guild
    if type(g) ~= "table" then return nil end
    if not g.n then return false, nil, v.at and v.at.guild end
    return g.n, g.r, v.at and v.at.guild
end

--- The included characters of your faction in a guild: { key, ... }.
function Alts:GuildMates(guild)
    local out = {}
    for _, row in ipairs(listRows(self, { includeMe = true })) do
        if self:Guild(row.key) == guild then out[#out + 1] = row.key end
    end
    return out
end

--- The most worn item (plan GAP-10): percent left, slot, broken items, at.
function Alts:Durability(key)
    local v = viewOf(key or F.PlayerKey())
    local d = v and v.dur
    if type(d) ~= "table" then return nil end
    return d.p, d.s, d.b or 0, v.at and v.at.dur
end

--- Where its hearthstone goes (plan WORLD-13): place, at.
function Alts:Hearth(key)
    local v = viewOf(key or F.PlayerKey())
    if not v or type(v.bind) ~= "string" then return nil end
    return v.bind, v.at and v.at.bind
end

--- Where it logged out (plan WORLD-14): { m (map ID), x, y (0-1), z (zone
--- name) }, when.
function Alts:Position(key)
    local v = viewOf(key or F.PlayerKey())
    if not v or type(v.pos) ~= "table" then return nil end
    return v.pos, v.logoutAt or (v.at and v.at.pos)
end

--- Instance lockouts still running (plan WORLD-20): { { n (name), e
--- (resets at), r (raid), p ("2/9") }, ... }, at.
function Alts:Lockouts(key)
    local v = viewOf(key or F.PlayerKey())
    local out = {}
    if not v or type(v.lockouts) ~= "table" then return out, v and v.at and v.at.lockouts end
    local t = F.Now()
    for _, e in ipairs(v.lockouts) do
        if type(e) == "table" and tonumber(e.e) and e.e > t then out[#out + 1] = e end
    end
    return out, v.at and v.at.lockouts
end

--- /played as last asked (plan GAP-11): total seconds, this level's, at.
function Alts:Played(key)
    local v = viewOf(key or F.PlayerKey())
    local p = v and v.played
    if type(p) ~= "table" then return nil end
    return p.t, p.l, v.at and v.at.played
end

----------------------------------------------- Flight paths (probe first)

--- Is there flight path data to show (plan GAP-05, probe 12)? True once a
--- flight map has said which nodes a character knows.
function Alts:HasFlightData()
    for _, v in pairs(allViews()) do
        if type(v.taxi) == "table" and next(v.taxi) ~= nil then return true end
    end
    return false
end

--- The flight paths a character knows: { [node ID or name] = true }, at -
--- nil when no flight map was ever opened on it.
function Alts:FlightPaths(key)
    local v = viewOf(key or F.PlayerKey())
    if not v or type(v.taxi) ~= "table" then return nil end
    return v.taxi, v.at and v.at.taxi
end

--- Which included alts know this flight path: { { key, at }, ... }, and
--- how many have no flight data yet.
function Alts:KnowsFlight(node)
    local out, unknown = {}, 0
    for _, row in ipairs(listRows(self, {})) do
        local set, at = self:FlightPaths(row.key)
        if not set then unknown = unknown + 1
        elseif set[node] then out[#out + 1] = { key = row.key, at = at } end
    end
    return out, unknown
end

------------------------------------ Currencies and collections (probe first)

--- A character's own currencies (account-wide ones left out): { [id] = n
--- }, at - nil when never read.
function Alts:Currencies(key)
    local v = viewOf(key or F.PlayerKey())
    if not v or v.at == nil or v.at.currency == nil then return nil end
    return type(v.currency) == "table" and v.currency or {}, v.at.currency
end

--- Who holds a currency (plan GAP-12): { { key, n, at }, ... } most first.
function Alts:CurrencyHolders(id)
    local out = {}
    for _, row in ipairs(listRows(self, {})) do
        local c, at = self:Currencies(row.key)
        local n = c and tonumber(c[id])
        if n and n > 0 then out[#out + 1] = { key = row.key, n = n, at = at } end
    end
    table.sort(out, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.key < b.key
    end)
    return out
end

--- Are mounts per character on this client (plan GAP-13)? "character"
--- when two characters of this account have read different lists,
--- "account" when every list read is the same (two or more), nil when it
--- can't be told yet.
function Alts:CollectionScope(kind)
    if kind ~= "mounts" then return nil end
    local lists, n = {}, 0
    for _, v in pairs(allViews()) do
        if not v.account and type(v.mounts) == "string" and v.mounts ~= "" then
            n = n + 1
            lists[v.mounts] = true
        end
    end
    if n < 2 then return nil end
    local distinct = 0
    for _ in pairs(lists) do distinct = distinct + 1 end
    return distinct > 1 and "character" or "account"
end

--- The included alts that have a mount (by mount ID), only when mounts are
--- per character: { { key, at }, ... }.
function Alts:MountOwners(mountID)
    local out = {}
    if self:CollectionScope("mounts") ~= "character" then return out end
    local want = tostring(mountID)
    for _, row in ipairs(listRows(self, {})) do
        local v = viewOf(row.key)
        if v and type(v.mounts) == "string" then
            for id in v.mounts:gmatch("%d+") do
                if id == want then out[#out + 1] = { key = row.key, at = v.at and v.at.mounts } break end
            end
        end
    end
    return out
end

--------------------------------------------------------- Ignore and friends

--- A character's ignore and friends lists (plan GAP-09): { ignore = {
--- names }, friends = { names } }, at.
function Alts:Social(key)
    local v = viewOf(key or F.PlayerKey())
    if not v or type(v.social) ~= "table" then return nil end
    return v.social, v.at and v.at.social
end

--- Names `fromKey` ignores that this character doesn't (read live).
function Alts:IgnoreMissing(fromKey)
    local s = self:Social(fromKey)
    local out = {}
    local FL = C_FriendList
    if not s or type(s.ignore) ~= "table" or not (FL and FL.IsIgnored) then return out end
    local me = F.CharacterName and F.CharacterName()
    for _, name in ipairs(s.ignore) do
        if name ~= me and not call(FL.IsIgnored, name) then out[#out + 1] = name end
    end
    return out
end

--- Copy `fromKey`'s ignore list to this character (a COPY button: one
--- click). Up to `max` (25) names; returns how many were asked for.
function Alts:CopyIgnores(fromKey, max)
    local FL = C_FriendList
    if not (FL and FL.AddIgnore) then return 0 end
    if InCombatLockdown and InCombatLockdown() then return 0 end
    local n = 0
    for _, name in ipairs(self:IgnoreMissing(fromKey)) do
        if n >= (max or 25) then break end
        if pcall(FL.AddIgnore, name) then n = n + 1 end
    end
    return n
end

------------------------------------------------------------- Gold over time

--- A character's gold samples (one per login and logout, plan GAP-15):
--- { { t, c }, ... } oldest first.
function Alts:GoldHistory(key)
    local v = viewOf(key or F.PlayerKey())
    local out = {}
    if not v or type(v.goldHist) ~= "string" then return out end
    local any = false
    for t, c in v.goldHist:gmatch("(%d+):(%d+)") do
        out[#out + 1] = { t = tonumber(t), c = tonumber(c) }
        if tonumber(c) > 0 then any = true end
    end
    -- The zeros saved at logout before core 2.7.0 (F.KnownMoney) weren't
    -- real: left out, unless the character never had any gold.
    if any then
        for i = #out, 1, -1 do if out[i].c == 0 then table.remove(out, i) end end
    end
    return out
end

--- How the gold of you and your included alts moved over the last `secs`
--- (7 days): total, { { key, label ("you" | name), delta }, ... } biggest
--- first. Each character only between its own logins; you up to now.
function Alts:GoldChange(secs)
    local since = F.Now() - (secs or 7 * 86400)
    local me = F.PlayerKey()
    local total, parts = 0, {}
    for _, row in ipairs(listRows(self, { includeMe = true, accounts = false })) do
        local hist = self:GoldHistory(row.key)
        if #hist > 0 then
            local base
            for _, e in ipairs(hist) do
                if e.t <= since then base = e.c end
            end
            if base == nil then base = hist[1].c end
            local latest = hist[#hist].c
            if row.key == me then latest = (F.KnownMoney and F.KnownMoney()) or latest end
            local delta = (latest or 0) - (base or 0)
            if delta ~= 0 and (#hist > 1 or row.key == me) then
                total = total + delta
                parts[#parts + 1] = { key = row.key, label = row.key == me and "you" or self:Name(row.key, { plain = true }),
                    delta = delta }
            end
        end
    end
    table.sort(parts, function(a, b)
        if math.abs(a.delta) ~= math.abs(b.delta) then return math.abs(a.delta) > math.abs(b.delta) end
        return a.key < b.key
    end)
    return total, parts
end

-------------------------------------------------- Played on another PC

--- Characters this PC missed play on (plan GAP-36): { { key, level = {
--- from, to }, money (change), played (seconds), at, since }, ... }.
function Alts:Missed()
    local d = AS.DB()
    local out = {}
    for key, e in pairs(d and type(d.missed) == "table" and d.missed or {}) do
        if type(e) == "table" and viewOf(key) then
            out[#out + 1] = { key = key, level = e.level, money = e.money, played = e.played, at = e.at, since = e.since }
        end
    end
    table.sort(out, function(a, b) return (a.at or 0) > (b.at or 0) end)
    return out
end

--- Done with it (one character, or all).
function Alts:ClearMissed(key)
    local d = AS.DB()
    if not d or type(d.missed) ~= "table" then return end
    if key then d.missed[key] = nil else d.missed = nil end
    broadcast("FG_ALTS_CHANGED", key, "missed")
end

----------------------------------------------------------- Waiting on alts

--- What waits for a character next time it plays (plan SRCH-04): { {
--- kind ("rested" | "mail" | "requests" | "queued" | "bagsFull" | "dur"),
--- text, at, est }, ... }.
function Alts:Waiting(key)
    local out = {}
    local v = viewOf(key)
    if not v or v.isMe then return out end
    local _, share, est = self:Rested(key)
    if share and share >= 0.25 then
        out[#out + 1] = { kind = "rested", text = "rested " .. math.floor(share * 100 + 0.5) .. "%",
            at = v.logoutAt or (v.at and v.at.xp), est = est }
    end
    local AM = F.AltMail
    if AM and AM.Summary then
        local ok, text = pcall(AM.Summary, AM, key)
        if ok and type(text) == "string" then
            out[#out + 1] = { kind = "mail", text = "mail: " .. text, at = v.at and v.at.mail }
        end
    end
    local reqs = self:Requests({ from = key })
    if #reqs > 0 then
        out[#out + 1] = { kind = "requests", text = #reqs .. (#reqs == 1 and " thing" or " things") .. " asked of it",
            at = reqs[#reqs].at }
    end
    local FB = _G.ForeverForgeBags
    local AG = FB and FB.AltGroups
    -- Only while Bags' alt groupings are on (as Core/Mail.lua asks): off,
    -- nothing is set aside, whatever its lists still hold.
    local groupsOn = AG and AG.Enabled and select(2, pcall(AG.Enabled, AG)) == true
    if groupsOn and AG.Items then
        local ok, items = pcall(AG.Items, AG, key)
        if ok and type(items) == "table" and #items > 0 then
            out[#out + 1] = { kind = "queued", text = #items .. (#items == 1 and " item" or " items") .. " set aside for it" }
        end
    end
    local f = type(v.free) == "table" and v.free
    if f and tonumber(f.bags) == 0 and tonumber(f.bagsTotal) and f.bagsTotal > 0 then
        out[#out + 1] = { kind = "bagsFull", text = "bags full", at = v.at and v.at.free }
    end
    local p = self:Durability(key)
    if p and p < 25 then out[#out + 1] = { kind = "dur", text = "gear at " .. p .. "%", at = v.at and v.at.dur } end
    return out
end

------------------------------------------------------------- Professions

--- The included alt of your faction best at a profession (plan AH-09):
--- key, skill, max, at (opts.includeMe: you too; opts.reach: only alts you
--- can mail). nil when nobody has it.
function Alts:BestProfession(skillLine, opts)
    opts = opts or {}
    local line = lineOf(skillLine) or skillLine
    local bestKey, bestS, bestM, bestAt
    for _, row in ipairs(listRows(self, { includeMe = opts.includeMe, mailableOnly = opts.reach })) do
        local v = viewOf(row.key)
        local s, at
        if v then s, at = skillIn(v, line) end
        if s and (not bestS or s > bestS) then
            local p = self:Prof(row.key, line)
            bestKey, bestS, bestM, bestAt = row.key, s, p and p.m, at
        end
    end
    return bestKey, bestS, bestM, bestAt
end

--- What a character's crafting could use to gain skill now (plan AH-08):
--- { itemID, ... } for one profession line (nil: all of them).
function Alts:SkillUpMats(key, skillLine)
    local set = self:MatsFor(key, { current = true })
    local out = {}
    for id, line in pairs(set) do
        if not skillLine or line == skillLine then out[#out + 1] = id end
    end
    table.sort(out)
    return out
end

--------------------------------------------------------------- Disenchant

-- NO SKILL GATE ON FOREVER (tested in game by Parzival and sageris,
-- 11-19): any character with Enchanting (one that knows Disenchant) can
-- disenchant any green or better weapon or armor, whatever its item level.
-- DisenchantSkill says it needs Enchanting 1, confirmed. Set
-- Alts.DE_NO_GATE to false only for a client that has Classic's table.
Alts.DE_NO_GATE = true

-- (With DE_NO_GATE off:) the Enchanting a disenchant needs, by item level
-- (Classic's table). Used only once it is confirmed on this client (plan
-- probe 9): Alts.DE_CONFIRMED in code, or a hand-entered dev probe
-- (`/forge probe de yes|no`, ForeverForgeAltsDB.probe["de.thresholds"])
-- on that one PC. Until then every answer says assumed = true and nothing
-- is routed to a disenchanter.
Alts.DE_CONFIRMED = false
local DE_STEPS = { { 20, 1 }, { 25, 25 }, { 30, 50 }, { 35, 75 }, { 40, 100 }, { 45, 125 }, { 50, 150 },
    { 55, 175 }, { 60, 200 } }

local function deConfirmed()
    local AP = F.AltProbe
    local e = AP and AP.Get and call(AP.Get, "de.thresholds")
    if type(e) == "table" and type(e.value) == "boolean" then return e.value end
    return Alts.DE_CONFIRMED == true
end

--- The Enchanting skill a disenchant of this item needs: need, assumed
--- (true until the probe confirms the table; with Alts.DE_NO_GATE always
--- 1, not assumed - any Enchanting will do) - nil when it can't be
--- disenchanted (not a green, blue or purple weapon or armor, or
--- F.NoDisenchant says so) or isn't loaded (second value "pending").
function Alts:DisenchantSkill(item)
    local id = itemID(item)
    if not id then return nil end
    local IX = F.ItemIndex
    local info = IX and IX.Info and call(IX.Info, IX, id)
    local quality, ilvl, classID
    if type(info) == "table" then
        quality, ilvl, classID = info.quality, info.itemLevel, info.classID
    else
        local ok, name, _, q, lvl, _, _, _, _, _, _, _, cls = pcall(F.API.GetItemInfo, item)
        if not ok or not name then return nil, "pending" end
        quality, ilvl, classID = q, lvl, cls
    end
    if (classID ~= 2 and classID ~= 4) or not quality or quality < 2 or quality > 4 then return nil end
    if F.NoDisenchant then
        local ok, no = pcall(F.NoDisenchant, id)
        if ok and no then return nil end
    end
    if Alts.DE_NO_GATE then return 1, false end
    ilvl = tonumber(ilvl) or 0
    local need = 225
    for _, step in ipairs(DE_STEPS) do
        if ilvl <= step[1] then need = step[2] break end
    end
    if quality == 3 and need < 25 then need = 25 end
    if quality == 4 and need < 225 then need = 225 end
    return need, not deConfirmed()
end

--- Who can disenchant this: { { key, skill, need, can, at, de (has the
--- Disenchanter role) }, ... } - you first with opts.includeMe, then the
--- ones who can, best skill first; second value: assumed (the skill table
--- isn't confirmed on this client yet). Empty when it can't be
--- disenchanted.
function Alts:Disenchanters(item, opts)
    opts = opts or {}
    local out = {}
    local need, assumed = self:DisenchantSkill(item)
    if not need then return out, assumed == "pending" end
    local me = F.PlayerKey()
    for _, row in ipairs(listRows(self, { includeMe = opts.includeMe })) do
        local v = viewOf(row.key)
        local s, at
        if v then s, at = skillIn(v, ENCHANTING) end
        if s then
            out[#out + 1] = { key = row.key, skill = s, need = need, can = s >= need, at = at,
                de = self:Role(row.key, "de") or nil, isMe = row.key == me or nil }
        end
    end
    table.sort(out, function(a, b)
        if (a.isMe and true or false) ~= (b.isMe and true or false) then return a.isMe and true or false end
        if a.can ~= b.can then return a.can end
        if a.skill ~= b.skill then return a.skill > b.skill end
        return a.key < b.key
    end)
    return out, assumed
end

-- "1g 20s", "45s", "30c": a short amount for one line.
local function shortMoney(c)
    c = math.floor((tonumber(c) or 0) + 0.5)
    local g, sv, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return sv > 0 and (g .. "g " .. sv .. "s") or (g .. "g") end
    if sv > 0 then return sv .. "s" end
    return cp .. "c"
end

local function itemWords(id)
    local IX = F.ItemIndex
    local n = IX and IX.Name and call(IX.Name, IX, id)
    if type(n) ~= "string" or n == "" then n = call(F.API.GetItemInfo, id) end
    return (type(n) == "string" and n ~= "") and n or ("item " .. tostring(id))
end

--- What disenchanting this is worth next to selling it on the auction
--- house (plan BAGS-05), from ForeverForge Auction's results and prices
--- when it's installed: { yield = { { id, n (about how many one
--- disenchant gives), chance }, ... } likeliest first, dust ("about 3
--- Strange Dust"), de (copper one disenchant makes on average, nil while a
--- result has no price), ah (copper the auction house pays after its cut
--- and deposits, nil with no price), wins ("de" | "ah" | nil: can't tell),
--- text ("DE: about 3 Strange Dust · AH: 1g 20s net") }. nil without
--- Auction, or when it can't be disenchanted. `where` (optional): which
--- copy - { bag, slot } or { guid } - for its random suffix, which its
--- link may not show (Auction prices each suffix on its own).
--- noSuffixPrice: true when its suffix has no auction price yet (it may
--- be worth far more than the dust - tomzi1's 4g gloves).
function Alts:DisenchantValue(item, where)
    local AU = _G.ForeverForgeAuction
    local Mk = type(AU) == "table" and AU.Market or nil
    if type(Mk) ~= "table" or type(Mk.DisenchantResults) ~= "function" then return nil end
    local id = itemID(item)
    if not id then return nil end
    local link = (type(item) == "string" and item:find("|H", 1, true)) and item or nil
    local results = call(Mk.DisenchantResults, id, link)
    if type(results) ~= "table" or #results == 0 then return nil end
    local out = { yield = {} }
    for _, r in ipairs(results) do
        local rid, lo, hi = tonumber(r[2]), tonumber(r[3]) or 1, tonumber(r[4]) or tonumber(r[3]) or 1
        if rid then out.yield[#out.yield + 1] = { id = rid, n = (lo + hi) / 2, chance = tonumber(r[1]) or 0 } end
    end
    table.sort(out.yield, function(a, b) return a.chance > b.chance end)
    local first = out.yield[1]
    if not first then return nil end
    out.dust = "about " .. math.max(1, math.floor(first.n + 0.5)) .. " " .. itemWords(first.id)
    if type(Mk.Evaluate) == "function" then
        local val = call(Mk.Evaluate, Mk, id, link, true, false, nil, nil, nil, type(where) == "table" and where or nil)
        if type(val) == "table" then
            if val.deKnown and tonumber(val.deValue) then out.de = tonumber(val.deValue) end
            if tonumber(val.ahNet) then out.ah = tonumber(val.ahNet) end
            if val.noSuffixPrice then out.noSuffixPrice = true end
        end
    end
    if out.de and out.ah then out.wins = out.ah > out.de and "ah" or "de" end
    out.text = "DE: " .. out.dust .. (out.ah and (" \194\183 AH: " .. shortMoney(math.max(0, out.ah)) .. " net") or "")
    return out
end

--------------------------------------------------------- Quest objectives

--- Your alts' open quests that need this item (plan BAGS-08): { { key,
--- quest (ID), title, have, need, at }, ... } still short first. From each
--- character's saved quest log (Core/AutoQuest.lua's "quests" section).
-- Objective text -> the item it names (false: none), shared by every
-- character's log: the same "Linen Cloth: 3/10" is matched once. Texts
-- that named no item are asked again once items have loaded since
-- (GET_ITEM_INFO_RECEIVED: a name the game didn't know may be known now).
local objectiveItems, objectiveCount = {}, 0
local OBJECTIVE_MAX = 4000
local objectiveRetry, objectiveRetryAt = false, 0
local OBJECTIVE_RETRY = 5          -- seconds between those second looks

local function objectiveItem(WA, text)
    local hit = objectiveItems[text]
    if hit == nil then
        hit = call(WA.ObjectiveItem, WA, text) or false
        if objectiveCount >= OBJECTIVE_MAX then
            wipe(objectiveItems)
            objectiveCount = 0
        end
        objectiveItems[text] = hit
        objectiveCount = objectiveCount + 1
    end
    return hit or nil
end

-- One character's open objectives by the item they need: { src (its quests
-- table), unmatched (some text named no item), [itemID] = { { quest,
-- title, have, need }, ... } }. Built when first asked after its log
-- changed (markDirty "quests" drops it; a new log table does too).
local function questsOf(WA, key, v)
    local q = type(v.quests) == "table" and v.quests or false
    local idx = questIndex[key]
    if idx and idx.src == q then return idx end
    idx = { src = q, byItem = {} }
    for qid, e in pairs(q and type(q.log) == "table" and q.log or {}) do
        if type(e) == "table" and type(e.o) == "table" and not e.c then
            -- Each quest's first objective naming an item counts for it.
            local done = {}
            for _, text in ipairs(e.o) do
                if type(text) == "string" then
                    local id = objectiveItem(WA, text)
                    if not id then
                        idx.unmatched = true
                    elseif not done[id] then
                        done[id] = true
                        local have, need = text:match("(%d+)%s*/%s*(%d+)")
                        have, need = tonumber(have), tonumber(need)
                        if not need or (have or 0) < need then
                            local list = idx.byItem[id]
                            if not list then list = {} idx.byItem[id] = list end
                            list[#list + 1] = { quest = qid, title = e.t, have = have, need = need }
                        end
                    end
                end
            end
        end
    end
    questIndex[key] = idx
    return idx
end

-- Items loaded since the texts that named none were read: those texts are
-- matched again (at most every OBJECTIVE_RETRY seconds, when asked).
local function retryObjectives()
    if not objectiveRetry then return end
    local clock = GetTime and GetTime() or 0
    if clock - objectiveRetryAt < OBJECTIVE_RETRY then return end
    objectiveRetry, objectiveRetryAt = false, clock
    local any = false
    for text, id in pairs(objectiveItems) do
        if id == false then
            objectiveItems[text] = nil
            objectiveCount = objectiveCount - 1
            any = true
        end
    end
    if not any then return end
    for key, idx in pairs(questIndex) do
        if idx.unmatched then questIndex[key] = nil end
    end
    wipe(questCache)
end

function Alts:QuestNeeds(item, opts)
    opts = opts or {}
    local id = itemID(item)
    local out = {}
    local WA = F.WorldAlts
    if not id or not (WA and WA.ObjectiveItem) then return out end
    retryObjectives()
    local ck = id .. (opts.includeMe and "|me" or "")
    if questCache[ck] then return questCache[ck] end
    local me = F.PlayerKey()
    for _, row in ipairs(listRows(self, { includeMe = opts.includeMe })) do
        local v = viewOf(row.key)
        local list = v and questsOf(WA, row.key, v).byItem[id]
        for _, e in ipairs(list or {}) do
            out[#out + 1] = { key = row.key, quest = e.quest, title = e.title, have = e.have, need = e.need,
                at = v.at and v.at.quests, isMe = row.key == me or nil }
        end
    end
    questCache[ck] = out
    table.sort(out, function(a, b)
        if (a.isMe and true or false) ~= (b.isMe and true or false) then return a.isMe and true or false end
        return a.key < b.key
    end)
    return out
end

----------------------------------------------------------- Never suggest

local NO_SUGGEST_MAX = 500

--- When this item was marked "Don't suggest for alts" (account-wide, plan
--- BAGS-11), or nil.
function Alts:NoSuggest(item)
    local d = AS.DB()
    local id = itemID(item)
    local t = d and id and type(d.noSuggest) == "table" and d.noSuggest[id]
    return t or nil
end

--- Mark (on) or clear an item: no alt is suggested for it any more (a
--- purchase made for an alt still counts).
function Alts:SetNoSuggest(item, on)
    local d = AS.DB()
    local id = itemID(item)
    if not d or not id then return false end
    if type(d.noSuggest) ~= "table" then d.noSuggest = {} end
    if on then
        d.noSuggest[id] = F.Now()
        local n, oldest, oldID = 0, nil, nil
        for k, t in pairs(d.noSuggest) do
            n = n + 1
            if not oldest or t < oldest then oldest, oldID = t, k end
        end
        if n > NO_SUGGEST_MAX and oldID then d.noSuggest[oldID] = nil end
    else
        d.noSuggest[id] = nil
        if next(d.noSuggest) == nil then d.noSuggest = nil end
    end
    broadcast("FG_ALT_SETTINGS_CHANGED", nil, "noSuggest")
    return true
end

--- Every item marked: { itemID, ... }.
function Alts:NoSuggestList()
    local d = AS.DB()
    local out = {}
    for id in pairs(d and type(d.noSuggest) == "table" and d.noSuggest or {}) do out[#out + 1] = id end
    table.sort(out)
    return out
end

--------------------------------------------------------------- Who wants it

--- Everyone who could use this item, and why (plan AH-18, WORLD-16): { {
--- key, why ("upgrade" | "recipe" | "materials" | "quest" | "ammo" | "class
--- reagent" | "intent" | "request" | ...), detail, at }, ... } best first.
--- The Destination rules' answers (one per alt), then requests asked of
--- anyone for it. opts: as Destinations.
function Alts:Wants(item, opts)
    local out = {}
    local list = self:Destinations(item, opts)
    local seen = {}
    for _, e in ipairs(list) do
        seen[e.key] = true
        out[#out + 1] = { key = e.key, why = e.reason, detail = e.detail, rule = e.rule }
    end
    local id = itemID(item)
    if id then
        for _, r in ipairs(self:Requests({ item = id })) do
            if not seen[r.to] and r.to ~= F.PlayerKey() then
                seen[r.to] = true
                out[#out + 1] = { key = r.to, why = "request", detail = r, at = r.at }
            end
        end
    end
    return out
end

------------------------------------------- Shared places (probe first)

--- How many of an item the account bank holds (plan GAP-18): n, at, by
--- (who read it) - nil when no account bank was ever read (this client
--- may have none).
function Alts:AccountBank(item)
    local d = AS.DB()
    local b = d and type(d.accountBank) == "table" and d.accountBank
    if not b then return nil end
    local id = itemID(item)
    local n = id and AS.UnpackCounts(b.items)[id] or 0
    return n, b.at, b.by
end

--- The guild banks read that hold an item (plan GAP-19): { { guild, n,
--- tabs (read), numTabs, at (oldest tab read with it) }, ... }. Tabs never
--- shown aren't counted (unknown, not none).
function Alts:GuildBanks(item)
    local d = AS.DB()
    local out = {}
    local id = itemID(item)
    if not id or not d or type(d.guildBanks) ~= "table" then return out end
    for _, g in pairs(d.guildBanks) do
        if type(g) == "table" and type(g.tabs) == "table" then
            local n, tabs, at = 0, 0, nil
            for _, tab in pairs(g.tabs) do
                if type(tab) == "table" then
                    tabs = tabs + 1
                    local c = AS.UnpackCounts(tab.items)[id]
                    if c then
                        n = n + c
                        if not at or (tab.at or 0) < at then at = tab.at end
                    end
                end
            end
            if n > 0 then out[#out + 1] = { guild = g.name, n = n, tabs = tabs, numTabs = g.numTabs, at = at } end
        end
    end
    table.sort(out, function(a, b) return a.n > b.n end)
    return out
end

------------------------------------------------------------ Ammo supply

--- What a character's ranged weapon fires and how much of it its bags held
--- (plan VEND-05): kind ("arrow" | "bullet"), have, weapon (item string),
--- at (bags read) - nil when it has no bow, crossbow or gun saved.
function Alts:Ammo(key)
    local v = viewOf(key or F.PlayerKey())
    local w = v and type(v.equip) == "table" and v.equip[18]
    if not w or not (C_Item and C_Item.GetItemInfoInstant) then return nil end
    -- Bows and crossbows fire arrows (2), guns bullets (3).
    local okW, _, _, _, _, _, wc, ws = pcall(C_Item.GetItemInfoInstant, itemID(w))
    if not okW or wc ~= 2 then return nil end
    local sub = (ws == 2 or ws == 18) and 2 or (ws == 3 and 3) or nil
    if not sub then return nil end
    local have = 0
    for id, n in pairs(type(v.bags) == "table" and v.bags or {}) do
        local ok, _, _, _, _, _, c, s = pcall(C_Item.GetItemInfoInstant, id)
        if ok and c == 6 and s == sub then have = have + (tonumber(n) or 0) end
    end
    return sub == 2 and "arrow" or "bullet", have, w, (stampOf(v, "bags"))
end

------------------------------------------------------------------- Size

--- One character's alt data: bytes, { [section] = bytes }.
function Alts:CharSize(key)
    if not AS.CharSize then return 0, {} end
    return AS.CharSize(key)
end

--- The characters over the size budget (about 12 KB each): { { key,
--- bytes, biggest }, ... }.
function Alts:OverBudget()
    if not AS.OverBudget then return {} end
    return AS.OverBudget()
end

----------------------------------------------------- More destination rules

-- The rest of the bag ladder (plan 2.10). Each answers only for the alts
-- ctx.rows allows (included, your faction, mailable; bound and quest items
-- never get here), and never when it's yours to use.

-- An alt's open quest still needs it, and your own log doesn't (74).
Alts:RegisterDestinationRule("altquest", 74, function(_, ctx)
    if not ctx.itemID then return nil end
    local needs = Alts:QuestNeeds(ctx.itemID, { includeMe = true })
    if #needs == 0 or needs[1].isMe then return nil end
    local out = {}
    for _, e in ipairs(needs) do
        out[#out + 1] = { key = e.key, reason = "quest", detail = e }
    end
    return out
end)

-- Disenchanting (64): only to an alt you made a Disenchanter, with the
-- skill for it, and only once the skill table is confirmed on this client
-- (probe 9). Never an upgrade for you.
Alts:RegisterDestinationRule("altde", 64, function(_, ctx)
    if not ctx.itemID then return nil end
    local need, assumed = Alts:DisenchantSkill(ctx.link or ctx.itemID)
    if not need or assumed then return nil end
    local UP = F.Upgrade
    if UP and UP.Verdict then
        local ok, v, pending = pcall(UP.Verdict, UP, ctx.link or ctx.itemID)
        if not ok or pending then
            ctx.pending = true
            return nil
        end
        if v == "up" then return nil end
    end
    local out = {}
    for _, e in ipairs(Alts:Disenchanters(ctx.itemID)) do
        if e.de and e.can and not e.isMe then out[#out + 1] = { key = e.key, reason = "disenchant", detail = e } end
    end
    if #out == 0 then return out end
    -- With Auction's prices (BAGS-05): what it gives, and left out when
    -- the auction house pays more than the dust.
    local it = type(ctx.item) == "table" and ctx.item or nil
    local where = it and ((it.bag and it.slot and { bag = it.bag, slot = it.slot })
        or (type(it.guid) == "string" and { guid = it.guid })) or nil
    local worth = Alts:DisenchantValue(ctx.link or ctx.itemID, where)
    if worth and worth.wins == "ah" then return nil end
    -- Its suffix has no auction price yet: it may be worth far more than
    -- the dust, so it's never sent off to be disenchanted on missing data.
    if worth and worth.noSuffixPrice then return nil end
    for _, a in ipairs(out) do
        local e = a.detail
        if worth then e.yield, e.deValue, e.ahNet, e.text = worth.yield, worth.de, worth.ah, worth.text end
    end
    return out
end)

-- Class reagents (Classic's): used only when the item index has the item
-- under that name.
local CLASS_REAGENTS = {
    [5140] = { "Flash Powder", "ROGUE" }, [5530] = { "Blinding Powder", "ROGUE" },
    [17020] = { "Arcane Powder", "MAGE" }, [17031] = { "Rune of Teleportation", "MAGE" },
    [17032] = { "Rune of Portals", "MAGE" }, [17056] = { "Light Feather", "MAGE", "PRIEST" },
    [17028] = { "Holy Candle", "PRIEST" }, [17029] = { "Sacred Candle", "PRIEST" },
    [17033] = { "Symbol of Divinity", "PALADIN" }, [21177] = { "Symbol of Kings", "PALADIN" },
    [17034] = { "Maple Seed", "DRUID" }, [17035] = { "Stranglethorn Seed", "DRUID" },
    [17036] = { "Ashwood Seed", "DRUID" }, [17037] = { "Hornbeam Seed", "DRUID" },
    [17038] = { "Ironwood Seed", "DRUID" }, [17021] = { "Wild Berries", "DRUID" },
    [17026] = { "Wild Thornroot", "DRUID" }, [17030] = { "Ankh", "SHAMAN" },
    [17057] = { "Shiny Fish Scales", "SHAMAN" }, [17058] = { "Fish Oil", "SHAMAN" },
    [5565] = { "Infernal Stone", "WARLOCK" }, [16583] = { "Demonic Figurine", "WARLOCK" },
}

--- The classes a class reagent is for: { [CLASS] = true }, or nil.
function Alts:ReagentClasses(item)
    local id = itemID(item)
    local e = id and CLASS_REAGENTS[id]
    if not e then return nil end
    local IX = F.ItemIndex
    if (IX and IX.Name and call(IX.Name, IX, id)) ~= e[1] then return nil end
    local out = {}
    for i = 2, #e do out[e[i]] = true end
    return out
end

-- Does this ranged weapon (an item string or link) fire this ammo
-- (subclass 2 arrows, 3 bullets)? Bows and crossbows arrows, guns bullets.
local function fires(weapon, ammoSub)
    local wid = itemID(weapon)
    if not wid or not (C_Item and C_Item.GetItemInfoInstant) then return false end
    local ok, _, _, _, _, _, wc, ws = pcall(C_Item.GetItemInfoInstant, wid)
    if not ok or wc ~= 2 then return false end
    if ws == 2 or ws == 18 then return ammoSub == 2 end
    if ws == 3 then return ammoSub == 3 end
    return false
end

local function byLevel(a, b)
    if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
    return a.key < b.key
end

-- Ammo and class reagents (63): ammo to an alt whose saved ranged weapon
-- fires it (warriors and rogues too), reagents to that class - only when
-- you can't use them yourself.
Alts:RegisterDestinationRule("altammo", 63, function(_, ctx)
    local id = ctx.itemID
    if not id or not (C_Item and C_Item.GetItemInfoInstant) then return nil end
    local ok, _, _, _, _, _, classID, sub = pcall(C_Item.GetItemInfoInstant, id)
    if not ok then return nil end
    local out = {}
    if classID == 6 and (sub == 2 or sub == 3) then
        local mine = call(_G.GetInventoryItemLink, "player", 18)
        if mine and fires(mine, sub) then return nil end
        for _, row in ipairs(ctx.rows) do
            local v = viewOf(row.key)
            local s = v and type(v.equip) == "table" and v.equip[18]
            if s and fires(s, sub) then out[#out + 1] = { key = row.key, reason = "ammo", level = v.level } end
        end
    else
        local classes = Alts:ReagentClasses(id)
        if not classes then return nil end
        local _, myClass = call(UnitClass, "player")
        if myClass and classes[myClass] then return nil end
        for _, row in ipairs(ctx.rows) do
            if row.class and classes[row.class] then out[#out + 1] = { key = row.key, reason = "class reagent", level = row.level } end
        end
    end
    table.sort(out, byLevel)
    return out
end)

-- A recipe an alt can learn now (21) - its saved recipe list says it
-- doesn't know it yet - and you can't.
Alts:RegisterDestinationRule("altrecipe", 21, function(_, ctx)
    if not ctx.itemID or itemClass(ctx.itemID) ~= RECIPE_CLASS then return nil end
    local list = Alts:LearnersFor(ctx.itemID, { includeMe = true })
    if #list == 0 or list[1].isMe then return nil end
    local out = {}
    for _, e in ipairs(list) do
        if e.state == "can" then out[#out + 1] = { key = e.key, reason = "recipe", detail = e } end
    end
    return out
end)

-- Food, drink, potions, scrolls and bandages far below your level (20):
-- to the alt closest above what they need (plan BAGS-19).
local CONSUMABLE_SUB = { [1] = true, [2] = true, [4] = true, [5] = true, [7] = true }
local CONSUMABLE_GAP = 10

Alts:RegisterDestinationRule("altconsumable", 20, function(_, ctx)
    local id = ctx.itemID
    local IX = F.ItemIndex
    local info = id and IX and IX.Info and call(IX.Info, IX, id)
    if type(info) ~= "table" or info.classID ~= 0 or not CONSUMABLE_SUB[info.subclassID] then return nil end
    local myLevel = tonumber((call(UnitLevel, "player"))) or 0
    -- Bandages ask for First Aid, not a level: to an alt 10+ levels below
    -- you whose First Aid is enough, the one closest above the need first.
    if info.subclassID == 7 and info.skill then
        local line = lineOf(info.skill) or info.skill
        local rank = tonumber(info.skillRank) or 0
        local out = {}
        for _, row in ipairs(ctx.rows) do
            local lvl, v = tonumber(row.level), viewOf(row.key)
            local s = v and skillIn(v, line)
            if lvl and s and s >= rank and lvl + CONSUMABLE_GAP <= myLevel then
                out[#out + 1] = { key = row.key, reason = "for its First Aid", level = lvl, skill = s }
            end
        end
        table.sort(out, function(a, b)
            if a.skill ~= b.skill then return a.skill < b.skill end
            return a.key < b.key
        end)
        return out
    end
    local need = tonumber(info.reqLevel) or 0
    if need < 1 then return nil end
    if myLevel < need + CONSUMABLE_GAP then return nil end
    local out = {}
    for _, row in ipairs(ctx.rows) do
        local lvl = tonumber(row.level)
        if lvl and lvl >= need and lvl < need + CONSUMABLE_GAP then
            out[#out + 1] = { key = row.key, reason = "for its level", level = lvl }
        end
    end
    table.sort(out, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        return a.key < b.key
    end)
    return out
end)

------------------------------------------------------------------ Size

--- About how much the alt data takes: total bytes, { [section] = bytes },
--- characters.
function Alts:Size() return AS.Size() end

--- The launch clear-out: { count, at, canUndo } or nil; UndoPrune puts it back.
function Alts:PruneInfo() return AS.PruneInfo() end
function Alts:UndoPrune() return AS.UndoPrune() end

------------------------------------------------------------------ Wiring

-- The linked accounts change by sync or paste. Core/Accounts.lua says so
-- (FG_ALTS_CHANGED nil, "linked"); an older one doesn't, so there's also a
-- light look now and then, and a rebuild when they moved.
local function linkedSignature()
    local ACC = F.Accounts
    if not (ACC and ACC.List) then return "" end
    local parts = {}
    for _, l in ipairs(call(ACC.List, ACC) or {}) do
        -- (The name too: a renamed account changes the "[account]" tags.)
        parts[#parts + 1] = tostring(l.id) .. ":" .. tostring(l.chars) .. ":" .. tostring(l.updated)
            .. ":" .. tostring(l.name)
    end
    return table.concat(parts, ";")
end

-- This character's key, read for a moment under its first name only
-- ("Walord-Realm": the surname not read yet). Core/AltStore.lua folds what
-- it saved then into the full key; FG_ALT_RENAMED(half, full) lets the
-- modules do the same with theirs. Only when it is surely this character:
-- the same first name and realm, and nothing saved under the half name
-- that belongs to another (its GUID).
local sessionHalf
local halfWatching = true     -- until this character's full key is seen

local function hasSurname(key) return type(key) == "string" and string.find(key, "^%S+ ") ~= nil end

local function realmOf(key) return string.match(tostring(key or ""), "%-([^%-]*)$") end

local function halfIsMine(half)
    local guid = call(_G.UnitGUID, "player")
    if type(guid) ~= "string" or guid == "" or (issecretvalue and issecretvalue(guid)) then return false end
    local d, inv = AS.DB(), AS.Inventory()
    if not d or not inv then return false end
    local function other(r) return type(r) == "table" and r.guid ~= nil and r.guid ~= guid end
    return not other(d.chars[half]) and not other(inv[half])
end

local function watchHalfKey()
    if not F.CharacterName() then return end
    local key = F.PlayerKey()
    if not hasSurname(key) then
        sessionHalf = key
        return
    end
    halfWatching = false
    local half = sessionHalf
    if not half then return end
    sessionHalf = nil
    if half == key or realmOf(half) ~= realmOf(key) then return end
    local first = string.match(stripRealm(key), "^(%S+)")
    if not first or stripRealm(half) ~= first then return end
    if not halfIsMine(half) then return end
    Alts.settledHalf = { from = half, to = key }
    broadcast("FG_ALT_RENAMED", half, key)
end
Alts.WatchHalfKey = watchHalfKey

F.Registry:On("FG_ALTS_CHANGED", function(key, section)
    if halfWatching then pcall(watchHalfKey) end
    -- A purchase or a request noted changes no character's data.
    if section == "intents" or section == "requests" then return end
    -- Heard from Accounts: the look below needn't say it again.
    if section == "linked" then linkedSig = linkedSignature() end
    -- Only what rests on that part of that character is worked out again
    -- (SetSection has already said so for its own; this is the rest).
    markDirty(section, key)
end)
F.Registry:On("FG_ALT_RENAMED", function(old, new)
    local c = charDB()
    if c and c.altFocus == old then c.altFocus = new end
    for _, e in ipairs(intentList(false) or {}) do
        if type(e) == "table" then
            if e.to == old then e.to = new end
            if e.by == old then e.by = new end
        end
    end
    for _, e in ipairs(requestList(false) or {}) do
        if type(e) == "table" then
            if e.from == old then e.from = new end
            if e.to == old then e.to = new end
        end
    end
    if recipient and recipient.key == old then recipient.key = new end
    markDirty()
end)
F.Registry:On("FG_ALT_FORGOTTEN", function(key)
    local list = intentList(false)
    for i = #(list or {}), 1, -1 do
        if type(list[i]) == "table" and list[i].to == key then table.remove(list, i) end
    end
    local reqs = requestList(false)
    for i = #(reqs or {}), 1, -1 do
        local e = reqs[i]
        if type(e) == "table" and (e.from == key or e.to == key) then table.remove(reqs, i) end
    end
    if recipient and recipient.key == key then recipient = nil end
end)
F.Registry:On("FG_ALT_RECIPIENT", function(key, how)
    if type(key) == "string" and key ~= "" then
        recipient = { key = key, how = how }
    else
        recipient = nil
    end
end)
F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
    if moduleKey == nil or (moduleKey == "core" and (path == nil or string.find(path, "^alts%."))) then
        markDirty()
    elseif moduleKey == "core" and string.find(path, "^upgrades%.") then
        -- Your ranked stats (or "show worse"): every gear answer.
        wipe(upgradeCache)
    end
end)

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
    markDirty()
    linkedSig = linkedSignature()
    pcall(watchHalfKey)
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(LINKED_CHECK, function()
            if halfWatching then pcall(watchHalfKey) end
            local sig = linkedSignature()
            if sig ~= linkedSig then
                linkedSig = sig
                markDirty()
                broadcast("FG_ALTS_CHANGED", nil, "linked")
            end
        end)
    end
end)

-- An item's info arrived: a quest objective that named no item may now
-- (QuestNeeds looks again, at most every few seconds).
local itemEv = CreateFrame("Frame")
F.RegisterEvents(itemEv, "GET_ITEM_INFO_RECEIVED")
itemEv:SetScript("OnEvent", function() objectiveRetry = true end)
