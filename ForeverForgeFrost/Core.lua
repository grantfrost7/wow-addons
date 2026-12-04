--[[---------------------------------------------------------------------------
    ForeverForge Frost - Core.lua

    Disenchant values for Uncommon ARMOR and WEAPONS with the Arcane Salvager
    buff, from the "Values for use with an Arcane Salvager" spreadsheets,
    priced live from FrostScraper's Auction House scan (cheapest buyout).

    Each required-level range's expected value after the 5% AH cut, less the
    undercut % you set for that range, becomes the max price of every
    ForeverForge Auction sniper target with exactly that level range:
      - an Armor-only target gets the armor price,
      - a Weapons-only target gets the weapon price,
      - a target covering both (Armor + Weapons, whole AH) gets the LOWER of
        the two, so it never overpays for either.
-------------------------------------------------------------------------------]]

if not (ForeverForge and ForeverForgeAuction and FrostScraper) then return end

local ADDON = ...
local A = ForeverForgeAuction

local Frost = {}
ForeverForgeFrost = Frost

Frost.AH_CUT = 0.95
Frost.DEFAULT_UNDERCUT = 10   -- % under the expected value, until you set one
Frost.MAX_PRICE_AGE = 30 * 60 -- a mat price older than this (seconds) is not used for buying,
                              -- and GO is blocked while the DE Values data is this old (Guard.lua)

-- Materials (spreadsheet column C / D14:D29).
Frost.MATS = {
    { id = 11083, name = "Soul Dust" },
    { id = 11137, name = "Vision Dust" },
    { id = 11176, name = "Dream Dust" },
    { id = 16204, name = "Illusion Dust" },
    { id = 11082, name = "Greater Astral Essence" },
    { id = 11135, name = "Greater Mystic Essence" },
    { id = 11175, name = "Greater Nether Essence" },
    { id = 16203, name = "Greater Eternal Essence" },
    { id = 11084, name = "Large Glimmering Shard" },
    { id = 11138, name = "Small Glowing Shard" },
    { id = 11139, name = "Large Glowing Shard" },
    { id = 11177, name = "Small Radiant Shard" },
    { id = 11178, name = "Large Radiant Shard" },
    { id = 14343, name = "Small Brilliant Shard" },
    { id = 14344, name = "Large Brilliant Shard" },
    { id = 10939, name = "Greater Magic Essence" },
}
Frost.MAT_NAME = {}
for _, m in ipairs(Frost.MATS) do Frost.MAT_NAME[m.id] = m.name end

