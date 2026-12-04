--[[---------------------------------------------------------------------------
    ForeverForge - Core/Config.lua

    Every setting in the suite is read and written through here. Nothing else
    ever touches ForeverForgeDB directly.

    Three layers resolve, last one winning:

        1. defaults declared in the module's settings schema
        2. account defaults (ForeverForgeDB.defaults)
        3. this character's own settings (ForeverForgeCharDB.settings)

    This character's settings live in the per-character SavedVariables file.
    The client keeps that file apart by character, so loading them needs no
    name lookup - which matters here, because Forever characters share first
    names ("Walord Icyhot", "Walord Lightslinger") and UnitName does not
    report the surname reliably. Up to 1.14 they were keyed by first name in
    the account file, which gave every Walord the same settings.

    The account file still keeps a copy of each character's settings, under
    its full name. That copy is what "copy from another character" reads, and
    what "Default and every character" clears - with a ledger so characters
    that were not logged in catch up the next time they load.

    The load counter below is a diagnostic: it can only increase if the
    client is genuinely reading the file back.

    Those copies follow the characters (alt-aware 2.0): RenameCharacter,
    ForgetCharacter, and the launch clear-out's PruneCharacters /
    RestoreCharacters.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local Config = {}
F.Config = Config

Config.SCHEMA_VERSION = 1

-- Where a write lands.
Config.SCOPES = {
    { key = "char",    name = "This character",              order = 1 },
    { key = "default", name = "Default for new characters",  order = 2 },
    { key = "all",     name = "Default and every character", order = 3 },
}

local LEDGER_MAX = 500

local stores = {}          -- moduleKey -> store
local resolved = {}        -- moduleKey -> resolved table
local extrasOff = false    -- core general.coreExtras is off (kept by resolve)
-- Paths taken whole rather than merged: a character's own value REPLACES
-- the account-wide one. A merge can only add, so an item filed into a Bags
-- section account-wide could never be taken out on one character (it came
-- straight back - MacDuff/Walord, Bags 0.18.4).
local atomic = {}          -- moduleKey -> { [path] = true }
local schemaDefaults = {}  -- moduleKey -> defaults declared by the module


--------------------------------------------------------------------- Internals

local function db()
    if type(ForeverForgeDB) ~= "table" then ForeverForgeDB = {} end
    local d = ForeverForgeDB
    d.schemaVersion = d.schemaVersion or Config.SCHEMA_VERSION
    d.defaults = d.defaults or {}
    d.chars = d.chars or {}
    d.seen = d.seen or {}
    d.ledger = d.ledger or { gen = 0, entries = {} }
    return d
end

local function charDB()
    if type(ForeverForgeCharDB) ~= "table" then ForeverForgeCharDB = {} end
    return ForeverForgeCharDB
end

--- This character's own settings. Always a table.
local function charSettings()
    local c = charDB()
    if type(c.settings) ~= "table" then c.settings = {} end
    return c.settings
end

local function isEmpty(t) return type(t) ~= "table" or next(t) == nil end

--- Point the account copy at this character's settings table, under its
--- full name. Both SavedVariables files then get written from the same
--- table at logout. Returns true if this character's settings were empty
--- and were restored from the account copy.
local function linkMirror()
    local key = F.PlayerKey()
    if string.match(key, "^Unknown%-") then return false end

    local d, c = db(), charDB()
    local mine = charSettings()
    local restored = false

    if c.mirrorKey and c.mirrorKey ~= key and d.chars[c.mirrorKey] then
        d.chars[c.mirrorKey] = nil       -- the name was only half known before
        d.seen[c.mirrorKey] = nil
    end

    -- The per-character file lost its settings but the account copy has them.
    -- Only trusted under a full name: a first name alone could be any of
    -- several characters.
    local fullName = string.find(key, "^%S+ ")
    if fullName and isEmpty(mine) and not isEmpty(d.chars[key]) then
        c.settings = F.CopyTable(d.chars[key])
        mine = c.settings
        restored = true
    end

    d.chars[key] = mine
    -- Server time, like every alt stamp (F.Now, Core/AltStore.lua).
    d.seen[key] = (F.Now and F.Now()) or (time and time()) or 0
    c.mirrorKey = key
    return restored
end

--- 1.14 and earlier kept per-character settings in the account file under
--- the first name only ("Walord-ClassicBetaPvE"), shared by every Walord.
--- Those entries move aside once, then each character that has no settings
--- of its own yet takes a copy - so nobody loses what they were using.
local function migrateAccount()
    local d = db()
    if (d.charsVersion or 1) >= 2 then return end
    d.legacyChars = d.legacyChars or {}
    for key, data in pairs(d.chars) do
        local name = string.match(key, "^(.-)%-[^%-]*$") or key
        if not string.find(name, "%s") then
            d.legacyChars[key] = data
            d.chars[key] = nil
        end
    end
    d.charsVersion = 2
end

local function adoptLegacy()
    local d, c = db(), charDB()
    if c.adoptedLegacy then return false end
    local first = F.FirstName(UnitName and UnitName("player"))
    if not first then return false end            -- try again at login
    c.adoptedLegacy = true

    local src = d.legacyChars and d.legacyChars[first .. "-" .. F.RealmKey()]
    if isEmpty(src) or not isEmpty(c.settings) then return false end
    c.settings = F.CopyTable(src)
    return true
end

--- Catch up on "Default and every character" writes made while this
--- character was not logged in.
local function applyLedger()
    local d, c = db(), charDB()
    local ledger = d.ledger
    if c.ledgerGen == nil then
        c.ledgerGen = ledger.gen                  -- first load: nothing owed
        return
    end
    if c.ledgerGen >= ledger.gen then return end

    local mine = charSettings()
    for _, e in ipairs(ledger.entries) do
        if e.gen > c.ledgerGen and mine[e.module] then
            if e.path then F.ClearPath(mine[e.module], e.path) else mine[e.module] = nil end
        end
    end
    c.ledgerGen = ledger.gen
end

local function recordAll(moduleKey, path)
    local d = db()
    local ledger = d.ledger
    ledger.gen = ledger.gen + 1
    ledger.entries[#ledger.entries + 1] = { gen = ledger.gen, module = moduleKey, path = path }
    while #ledger.entries > LEDGER_MAX do table.remove(ledger.entries, 1) end
    charDB().ledgerGen = ledger.gen   -- this character applied it already
end

--- Rebuild the resolved table for one module: schema defaults, then the
--- account-wide defaults, then this character's overrides.
local function resolve(moduleKey)
    local out = F.CopyTable(schemaDefaults[moduleKey] or {})
    local d = db()
    if d.defaults[moduleKey] then F.MergeInto(out, d.defaults[moduleKey]) end
    local mine = charSettings()[moduleKey]
    if mine then F.MergeInto(out, mine) end
    for path in pairs(atomic[moduleKey] or {}) do
        local v = mine and F.GetPath(mine, path)
        if v ~= nil then
            F.SetPath(out, path, type(v) == "table" and F.CopyTable(v) or v)
        end
    end
    resolved[moduleKey] = out
    if moduleKey == "core" then extrasOff = F.GetPath(out, "general.coreExtras") == false end
    return out
end

--- Make `path` whole-value for `moduleKey`: this character's value, when it
--- has one, replaces the account-wide one instead of being merged into it.
--- For lists you remove things from (Bags' own sections).
function Config:SetAtomic(moduleKey, path)
    atomic[moduleKey] = atomic[moduleKey] or {}
    if atomic[moduleKey][path] then return end
    atomic[moduleKey][path] = true
    if resolved[moduleKey] then resolve(moduleKey) end
end

local function resolveAll()
    for key in pairs(schemaDefaults) do resolve(key) end
end

--------------------------------------------------------------- Settings view

-- SIMPLE or ALL in the settings window (SIMPLE leaves fine cosmetic rows
-- out). A way of looking at the settings, not a setting: one per account
-- in ForeverForgeDB.settingsView, outside every schema and the SAVE TO
-- scope, never exported or reset with a module.

--- Has anything been saved on this account, by any module or character?
local function anySettingsSaved(d)
    for _, v in pairs(d.defaults) do
        if not isEmpty(v) then return true end
    end
    for _, charData in pairs(d.chars) do
        if type(charData) == "table" then
            for _, v in pairs(charData) do
                if not isEmpty(v) then return true end
            end
        end
    end
    return not isEmpty(charSettings())
end

--- Decided once: a new install (first load, nothing saved) starts on
--- SIMPLE; anyone who used the suite before keeps seeing everything.
local function decideView()
    local d = db()
    if d.settingsView ~= nil then return end
    local fresh = (d.loadCount or 0) <= 1 and not anySettingsSaved(d)
    d.settingsView = fresh and "simple" or "all"
end

--- "simple" or "all".
function Config:GetSettingsView()
    local d = db()
    if d.settingsView == nil then decideView() end
    return d.settingsView == "simple" and "simple" or "all"
end

function Config:SetSettingsView(view)
    view = (view == "simple") and "simple" or "all"
    local d = db()
    if d.settingsView == view then return end
    d.settingsView = view
    F.Registry:Broadcast("FG_SETTINGS_VIEW_CHANGED", view)
end

------------------------------------------------------------------ Initialise

--- Describe the SavedVariables global WITHOUT touching it, so the probe below
--- measures what the client handed us rather than what we created.
local function probeGlobal()
    local g = _G.ForeverForgeDB
    if type(g) ~= "table" then return { kind = type(g), keys = 0, chars = 0, loadCount = nil } end

    local keys, chars = 0, 0
    for _ in pairs(g) do keys = keys + 1 end
    if type(g.chars) == "table" then
        for _ in pairs(g.chars) do chars = chars + 1 end
    end
    return { kind = "table", keys = keys, chars = chars, loadCount = g.loadCount }
end

function Config:Initialize()
    -- Snapshot BEFORE db() creates anything.
    self.probe = { atLoad = probeGlobal() }

    local d = db()
    d.loadCount = (d.loadCount or 0) + 1
    d.lastLoad = date and date("%Y-%m-%d %H:%M:%S") or nil
    self.loadCount = d.loadCount

    local c = charDB()
    self.scope = c.scope or "char"

    migrateAccount()
    applyLedger()
    adoptLegacy()
    linkMirror()
    decideView()
    resolveAll()
end

------------------------------------------------ One character's own keys

-- Settings that belong to one character and never travel in a shared or
-- copied setup: Training's talent pre-pick plans (and their LOCK IN), per
-- spec. Waywatcher 11-23: importing a setup from #share-your-setup brought
-- the sharer's locked mage plan with it, and the next level-up spent a
-- point from it. A module can add its own with info.privateKeys (dotted
-- paths); Training's are listed here too, for an older Training.
Config.PRIVATE_KEYS = {
    training = { "talents.myPlan", "talents.myLocked", "talents.myPlan2", "talents.myLocked2",
        "talents.plan", "talents.planMoved", "talents.groupsMoved", "talents.mixFixed238" },
}
local function privateKeys(m)
    local out, seen = {}, {}
    local function add(list)
        for _, k in ipairs(type(list) == "table" and list or {}) do
            if type(k) == "string" and not seen[k] then seen[k] = true; out[#out + 1] = k end
        end
    end
    add(Config.PRIVATE_KEYS[m])
    local info = F.Registry and F.Registry.Get and F.Registry:Get(m)
    if info then add(info.privateKeys) end
    return out
end
Config.PrivateKeys = privateKeys   -- (tests)
--- Take a module's own-character keys out of a settings table (a copy).
local function stripPrivate(m, t)
    if type(t) ~= "table" then return t end
    for _, k in ipairs(privateKeys(m)) do F.ClearPath(t, k) end
    return t
end

--- Called at PLAYER_LOGIN. The name may only be readable now; anything that
--- needed it (legacy adoption, the account copy's label) runs again.
function Config:LateCheck()
    if not self.probe then return end
    self.probe.atLogin = probeGlobal()

    local before, after = self.probe.atLoad, self.probe.atLogin
    local arrivedLate = (before.keys == 0 or before.loadCount == nil)
        and (after.chars > 0 or (after.loadCount or 0) > (self.loadCount or 0))
    self.probe.arrivedLate = arrivedLate and true or false

    local changed = adoptLegacy()
    changed = linkMirror() or changed
    -- A file that arrived late replaced the table the view was decided in.
    decideView()

    if changed or arrivedLate then
        resolveAll()
        F.Registry:Broadcast("FG_SETTING_CHANGED", nil, nil)
    end
    if arrivedLate then
        F.Print("|cffE8B54Asettings arrived after load and have been re-applied.|r Run /forge status.")
    end
    self:RepairImportedPlans()
end

--- Once per character (2.9.11): a setup imported before 2.9.11 may have
--- brought someone else's talent pre-pick plan, LOCKED IN (Waywatcher
--- 11-23). If the last import changed this character's plan, it is
--- unlocked so nothing is spent from it; when that import was in the last
--- RECENT_DAYS, the plan from before it is put back. The imported plan is
--- kept in ForeverForgeCharDB.importedPlanKept, never thrown away.
Config.RECENT_DAYS = 3
function Config:RepairImportedPlans()
    local c = charDB()
    if c.planRepair2911 then return end
    c.planRepair2911 = true
    -- What the plan was before the last import: a setup import (Carry my
    -- setup, a shared string) keeps its own undo with the suite settings
    -- from before; a settings-only import keeps Config's.
    local before, stamp
    local su = c.setupUndo
    local suite = type(su) == "table" and type(su.data) == "table" and su.data.suite
    if type(suite) == "table" then
        before, stamp = suite.training or {}, su.stamp
    elseif type(c.undo) == "table" and type(c.undo.modules) == "table" and c.undo.modules.training ~= nil then
        before, stamp = c.undo.modules.training or {}, c.undo.stamp
    else
        return
    end
    local mine = charSettings()
    local now = mine.training
    local keys = privateKeys("training")
    local differs = false
    for _, k in ipairs(keys) do
        local a, b = F.GetPath(before, k), F.GetPath(now, k)
        if a ~= b and (type(a) ~= "table" or type(b) ~= "table") then differs = true break end
    end
    if not differs then return end
    local kept = {}
    for _, k in ipairs(keys) do kept[k] = F.GetPath(now, k) end
    c.importedPlanKept = { stamp = time and time() or 0, keys = kept }
    local recent = time and type(stamp) == "number" and (time() - stamp) <= Config.RECENT_DAYS * 86400
    mine.training = mine.training or {}
    local restored = false
    if recent then
        for _, k in ipairs(keys) do F.SetPath(mine.training, k, F.GetPath(before, k)) end
        restored = (F.GetPath(before, "talents.myPlan") or "") ~= "" or (F.GetPath(before, "talents.myPlan2") or "") ~= ""
    end
    -- Whatever plan is left waits for the player to look at it.
    for _, k in ipairs({ "talents.myLocked", "talents.myLocked2" }) do
        if F.GetPath(mine.training, k) then F.SetPath(mine.training, k, false) end
    end
    resolve("training")
    F.Registry:Broadcast("FG_SETTING_CHANGED", "training", nil)
    F.Print("|cffE8B54ATalent pre-pick:|r a setup you imported had brought another talent plan with it. "
        .. (restored and "Your own plan from before the import is back, " or "Your plan is now ")
        .. "UNLOCKED, so nothing is spent from it: check it on the Pre-pick page (N) and LOCK IN again. "
        .. "Setups no longer carry talent plans.")
end

--- One line saying whether the client handed the file back, in plain terms.
function Config:DescribeStorage()
    local p = self.probe
    if not p then return "config never initialized." end

    local out = {}
    out[#out + 1] = string.format("at ADDON_LOADED: %s, %d keys, %d characters, loadCount %s",
        p.atLoad.kind, p.atLoad.keys, p.atLoad.chars, tostring(p.atLoad.loadCount))

    if p.atLogin then
        out[#out + 1] = string.format("at PLAYER_LOGIN: %s, %d keys, %d characters, loadCount %s",
            p.atLogin.kind, p.atLogin.keys, p.atLogin.chars, tostring(p.atLogin.loadCount))
    end

    if p.atLoad.loadCount == nil and not p.arrivedLate then
        out[#out + 1] = "|cffE06A7Athe client did not hand back the saved file at either point.|r"
        out[#out + 1] = "|cffE06A7Awrites still work, so this session will overwrite your settings on logout.|r"
    elseif p.arrivedLate then
        out[#out + 1] = "|cffE8B54Athe file arrived late - after ADDON_LOADED but before login.|r"
    else
        out[#out + 1] = "|cff8FE8C8the file was read back normally.|r"
    end
    out[#out + 1] = "this character: " .. F.PlayerKey()

    return out
end

----------------------------------------------------------------------- Scope

function Config:GetScope() return self.scope or "char" end

function Config:SetScope(scope)
    for _, s in ipairs(self.SCOPES) do
        if s.key == scope then
            self.scope = scope
            charDB().scope = scope
            F.Registry:Broadcast("FG_SCOPE_CHANGED", scope)
            return
        end
    end
end

function Config:GetScopeName(scope)
    scope = scope or self:GetScope()
    for _, s in ipairs(self.SCOPES) do
        if s.key == scope then return s.name end
    end
    return scope
end

----------------------------------------------------------------------- Stores

local storeProto = {}
storeProto.__index = storeProto

------------------------------------------------------------ Core extras

-- "Turn off core extras" (holyjezus 10-04, Walord 11-12): one switch
-- (core general.coreExtras) that leaves only your installed modules
-- changing the game. While it's off, the core's own features read as off -
-- their toggles read false, the shop window is Blizzard's - without
-- touching what you set, so switching extras back on restores everything.
-- What an installed module uses stays on: upgrade arrows (Bags, UI) and
-- the sale alert (Auction).
local EXTRA_PREFIXES = {
    "auto.", "autoQuest.", "tweaks.", "supply.", "chatClean.", "narrate.",
    "itemtip.", "lootRoll.", "blizzBags.", "upgrades.", "auction.",
}
local EXTRA_NEEDED_BY = {
    ["upgrades."] = { "ForeverForge_Bags", "ForeverForge_UI" },
    ["auction."] = { "ForeverForge_Auction" },
}
local EXTRA_VALUES = { ["general.popupAtMouse"] = false, ["vendor.window.open"] = "blizzard" }

local function loaded(name)
    local f = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if not f then return false end
    local ok, a, b = pcall(f, name)
    return ok and (a and true or false) or false
end

local function extraPrefix(path)
    if type(path) ~= "string" then return nil end
    for _, p in ipairs(EXTRA_PREFIXES) do
        if path:sub(1, #p) == p then return p end
    end
    return nil
end

--- Is this core setting switched off by "Core extras" right now? Then
--- also the value it reads as.
function Config:ExtraOff(path)
    local core = resolved.core
    if not (extrasOff and core) then return false end
    if EXTRA_VALUES[path] ~= nil then return true, EXTRA_VALUES[path] end
    local p = extraPrefix(path)
    if not p then return false end
    for _, name in ipairs(EXTRA_NEEDED_BY[p] or {}) do
        if loaded(name) then return false end
    end
    local v = F.GetPath(core, path)
    if v == true then return true, false end
    return false
end

function storeProto:Get(path, fallback)
    local v = F.GetPath(resolved[self.moduleKey], path)
    if v == nil then return fallback end
    if extrasOff and v ~= false and self.moduleKey == "core" then
        local off, as = Config:ExtraOff(path)
        if off then return as end
    end
    return v
end

--- The value as you set it, ignoring "Core extras" (the settings window
--- shows these).
function storeProto:GetRaw(path, fallback)
    local v = F.GetPath(resolved[self.moduleKey], path)
    if v == nil then return fallback end
    return v
end

--- Has this setting been saved (for this character or as the account
--- default), rather than coming from the schema's default?
function storeProto:IsSaved(path)
    local mine = charSettings()[self.moduleKey]
    if mine and F.GetPath(mine, path) ~= nil then return true end
    local d = db()
    local acc = d.defaults and d.defaults[self.moduleKey]
    return (acc and F.GetPath(acc, path) ~= nil) and true or false
end

function storeProto:Set(path, value)
    Config:Write(self.moduleKey, path, value)
end

function storeProto:Reset()
    Config:ResetModule(self.moduleKey)
end

function storeProto:All()
    return resolved[self.moduleKey] or {}
end

--- Called by a module when it registers. `defaults` is the flattened default
--- table for that module's schema.
function Config:RegisterNamespace(moduleKey, defaults)
    schemaDefaults[moduleKey] = F.CopyTable(defaults or {})
    if not stores[moduleKey] then
        stores[moduleKey] = setmetatable({ moduleKey = moduleKey }, storeProto)
    end
    resolve(moduleKey)
    return stores[moduleKey]
end

function Config:GetStore(moduleKey)
    return stores[moduleKey] or self:RegisterNamespace(moduleKey, {})
end

------------------------------------------------------------------ Default pins

--- Has this module saved anything on this account (account defaults or this
--- character's own settings)?
function Config:HasSavedData(moduleKey)
    local d = db()
    local mine = charSettings()
    return not isEmpty(d.defaults and d.defaults[moduleKey]) or not isEmpty(mine and mine[moduleKey])
end

--- A module changed a schema default: keep the old one for accounts that
--- used the module before. Runs once per (module, path). Writes the old value
--- as the ACCOUNT default only where none exists and the module has saved
--- data; a character's own value is never touched. Call it in the module's
--- ADDON_LOADED, after Config:Initialize and before Registry:Register.
function Config:PinOldDefault(moduleKey, path, oldValue)
    local d = db()
    d.pins = d.pins or {}
    local flag = moduleKey .. "/" .. path
    if d.pins[flag] then return false end
    d.pins[flag] = true
    if not self:HasSavedData(moduleKey) then return false end
    if F.GetPath(d.defaults[moduleKey], path) ~= nil then return false end
    d.defaults[moduleKey] = d.defaults[moduleKey] or {}
    F.SetPath(d.defaults[moduleKey], path, oldValue)
    return true
end

------------------------------------------------------------------- Read/write

--- The account-wide default stored for a setting, or nil.
function Config:GetAccountDefault(moduleKey, path)
    return F.GetPath(db().defaults[moduleKey], path)
end

--- @param scope  optional: write at this scope instead of the footer's. Used
---               for one-off migrations that must land as the account default.
function Config:Write(moduleKey, path, value, scope)
    local d = db()
    scope = scope or self:GetScope()
    local mine = charSettings()

    if scope == "char" then
        mine[moduleKey] = mine[moduleKey] or {}
        F.SetPath(mine[moduleKey], path, value)

    elseif scope == "default" then
        d.defaults[moduleKey] = d.defaults[moduleKey] or {}
        F.SetPath(d.defaults[moduleKey], path, value)
        -- Clear this character's override so the change is actually visible.
        if mine[moduleKey] then F.ClearPath(mine[moduleKey], path) end

    elseif scope == "all" then
        d.defaults[moduleKey] = d.defaults[moduleKey] or {}
        F.SetPath(d.defaults[moduleKey], path, value)
        -- Drop that key from every character, including their own edits.
        -- Characters not logged in catch up from the ledger when they load.
        if mine[moduleKey] then F.ClearPath(mine[moduleKey], path) end
        for _, charData in pairs(d.chars) do
            if type(charData) == "table" and charData[moduleKey] then
                F.ClearPath(charData[moduleKey], path)
            end
        end
        recordAll(moduleKey, path)
    end

    resolve(moduleKey)
    F.Registry:Broadcast("FG_SETTING_CHANGED", moduleKey, path, value)
end

function Config:ResetModule(moduleKey)
    local d = db()
    local scope = self:GetScope()
    local mine = charSettings()

    if scope == "char" then
        mine[moduleKey] = nil
    elseif scope == "default" then
        d.defaults[moduleKey] = nil
    elseif scope == "all" then
        d.defaults[moduleKey] = nil
        mine[moduleKey] = nil
        for _, charData in pairs(d.chars) do
            if type(charData) == "table" then charData[moduleKey] = nil end
        end
        recordAll(moduleKey, nil)
    end

    resolve(moduleKey)
    F.Registry:Broadcast("FG_SETTING_CHANGED", moduleKey, nil, nil)
end

------------------------------------------------------------ Import / export

--- Other characters with settings stored, newest first:
--- { key, seen, modules = { moduleKey, ... } }
function Config:Characters()
    local d = db()
    local me = charDB().mirrorKey or F.PlayerKey()
    local out = {}
    for key, data in pairs(d.chars) do
        if key ~= me and type(data) == "table" then
            local modules, has = {}, {}
            for m, v in pairs(data) do
                if type(v) == "table" and next(v) then has[m] = true end
            end
            -- Modules that keep data of their own (Skill Tracker's groups).
            for m, info in F.Registry:Iterate() do
                if not has[m] and info.exportExtra then
                    local ok, extra = pcall(info.exportExtra, key)
                    if ok and extra ~= nil then has[m] = true end
                end
            end
            for m in pairs(has) do modules[#modules + 1] = m end
            table.sort(modules)
            out[#out + 1] = { key = key, seen = d.seen[key] or 0, modules = modules }
        end
    end
    table.sort(out, function(a, b)
        if a.seen ~= b.seen then return a.seen > b.seen end
        return a.key < b.key
    end)
    return out
end

------------------------------------------------- Characters (alt-aware 2.0)

-- The account file's copies of other characters' settings follow the
-- characters: a rename moves them, FORGET and the launch clear-out take
-- them away (Core/Alts.lua and Core/AltStore.lua ask). The playing
-- character's own copy is never touched here: linkMirror keeps it.

local function setupsDB()
    local d = type(ForeverForgeDB) == "table" and ForeverForgeDB or nil
    return d and type(d.setups) == "table" and d.setups or nil
end

local function mirrorKey() return charDB().mirrorKey or F.PlayerKey() end

--- A character was renamed (old key -> new key): its settings copy, its
--- last-seen time and its saved setup go to the new key (unless the new
--- key has its own). True when anything moved.
function Config:RenameCharacter(old, new)
    if type(old) ~= "string" or type(new) ~= "string" or old == new then return false end
    local d = db()
    local moved = false
    local function move(t)
        if type(t) ~= "table" or t[old] == nil then return end
        if t[new] == nil then t[new] = t[old] end
        t[old] = nil
        moved = true
    end
    -- The playing character's copy is linkMirror's (it drops the old key).
    if old ~= mirrorKey() then move(d.chars) end
    move(d.seen)
    move(setupsDB())
    return moved
end

--- A character was forgotten: its settings copy, last-seen time and setup
--- go, and the 1.x first-name copy when no other character of that first
--- name on that realm is left. Never the playing character's. True when
--- anything went.
function Config:ForgetCharacter(key)
    if type(key) ~= "string" or key == mirrorKey() or key == F.PlayerKey() then return false end
    local d = db()
    local gone = d.chars[key] ~= nil or d.seen[key] ~= nil
    d.chars[key], d.seen[key] = nil, nil
    local s = setupsDB()
    if s and s[key] ~= nil then s[key], gone = nil, true end
    local first, realm = string.match(key, "^(%S+).-%-([^%-]*)$")
    if first and realm and type(d.legacyChars) == "table" and d.legacyChars[first .. "-" .. realm] then
        local shared = false
        local inv = type(d.inventory) == "table" and d.inventory or {}
        for _, t in ipairs({ d.chars, inv }) do
            for k in pairs(t) do
                if k ~= key and string.match(k, "^(%S+)") == first and string.match(k, "%-([^%-]*)$") == realm then
                    shared = true
                end
            end
        end
        if not shared then
            d.legacyChars[first .. "-" .. realm] = nil
            gone = true
        end
    end
    return gone
end

--- The launch clear-out: these characters' settings copies, last-seen
--- times and setups go (`legacy`: the 1.x first-name copies too). Returns
--- what went, for RestoreCharacters.
function Config:PruneCharacters(keys, legacy)
    local d = db()
    local s = setupsDB()
    local me = mirrorKey()
    local out = { chars = {}, seen = {}, setups = {}, legacy = {} }
    for _, key in ipairs(type(keys) == "table" and keys or {}) do
        if type(key) == "string" and key ~= me then
            if d.chars[key] ~= nil then out.chars[key], d.chars[key] = d.chars[key], nil end
            if d.seen[key] ~= nil then out.seen[key], d.seen[key] = d.seen[key], nil end
            if s and s[key] ~= nil then out.setups[key], s[key] = s[key], nil end
        end
    end
    if legacy and type(d.legacyChars) == "table" then
        for k, v in pairs(d.legacyChars) do out.legacy[k] = v end
        d.legacyChars = {}
    end
    return out
end

--- Put back what PruneCharacters took (only where nothing new is saved).
function Config:RestoreCharacters(stash)
    if type(stash) ~= "table" then return false end
    local d = db()
    local function back(into, from)
        if type(into) ~= "table" then return end
        for k, v in pairs(type(from) == "table" and from or {}) do
            if into[k] == nil then into[k] = v end
        end
    end
    back(d.chars, stash.chars)
    back(d.seen, stash.seen)
    if next(stash.setups or {}) then
        if type(ForeverForgeDB.setups) ~= "table" then ForeverForgeDB.setups = {} end
        back(ForeverForgeDB.setups, stash.setups)
    end
    if next(stash.legacy or {}) then
        d.legacyChars = type(d.legacyChars) == "table" and d.legacyChars or {}
        back(d.legacyChars, stash.legacy)
    end
    return true
end

--- What a character's settings look like as import data, extras included.
function Config:CharacterData(key)
    local src = db().chars[key]
    if type(src) ~= "table" then return nil end
    local data = F.CopyTable(src)
    for mkey, t in pairs(data) do stripPrivate(mkey, t) end
    for mkey, info in F.Registry:Iterate() do
        if info.exportExtra then
            local ok, extra = pcall(info.exportExtra, key)
            if ok and extra ~= nil then
                data[mkey] = data[mkey] or {}
                data[mkey]._extra = extra
            end
        end
    end
    return data
end

--- This character's effective settings (account defaults with its own on
--- top - schema defaults left out), for one module or all of them.
function Config:ExportData(moduleKey)
    local d = db()
    local mine = charSettings()
    local keys = {}
    if moduleKey then
        keys[moduleKey] = true
    else
        for k in pairs(schemaDefaults) do keys[k] = true end
        for k in pairs(d.defaults) do keys[k] = true end
        for k in pairs(mine) do keys[k] = true end
    end

    local data = {}
    for m in pairs(keys) do
        local t = F.CopyTable(d.defaults[m] or {})
        F.MergeInto(t, mine[m] or {})
        stripPrivate(m, t)
        local info = F.Registry:Get(m)
        if info and info.exportExtra then
            local ok, extra = pcall(info.exportExtra, nil)
            if ok and extra ~= nil then t._extra = extra end
        end
        if next(t) then data[m] = t end
    end
    return data
end

--- Replace this character's settings for one module, or for all of them,
--- with `data`. Only the modules named are touched. For "all", a module the
--- source has nothing for goes back to defaults, so the result matches the
--- source. The previous settings are kept for Config:Undo().
--- Returns the list of module keys that changed.
function Config:Import(data, moduleKey, label)
    if type(data) ~= "table" then return {} end
    local c = charDB()
    local mine = charSettings()

    local keys = {}
    if moduleKey then
        keys[#keys + 1] = moduleKey
    else
        local seen = {}
        for k, v in pairs(data) do
            if type(v) == "table" and not seen[k] then seen[k] = true; keys[#keys + 1] = k end
        end
        for k in F.Registry:Iterate() do
            if not seen[k] then seen[k] = true; keys[#keys + 1] = k end
        end
    end
    table.sort(keys)

    local undo = { stamp = time and time() or 0, label = label, modules = {}, extras = {} }
    for _, m in ipairs(keys) do
        undo.modules[m] = mine[m] and F.CopyTable(mine[m]) or false
        local info = F.Registry:Get(m)
        local incoming = data[m]

        if info and info.exportExtra and type(incoming) == "table" and incoming._extra ~= nil then
            local ok, before = pcall(info.exportExtra, nil)
            if ok then undo.extras[m] = before end
            if info.importExtra then pcall(info.importExtra, incoming._extra) end
        end

        local payload = type(incoming) == "table" and F.CopyTable(incoming) or nil
        if payload then payload._extra = nil end
        -- This character's own keys (its talent plans) stay as they are,
        -- whatever the incoming setup holds - an older string may carry
        -- the sharer's.
        local keep = {}
        for _, k in ipairs(privateKeys(m)) do
            local v = F.GetPath(mine[m], k)
            if v ~= nil then keep[k] = type(v) == "table" and F.CopyTable(v) or v end
        end
        stripPrivate(m, payload)
        if next(keep) then
            payload = payload or {}
            for k, v in pairs(keep) do F.SetPath(payload, k, v) end
        end
        mine[m] = (payload and next(payload)) and payload or nil
        resolve(m)
    end
    c.undo = undo

    F.Registry:Broadcast("FG_SETTING_CHANGED", nil, nil)
    return keys
end

--- This character's own settings for one module (its layer over the
--- account's), or nil. A copy: change it, then ReplaceModule.
function Config:CharacterModule(moduleKey)
    local mine = charSettings()[moduleKey]
    return mine and F.CopyTable(mine) or nil
end

--- Replace this character's own settings for one module in one go, with no
--- Undo of its own (the caller keeps what it needs - the UI looks picker
--- keeps "Back to mine"). Everything that listens redraws once.
function Config:ReplaceModule(moduleKey, data)
    local mine = charSettings()
    mine[moduleKey] = (type(data) == "table" and next(data)) and F.CopyTable(data) or nil
    resolve(moduleKey)
    F.Registry:Broadcast("FG_SETTING_CHANGED", moduleKey, nil)
end

function Config:ClearUndo()
    charDB().undo = nil
end

function Config:CanUndo()
    return type(charDB().undo) == "table"
end

function Config:UndoInfo()
    return charDB().undo
end

function Config:Undo()
    local c = charDB()
    local undo = c.undo
    if type(undo) ~= "table" then return false end
    local mine = charSettings()
    for m, prev in pairs(undo.modules or {}) do
        mine[m] = prev and F.CopyTable(prev) or nil
        resolve(m)
    end
    for m, extra in pairs(undo.extras or {}) do
        local info = F.Registry:Get(m)
        if info and info.importExtra then pcall(info.importExtra, extra) end
    end
    c.undo = nil
    F.Registry:Broadcast("FG_SETTING_CHANGED", nil, nil)
    return true
end