-- Rows by REQUIRED level - the level the sniper's level range filters on.
-- Each term is { itemID, units per disenchant } = chance x (average quantity
-- + 0.5 Arcane Salvager bonus); shards are chance x 1 (no bonus). A Lesser
-- essence is priced as 0.33 of its Greater. Every row gets the 5% AH cut -
-- including armor 51-55, where the armor spreadsheet left it out (a typo).
local LESSER = 0.33
Frost.KINDS = {
    {
        key = "armor", label = "Armor",
        note = "Armor odds: 75% dust / 20% essence / 5% shard.",
        ranges = {
            { min = 21, max = 25, ilvl = "26-30", terms = { { 11083, 1.5 }, { 11082, 0.4 },          { 11084, 0.05 } } },
            { min = 26, max = 30, ilvl = "31-35", terms = { { 11083, 3 },   { 11135, LESSER * 0.4 }, { 11138, 0.05 } } },
            { min = 31, max = 35, ilvl = "36-40", terms = { { 11137, 1.5 }, { 11135, 0.4 },          { 11139, 0.05 } } },
            { min = 36, max = 40, ilvl = "41-45", terms = { { 11137, 3 },   { 11175, LESSER * 0.4 }, { 11177, 0.05 } } },
            { min = 41, max = 45, ilvl = "46-50", terms = { { 11176, 1.5 }, { 11175, 0.4 },          { 11178, 0.05 } } },
            { min = 46, max = 50, ilvl = "51-55", terms = { { 11176, 3 },   { 16203, LESSER * 0.4 }, { 14343, 0.05 } } },
            { min = 51, max = 55, ilvl = "56-60", terms = { { 16204, 1.5 }, { 16203, 0.4 },          { 14344, 0.05 } } },
            { min = 56, max = 60, ilvl = "61-65", terms = { { 16204, 3 },   { 16203, 0.6 },          { 14344, 0.05 } } },
        },
    },
    {
        key = "weapon", label = "Weapons",
        note = "Weapon odds: 75% essence / 20% dust / 5% shard (item level 51+: 22% dust / 3% shard). "
            .. "Item level 21-30 weapons give Greater Magic Essence on Forever.",
        ranges = {
            { min = 21, max = 25, ilvl = "26-30", terms = { { 11083, 0.4 },  { 10939, 1.5 },          { 11084, 0.05 } } },
            { min = 26, max = 30, ilvl = "31-35", terms = { { 11083, 0.8 },  { 11135, LESSER * 1.5 }, { 11138, 0.05 } } },
            { min = 31, max = 35, ilvl = "36-40", terms = { { 11137, 0.4 },  { 11135, 1.5 },          { 11139, 0.05 } } },
            { min = 36, max = 40, ilvl = "41-45", terms = { { 11137, 0.8 },  { 11175, LESSER * 1.5 }, { 11177, 0.05 } } },
            { min = 41, max = 45, ilvl = "46-50", terms = { { 11176, 0.4 },  { 11175, 1.5 },          { 11178, 0.05 } } },
            { min = 46, max = 50, ilvl = "51-55", terms = { { 11176, 0.88 }, { 16203, LESSER * 1.5 }, { 14343, 0.03 } } },
            { min = 51, max = 55, ilvl = "56-60", terms = { { 16204, 0.44 }, { 16203, 1.5 },          { 14344, 0.03 } } },
            { min = 56, max = 60, ilvl = "61-65", terms = { { 16204, 0.88 }, { 16203, 2.25 },         { 14344, 0.03 } } },
        },
    },
}
Frost.KIND = {}
for _, kind in ipairs(Frost.KINDS) do
    Frost.KIND[kind.key] = kind
    for _, r in ipairs(kind.ranges) do
        r.kind = kind.key
        r.span = r.min .. "-" .. r.max
        -- Armor keeps its 1.0 keys ("21-25") so undercuts already set stay.
        r.key = kind.key == "armor" and r.span or (kind.key .. ":" .. r.span)
    end
end
-- (1.0 name, still used by older code paths.)
Frost.RANGES = Frost.KIND.armor.ranges

--- The range of a kind for an exact level span, or nil.
function Frost.RangeOf(kindKey, minL, maxL)
    local kind = Frost.KIND[kindKey]
    for _, r in ipairs(kind and kind.ranges or {}) do
        if r.min == minL and r.max == maxL then return r end
    end
end

local listeners = {}
--- fn() runs whenever prices, undercuts or applied targets change (the tab).
function Frost.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed()
    for _, fn in ipairs(listeners) do pcall(fn) end
end
Frost.Changed = changed

local function say(msg) print("|cff66ccffForeverForge Frost|r: " .. tostring(msg)) end
Frost.Say = say

------------------------------------------------------------------ Settings

function Frost.DB()
    ForeverForgeFrostDB = ForeverForgeFrostDB or {}
    local db = ForeverForgeFrostDB
    db.undercut = db.undercut or {}
    if db.autoApply == nil then db.autoApply = true end
    db.view = db.view == "weapon" and "weapon" or "armor"
    return db
end

function Frost.Undercut(range)
    local pct = tonumber(Frost.DB().undercut[range.key])
    if pct == nil then pct = Frost.DEFAULT_UNDERCUT end
    return pct
end

--- Set a range's undercut % (0-99). Re-applies to the sniper when prices are fresh.
function Frost.SetUndercut(range, pct)
    pct = tonumber(pct)
    if not pct then return false end
    pct = math.max(0, math.min(99, pct))
    Frost.DB().undercut[range.key] = pct
    Frost.Apply("undercut")
    return true
end

--- Set every range of one kind ("armor" / "weapon") to the same undercut.
function Frost.SetAllUndercuts(kindKey, pct)
    pct = tonumber(pct)
    if not pct then return false end
    pct = math.max(0, math.min(99, pct))
    for _, r in ipairs(Frost.KIND[kindKey].ranges) do Frost.DB().undercut[r.key] = pct end
    Frost.Apply("undercut")
    return true
end

------------------------------------------------------------------ Prices

--- Cheapest buyout per unit (copper) FrostScraper saw for a mat, and when.
--- nil when it was never priced or had no listings at the last look.
function Frost.MatPrice(itemID)
    local db = FrostScraper.DB and FrostScraper.DB()
    local row = db and db.latest and db.latest[itemID]
    if not (row and row.status == "ok" and tonumber(row.unitPrice) and row.unitPrice > 0) then
        return nil, row and row.scannedAt, row and row.status
    end
    return row.unitPrice, row.scannedAt, row.status
end

function Frost.IsFresh(at)
    return tonumber(at) and (time() - at) <= Frost.MAX_PRICE_AGE or false
end

--- A range's expected value per disenchant after the AH cut (copper).
--- Returns value (nil if a mat has no price), fresh (every mat priced within
--- MAX_PRICE_AGE), and a list of the mat names that are missing or stale.
function Frost.RangeValue(range)
    local sum, fresh, problems = 0, true, {}
    for _, term in ipairs(range.terms) do
        local price, at = Frost.MatPrice(term[1])
        if not price then
            problems[#problems + 1] = Frost.MAT_NAME[term[1]] .. " (no price)"
            sum = nil
        else
            if sum then sum = sum + price * term[2] end
            if not Frost.IsFresh(at) then
                fresh = false
                problems[#problems + 1] = Frost.MAT_NAME[term[1]] .. " (old price)"
            end
        end
    end
    if not sum then return nil, false, problems end
    return math.floor(sum * Frost.AH_CUT), fresh, problems
end

--- The sniper buyout for a range: its value less the undercut %.
--- Returns price, value, fresh, problems.
function Frost.TargetPrice(range)
    local value, fresh, problems = Frost.RangeValue(range)
    if not value then return nil, value, fresh, problems end
    local price = math.floor(value * (100 - Frost.Undercut(range)) / 100)
    if price < 1 then return nil, value, fresh, problems end
    return price, value, fresh, problems
end

------------------------------------------------------------------ Sniper targets

local function sniper() return A.Sniper end
local ARMOR_CLASS, WEAPON_CLASS = 4, 2

--- What a target's category buys: "armor", "weapon" or "both" (Armor +
--- Weapons, the whole AH, or a category mixing them).
function Frost.TargetKind(t)
    local S = sniper()
    if not t.catPath or (S and t.catPath == S.GEAR) then return "both" end
    local cat = S and S.CategoryAt and S.CategoryAt(t.catPath)
    local filters = cat and cat.filters
    if type(filters) ~= "table" or #filters == 0 then return "both" end
    local armor, weapon, other = false, false, false
    for _, f in ipairs(filters) do
        local class = type(f) == "table" and f.classID
        if class == ARMOR_CLASS then armor = true
        elseif class == WEAPON_CLASS then weapon = true
        else other = true end
    end
    if armor and not weapon and not other then return "armor" end
    if weapon and not armor and not other then return "weapon" end
    return "both"
end

--- The price a target should get: by its kind, the lower of both for a
--- mixed one. Returns price, fresh, problems (nil price when unknown).
function Frost.PriceForTarget(t)
    local minL, maxL = tonumber(t.minLevel), tonumber(t.maxLevel)
    local kind = Frost.TargetKind(t)
    local kinds = kind == "both" and { "armor", "weapon" } or { kind }
    local best, allFresh, problems = nil, true, {}
    for _, k in ipairs(kinds) do
        local range = Frost.RangeOf(k, minL, maxL)
        if not range then return nil, false, problems end
        local price, _, fresh, why = Frost.TargetPrice(range)
        for _, p in ipairs(why or {}) do problems[#problems + 1] = p end
        if not price then return nil, false, problems end
        if not fresh then allFresh = false end
        if not best or price < best then best = price end
    end
    return best, allFresh, problems
end

local function skipWhy(t)
    local S = sniper()
    if t.sell then return "sell target" end
    if S and S.ByValue and S.ByValue(t) then return "priced by value (under DE/vendor/usual) - switch it to a fixed price" end
    if t.forAlts then return "alt-upgrade target" end
end

--- This character's sniper targets with exactly this range's level span
--- that buy this range's kind (or both kinds). Returns usable, skipped.
function Frost.TargetsFor(range)
    local S = sniper()
    local ok, state = pcall(S and S.State or error)
    local list = ok and state and state.targets or {}
    local usable, skipped = {}, {}
    for i, t in ipairs(list) do
        if tonumber(t.minLevel) == range.min and tonumber(t.maxLevel) == range.max then
            local kind = Frost.TargetKind(t)
            if kind == range.kind or kind == "both" then
                local why = skipWhy(t)
                local entry = { index = i, def = t, kind = kind, why = why }
                if why then skipped[#skipped + 1] = entry else usable[#usable + 1] = entry end
            end
        end
    end
    return usable, skipped
end

local function refreshSniperView()
    local W = A.Window
    local page = W and W.pages and W.pages.snipe
    local v = page and page.view
    if v and v.RequestRefresh then pcall(v.RequestRefresh, v)
    elseif v and v.Refresh then pcall(v.Refresh, v) end
end

--- Set every matching target's max price from fresh values. `why` is
--- "scan", "undercut" or "manual". Targets whose mats aren't all freshly
--- priced are left as they are. Returns the number of targets changed.
function Frost.Apply(why)
    local db = Frost.DB()
    if why ~= "manual" and not db.autoApply then changed() return 0 end
    local S = sniper()
    local ok, state = pcall(S and S.State or error)
    local list = ok and state and state.targets or {}
    local changedCount, matched, lines, waiting = 0, 0, {}, {}
    for i, t in ipairs(list) do
        local minL, maxL = tonumber(t.minLevel), tonumber(t.maxLevel)
        if (Frost.RangeOf("armor", minL, maxL) or Frost.RangeOf("weapon", minL, maxL)) and not skipWhy(t) then
            matched = matched + 1
            local price, fresh, problems = Frost.PriceForTarget(t)
            local label = string.format("#%d %d-%d %s", i, minL, maxL, Frost.TargetKind(t))
            if price and fresh then
                if t.maxPrice ~= price then
                    t.maxPrice = price
                    changedCount = changedCount + 1
                    lines[#lines + 1] = label .. " " .. A.MoneyPlain(price)
                end
            else
                waiting[#waiting + 1] = label .. ": " .. (#problems > 0 and table.concat(problems, ", ") or "no price yet")
            end
        end
    end
    if changedCount > 0 then
        say(string.format("sniper prices set (%s): %s", why, table.concat(lines, "; ")))
        if S and S.running then
            say("the sniper is running - new listings use the new prices now; press GO again to re-check ones it already saw.")
        end
        refreshSniperView()
    end
    if why == "manual" then
        for _, w in ipairs(waiting) do say("not set - " .. w) end
        if matched == 0 then
            say("no sniper targets to set - on the Sniper tab, add fixed-price targets whose level range matches a row here (e.g. 51 to 55).")
        elseif changedCount == 0 and #waiting == 0 then
            say("sniper targets already match.")
        end
    end
    changed()
    return changedCount
end

------------------------------------------------------------------ Events

FrostScraper.RegisterCallback(function(event)
    if event == "complete" then
        Frost.Apply("scan")
    else
        changed()   -- each item as it's read: the tab updates live
    end
end)

-- ForeverForge's full scan (every auction, at most once per 15 minutes per
-- account): each tracked mat's lowest buyout goes to FrostScraper as fresh
-- prices, and when the scan finishes (MARKET_UPDATED, fired only then) the
-- DE Values refresh and the sniper prices are set again.
local API = A.API
if API and API.OnFullScanItem and FrostScraper.RecordExternal then
    local seenThisScan = false
    API.OnFullScanItem("ForeverForgeFrost", function(key, entry)
        local id = tonumber(key)   -- plain items are keyed by their ID ("11083")
        if id and Frost.MAT_NAME[id] and type(entry) == "table" then
            seenThisScan = true
            FrostScraper.RecordExternal(id, entry.low, entry.qty, "fullscan")
        end
    end)
    A:On("MARKET_UPDATED", function()
        if not seenThisScan then return end
        seenThisScan = false
        FrostScraper.CompleteExternal("ForeverForge's full AH scan")
    end)
end

------------------------------------------------------------------ Data age

--- Seconds since the OLDEST tracked mat was last looked at (math.huge when
--- one never was) - how old the DE Values tab's data is.
function Frost.DataAge()
    local db = FrostScraper.DB and FrostScraper.DB()
    local oldest
    for _, m in ipairs(Frost.MATS) do
        local row = db and db.latest and db.latest[m.id]
        local at = row and tonumber(row.scannedAt)
        if not at then return math.huge end
        if not oldest or at < oldest then oldest = at end
    end
    return oldest and (time() - oldest) or math.huge
end

--- Enabled sniper targets whose price this addon sets (a level range on the
--- DE Values table, fixed price).
function Frost.ManagedTargets()
    local S = sniper()
    local ok, state = pcall(S and S.State or error)
    local out = {}
    for _, t in ipairs(ok and state and state.targets or {}) do
        local minL, maxL = tonumber(t.minLevel), tonumber(t.maxLevel)
        if t.on ~= false and not skipWhy(t)
            and (Frost.RangeOf("armor", minL, maxL) or Frost.RangeOf("weapon", minL, maxL)) then
            out[#out + 1] = t
        end
    end
    return out
end

--- Should GO be blocked? true and the reason while DE-priced targets are on
--- and the DE Values data is older than MAX_PRICE_AGE (or missing).
function Frost.GoBlocked()
    if #Frost.ManagedTargets() == 0 then return false end
    local age = Frost.DataAge()
    if age <= Frost.MAX_PRICE_AGE then return false end
    local mins = math.floor(Frost.MAX_PRICE_AGE / 60)
    if age == math.huge then
        return true, "DE Values data is missing. Please press RESCAN MATS on the DE Values tab."
    end
    return true, string.format("DE Values data is older than %d minutes (%d min). Please press RESCAN MATS on the DE Values tab.",
        mins, math.floor(age / 60))
end

------------------------------------------------------------------ When to scan mats

-- Not when the AH opens (selling in Blizzard's window shouldn't wait behind
-- 16 searches): FrostScraper's own scan on open is switched off, and the mats
-- are scanned when you go sniping instead - the "ForeverForge AH" button on
-- Blizzard's window (Window:UseOurs), or opening the Sniper or DE Values tab
-- (which also covers ForeverForge's window opening by itself). Skipped while
-- a scan runs or when every mat was priced in the last few minutes.
-- RESCAN MATS still scans whenever you press it.
Frost.SKIP_RESCAN = 5 * 60
if FrostScraper.SetAutoScanOnOpen then FrostScraper.SetAutoScanOnOpen(false) end

local function scanForSniping()
    if FrostScraper.IsScanning() then return end
    if Frost.DataAge() < Frost.SKIP_RESCAN then return end
    FrostScraper.Scan()
end
Frost.ScanForSniping = scanForSniping

local Window = A.Window
if Window then
    if Window.UseOurs then hooksecurefunc(Window, "UseOurs", scanForSniping) end
    if Window.Select then
        hooksecurefunc(Window, "Select", function(_, key)
            if key == "snipe" or key == "frostde" then scanForSniping() end
        end)
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(_, _, name)
    if name == ADDON then Frost.DB() end
end)
