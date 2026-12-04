--[[---------------------------------------------------------------------------
    ForeverForge Auction - Sniper.lua

    Spin to win. You list targets - "Linen Cloth, 8c each, spend up to 5g",
    "green armour and weapons up to level 25, 3s each, spend up to 2g" -
    press GO, and spin the mouse wheel. Each notch buys the next find
    waiting (Auction » Sniper: which find comes first); with nothing
    waiting the notch does nothing. A target stops when it has spent its
    money or bought its amount; the sniper stops by itself when every
    target has (Equinox 11-19).

    Why it's fast (measured on Forever, 2026-09-28):
      - Looking: one browse per target, first page only. Results come back
        cheapest first in about 0.15 s, so a new cheap listing is seen
        within a second of going up. Pages 2+ are never needed.
      - Searching: the server allows about 2 item searches a second. Only
        items that are new, got cheaper, or gained listings are searched;
        everything already seen is skipped.
      - Buying: every purchase needs its own input - the server's rule, no
        addon can get round it. While GO is on, both mouse wheel directions
        are bound to "buy next", so each notch is that input. One purchase
        is out at a time, as in Blizzard's own window: firing several at
        once only got "busy" answers and slowed everything (0.2.0 test).
        While there's anything to buy, looking and searching pause so the
        purchases get the server's whole attention.
      - The next look goes out as soon as the server is ready, not on a
        timer.
      - While the Market tab is on screen it doesn't look (its searches
        get the server); buying what it found still works, and it looks
        again when you leave that tab (Parzival 11-13 / Walord).
      - EXACT targets naming one known item are looked at together, in one
        look (C_AuctionHouse.SearchForItemKeys), then each word search on
        its own, then all the exact ones again. Each answer row goes to its
        target and is read exactly like that target's own look. A client
        without it, an error, or two looks with no answer in a row: back
        to one target a look for the session (Parzival 11-14 / Walord).

    LIVE BOARD (UI/LiveBoard.lua; Parzival 11-14 / Walord): what each look
    saw, per target (Sniper.board) - only what the sniper already reads,
    never an extra message.

    SELL targets (Parzival 11-14 / Walord): "post my Linen Cloth when the
    cheapest other seller asks 12c or more". Looked at like the others; a
    find waits for the wheel like a purchase (buys first), and one notch
    posts it from your bags (Post:PostSniper) - never under your minimum,
    never from a reading older than 30 seconds.

    Your other characters (ForeverForge 2.0, core's F.Alts - nil-checked,
    so an older core just skips this):
      - "Upgrades for my alts" (PlutoYork's idea): a BUY mode that takes
        armor and weapons at or under the max price when they're an
        upgrade for one of your included alts of this faction, within
        that alt's level window. Worked out once per item per run, a
        few per look, never per listing. Each purchase is noted for that
        alt (A.NoteBoughtFor): Bags with alt groupings files it in the
        alt's group; without them the copy that arrives names the alt on
        its tooltip. One
        of each kind per alt (two rings, trinkets, hands), kept past the
        run until that alt's gear is read again.
      - Never buys from your own characters: the listing's owner name
        when the server gives a full one, else your alts' saved listings
        at that price (their "ah" section).
      - HOW MANY can count what your alts already hold (fixed price, one
        item named with EXACT).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local AH = C_AuctionHouse

local Sniper = {
    running = false,
    queue = {},        -- buyable now, cheapest first
    inflight = {},     -- item purchases sent, waiting on the server
    seen = {},         -- keyId -> { price, qty } from the last browse
    owner = {},        -- keyId -> target that found it
    last = {},         -- recent purchases, newest first
    stats = {},
    dead = {},         -- auctionID -> when it failed: gone, don't queue it again
    missed = {},       -- auctionID -> entry: failed or timed out, in case it went through
    fails = {},        -- itemID -> { n, rest } stackables that keep failing
    altFit = {},       -- keyId -> { list, equipLoc, sure } | false: which alts it's an upgrade for
    altTaken = {},     -- altKey -> { [slot kind] = n } bought for that alt (this run + kept claims)
    altSkipSeen = {},  -- listings already counted as your alts' (counted once)
    sellQueue = {},    -- SELL finds waiting for the wheel (after the buys)
    sellOwner = {},    -- keyId / itemID -> the SELL target that searched it
    knownKeys = {},    -- itemID -> the item key a look returned (batch looks)
    ladders = {},      -- keyId / itemID -> { at, rows } the sniper's own searches (LIVE BOARD)
    boardHidden = {},  -- tile key -> true: hidden with its X until the next GO (LIVE BOARD)
    ladderWant = {},   -- keyId / itemID -> true: a right-click asked for its listings (LIVE BOARD)
    checking = {},     -- keyId -> a look's find being searched (FIND INFO: "qty checking...")
}
A.Sniper = Sniper

local FILTER = (Enum and Enum.AuctionHouseFilter) or {}
local F_POOR = FILTER.PoorQuality or 6
local F_EXACT = FILTER.ExactMatch or 5
local ERR = (Enum and Enum.AuctionHouseError) or {}
local ERR_BUSY = ERR.IsBusy or 7
local CLASS = (Enum and Enum.ItemClass) or {}
local WEAPON, ARMOR = CLASS.Weapon or 2, CLASS.Armor or 4

-- Timings. Measured on Forever: a purchase is answered in about 0.8 s, a
-- search in about 0.5 s, a look (browse) in about 0.15 s. Give-ups are
-- about 2-2.5x those: shorter, and we'd give up on answers still coming
-- and talk over the server (it takes one message at a time).
local INFLIGHT_TIMEOUT = 2
local BROWSE_TIMEOUT = 1.5
local DEAD_FOR = 120       -- seconds a listing that failed stays skipped
local FAIL_LIMIT = 3       -- stackable failures in a row before a rest
local FAIL_REST = 3
-- A purchase whose result we never heard (no answer, or an error that may
-- have been about something else) can still go through. Its cost stays
-- held against the target's limit this long, so the next notch can't spend
-- the same money twice.
local HOLD_TIMEOUT = 15
local HOLD_ERROR = 5
-- A cloth/ore purchase we let go of: its cost is held this long, and no new
-- cloth/ore purchase starts meanwhile - the server's late answer carries no
-- ID, so it must not be taken for a newer purchase's.
local LATE_HOLD = 5
local BUY_STUCK = 4        -- seconds of "busy" before a purchase is sent anyway
local COMMODITY_BACKSTOP = 8   -- after Buy.lua's own give-ups (2 s / 5 s)
local RATE_WINDOW = 10

------------------------------------------------------------------ Targets

--- Saved per character: the target list and the last GO's totals.
function Sniper.State()
    local db = A.CharDB()
    if not db.sniper then
        db.sniper = { targets = {} }
    end
    db.sniper.targets = db.sniper.targets or {}
    db.sniper.skip = db.sniper.skip or {}
    -- The old SOUND on/off button (0.7.0 and before): switched off, it
    -- becomes "None" on all three sound pickers, once.
    if db.sniper.sound == false and A.Set then
        for _, s in pairs(Sniper.SOUNDS) do A.Set(s.key, "None") end
    end
    db.sniper.sound = nil
    return db.sniper
end

------------------------------------------------------------------ Sounds

-- The sniper's three sounds: something found (waiting for your wheel), a
-- purchase, and the run finished. Each is picked under Auction » Sniper
-- from the suite's sound list (M:PlaySound), "None" for silence; the
-- defaults are the game sounds it always played. The same three pickers
-- sit on the Sniper tab under GO (the old SOUND on/off button became
-- "None" in each).
-- Master channel: an SFX volume of 0, or a flood of identical sound
-- effects, doesn't silence them (SkullCandyEdit: the sound "just stops").
-- An older core without the sound list plays the game sounds directly.
Sniper.SOUNDS = {
    found  = { key = "sniper.soundFound",  default = "Game: Whisper",     kits = { "TELL_MESSAGE" }, id = 3081 },
    bought = { key = "sniper.soundBought", default = "Game: Coins",       kits = { "LOOT_WINDOW_COIN_SOUND" }, id = 120 },
    done   = { key = "sniper.soundDone",   default = "Game: Ready Check",
        kits = { "READY_CHECK", "IG_QUEST_LIST_COMPLETE" }, id = 8960 },
}

--- Play one of the sniper's sounds ("found", "bought", "done"); "None"
--- plays nothing.
function Sniper.PlaySound(which)
    local s = Sniper.SOUNDS[which]
    if not s then return end
    local M = F.Media
    if M.PlaySound then
        M:PlaySound(A.Get(s.key, s.default), "Master")
        return
    end
    if not (PlaySound and SOUNDKIT) then return end
    local id = s.id
    for _, kit in ipairs(s.kits) do
        if SOUNDKIT[kit] then id = SOUNDKIT[kit] break end
    end
    pcall(PlaySound, id, "Master")
end

--- The category dropdown's special entry: every armour and weapon.
Sniper.GEAR = "gear"

local function categoryAt(path)
    if not path or path == Sniper.GEAR then return nil end
    local list, cat = _G.AuctionCategories, nil
    for i in string.gmatch(path, "%d+") do
        cat = list and list[tonumber(i)]
        list = cat and cat.subCategories
    end
    return cat
end
Sniper.CategoryAt = categoryAt

function Sniper.CategoryName(path)
    if path == Sniper.GEAR then return "Armor + Weapons" end
    local c = categoryAt(path)
    return c and c.name or "Whole auction house"
end

--- Is this category armor or weapons only ("Armor + Weapons", or one of
--- the game's Weapons / Armor categories and their sub-lists)? The alt
--- upgrade mode looks only there.
function Sniper.IsGearPath(path)
    if path == Sniper.GEAR then return true end
    local c = categoryAt(path)
    local f = c and c.filters
    if type(f) ~= "table" or #f == 0 then return false end
    for _, x in ipairs(f) do
        if type(x) ~= "table" or (x.classID ~= WEAPON and x.classID ~= ARMOR) then return false end
    end
    return true
end

--- The browse query for a target.
local function queryFor(t)
    local filters = {}
    for f, on in pairs(t.qualities or {}) do if on then filters[#filters + 1] = f end end
    if #filters == 0 then
        for q = 0, 5 do filters[#filters + 1] = F_POOR + q end
    end
    local classes = {}
    if t.catPath == Sniper.GEAR or (t.forAlts and not Sniper.IsGearPath(t.catPath)) then
        classes = { { classID = WEAPON }, { classID = ARMOR } }
    else
        local c = categoryAt(t.catPath)
        if c then
            classes = c.filters or {}
            if c.implicitFilter then filters[#filters + 1] = c.implicitFilter end
        end
    end
    if t.exact and t.search and t.search ~= "" then filters[#filters + 1] = F_EXACT end
    return {
        searchString = t.search or "",
        filters = filters,
        itemClassFilters = classes,
        minLevel = t.minLevel,
        maxLevel = t.maxLevel,
    }
end

--- EXACT, checked on our side. The server is sent the exact-match filter
--- too, but on Forever it doesn't honour it: "Linen Cloth" came back with
--- "Bolt of Linen Cloth", and the sniper bought 1113 bolts (SkullCandyEdit,
--- 0.6.1). So every find is checked by name before it is searched, queued
--- or bought. A name we can't read yet counts as NOT matching - never buy
--- blind.
local function itemName(key)
    local ok, info = pcall(A.KeyInfo, key)
    if not ok then info = nil end
    if key and info and info.name and info.name ~= "" then return info.name end
    local getInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if key and key.itemID and getInfo then
        local ok, name = pcall(getInfo, key.itemID)
        if ok and name and name ~= "" then return name end
    end
    return nil
end

local function norm(s)
    return (string.lower(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

--- Is this item in the target's category? The server's answer to a look
--- is the only thing that limited a category target to its category - and
--- an answer read as another target's (a late one, or more pages of an
--- earlier look) was judged by THAT target's price: a "Cloth 20c" look's
--- Bolts of Linen Cloth bought at 57c under "Metal & Stone 70c" (VinJin
--- 11-14). So every find is checked against its own target's classes too.
--- An item whose class can't be read counts as NOT in it - never buy blind.
local function classesOf(def)
    if def.catPath == Sniper.GEAR or (def.forAlts and not Sniper.IsGearPath(def.catPath)) then
        return { { classID = WEAPON }, { classID = ARMOR } }
    end
    local c = categoryAt(def.catPath)
    return c and c.filters or nil
end
function Sniper.InCategory(def, key)
    if not (def and key and key.itemID) then return true end
    local classes = classesOf(def)
    if type(classes) ~= "table" or #classes == 0 then return true end
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if type(get) ~= "function" then return true end
    local ok, _, _, _, _, _, classID, subClassID = pcall(get, key.itemID)
    if not ok or type(classID) ~= "number" then return false end
    local invType
    for _, f in ipairs(classes) do
        if type(f) == "table" and f.classID == classID
            and (f.subClassID == nil or f.subClassID == subClassID) then
            if f.inventoryType == nil then return true end
            if invType == nil then
                local gi = C_Item and C_Item.GetItemInventoryTypeByID
                local okI, it = pcall(gi or function() return nil end, key.itemID)
                invType = okI and it or false
            end
            if invType == f.inventoryType then return true end
        end
    end
    return false
end

--- The target's rarity and level range, checked on our side too
--- (Parzival 11-14: two targets in one category that differ only by
--- rarity or level could still mix their answers up). Unknown rarity or
--- level while the target filters on it counts as NOT matching.
function Sniper.InFilters(def, key)
    if not (def and key and key.itemID) then return true end
    local q = def.qualities
    local anyQ = false
    if type(q) == "table" then for _, on in pairs(q) do if on then anyQ = true break end end end
    if anyQ then
        local quality
        local okK, info = pcall(A.KeyInfo, key)
        if okK and type(info) == "table" and type(info.quality) == "number" then quality = info.quality end
        if quality == nil and C_Item and C_Item.GetItemQualityByID then
            local okQ, v = pcall(C_Item.GetItemQualityByID, key.itemID)
            if okQ and type(v) == "number" then quality = v end
        end
        if quality == nil or not q[F_POOR + quality] then return false end
    end
    local minL, maxL = tonumber(def.minLevel), tonumber(def.maxLevel)
    if minL or maxL then
        local getInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
        local okL, _, _, _, _, req = pcall(getInfo or function() end, key.itemID)
        req = okL and tonumber(req) or nil
        if req == nil then
            if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, key.itemID) end
            return false
        end
        if (minL and req < minL) or (maxL and req > maxL) then return false end
    end
    return true
end

--- Why a find priced right is NOT this target's, for the LOG (alexander100gris
--- 11-15: "targets don't trigger") - nil when it is. Said once per item a run.
function Sniper.MismatchWhy(def, key)
    if not Sniper.InCategory(def, key) then
        return "not in this target's category (the game files it elsewhere) - try the category on none"
    end
    if not Sniper.InFilters(def, key) then
        return "outside this target's rarity or level range (or not loaded yet)"
    end
end
--- An EXACT target and this item has exactly its name.
function Sniper.ExactName(def, key)
    if not (def and def.exact and def.search and def.search ~= "" and key) then return false end
    local name = itemName(key)
    return name ~= nil and norm(name) == norm(def.search)
end
function Sniper.NoteMismatch(def, key, unit)
    if not (def and key and key.itemID) then return end
    local why = Sniper.MismatchWhy(def, key)
    if not why then return end
    Sniper.mismatchNoted = Sniper.mismatchNoted or {}
    local id = A.KeyId(key)
    if Sniper.mismatchNoted[id] then return end
    Sniper.mismatchNoted[id] = true
    local info = A.KeyInfo(key)
    Sniper.Note("skipped", info and info.name or ("item " .. key.itemID), 1, unit, why)
end

function Sniper.Matches(def, key)
    if not Sniper.InCategory(def, key) then return false end
    if not Sniper.InFilters(def, key) then return false end
    if not (def and def.exact and def.search and def.search ~= "") then return true end
    local name = itemName(key)
    return name ~= nil and norm(name) == norm(def.search)
end

--- What a vendor pays for one, or nil while the game is still loading
--- the item (asked for; the next look tries again). With ForeverForge
--- 1.29.0+ it's the price seen at a vendor - Forever's server pays less
--- than the item data says for some items - or, for items not sold yet,
--- the item data's less the safety margin, if that's switched on.
local function vendorPrice(itemID)
    if not itemID then return nil end
    if F.VendorPrice then return (F.VendorPrice(itemID)) end
    local getInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    local ok, sell = pcall(function() return select(11, getInfo(itemID)) end)
    if ok and type(sell) == "number" then return sell end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
    return nil
end

-- The disenchant rolls a target can be judged by (holyjezus, 10-04).
Sniper.DE_ROLLS = {
    { key = "low", name = "Low roll", short = "Low", line = "worst result - every buy pays off (safe)",
        desc = "The worst a disenchant can give (the smallest result). Every buy pays off - the safe choice." },
    { key = "avg", name = "Average", short = "Average", line = "on average - some buys lose a little",
        desc = "What a disenchant gives on average over many. Some buys lose a little, the rest make up for it." },
    { key = "high", name = "High roll", short = "High", line = "lucky result - most buys make less (risky)",
        desc = "The best a disenchant can give (the lucky result). Most buys will make less than this - risky." },
}

--- What one of this item disenchants into at the target's roll, priced
--- from your scans; nil when it can't be disenchanted (core's list too),
--- isn't loaded yet, or one of its materials hasn't been seen in a scan
--- (a guess is no basis for spending gold).
---
--- MONEY SAFETY (2.8.3, Parzival 11-17, old prices audit): every material's
--- price must be recent too - one last seen a week ago (prices fall fast on
--- a new server) would make gear look worth more than it disenchants into
--- today, and the sniper would buy it at a loss. A price older than
--- DE_MAT_DAYS counts as unknown: nothing is bought until a scan (or
--- Auctionator's) has seen it again.
Sniper.DE_MAT_DAYS = 2
--- MONEY SAFETY (2.8.7, sageris 11-19): the price must be YOUR OWN recent
--- one (your scans, browsing or your Auctionator) - a price another player
--- shared never counts as fresh on its own (Market.OwnLow).
local function matsFresh(s)
    local oldest = time() - Sniper.DE_MAT_DAYS * 86400
    local ownLowOf = A.Market.OwnLow
    for _, line in ipairs(s.lines or {}) do
        local t = line.ownT
        if not t then
            local e = A.Market:Get(tostring(line.via or line.itemID))
            if ownLowOf then _, t = ownLowOf(e) else t = type(e) == "table" and e.t end
        end
        if not (tonumber(t) and t >= oldest) then return false end
    end
    return true
end
local function spreadValue(def, s)
    if not s or #(s.missing or {}) > 0 then return nil end
    if not matsFresh(s) then return nil end
    local v = s[def.deRoll or "low"]
    return (v and v > 0) and math.floor(v) or nil
end
--- MONEY SAFETY (2.8.7, sageris 11-19): materials priced from your own
--- recent scans (a shared price only when lower), and the item priced by
--- its own band (yours, the known list or its level). A disenchant band
--- another player shared (Market.BuyBands) counts when it makes the item
--- worth LESS; it never makes it worth more, however many players send
--- the same (2.8.8: BuyBands marks no shared band `raise`). A band whose value
--- can't be told (a material without a recent price of yours): nothing
--- is bought. Sniper.bandFrom[itemID] says whose band set the value.
Sniper.bandFrom = {}
--- Sniper » "Price disenchants by material price" (sageris 11-21):
--- "now" (default) - each material's cheapest price now; "typical" - the
--- lower of that and its 3-day middle (Market:MatTypical). Typical can
--- only make an item worth LESS, never more.
function Sniper.DEPriceMode()
    return A.Get("sniper.dePrice", "now") == "typical" and "typical" or "now"
end
local function deValue(def, itemID)
    if not (itemID and A.Market and A.Market.DisenchantSpread) then return nil end
    local M = A.Market
    local since = time() - Sniper.DE_MAT_DAYS * 86400
    local typical = Sniper.DEPriceMode() == "typical" or nil
    local others = M.BuyBands and M.BuyBands(itemID)
    Sniper.bandFrom[itemID] = nil
    if not others then return spreadValue(def, M:DisenchantSpread(itemID, nil, { since = since, typical = typical })) end
    local v = spreadValue(def, M:DisenchantSpread(itemID, nil, { since = since, band = "plain", typical = typical }))
    if not v then return nil end
    local lower, lowerFrom, raise, raiseFrom
    for _, c in ipairs(others) do
        local cv = spreadValue(def, M:DisenchantSpread(itemID, nil, { since = since, band = c.band, typical = typical }))
        if not cv then return nil end
        if cv < v and (not lower or cv < lower) then lower, lowerFrom = cv, c.from end
        if cv > v and c.raise and (not raise or cv < raise) then raise, raiseFrom = cv, c.from end
    end
    if lower then
        Sniper.bandFrom[itemID] = lowerFrom
        return lower
    end
    if raise then
        Sniper.bandFrom[itemID] = raiseFrom
        return raise
    end
    return v
end
Sniper.DEValue = deValue
--- " - band from ann, bob" for the LOG when a disenchant target's value
--- came from a band other players shared (deValue), else "".
function Sniper.BandWords(def, itemID)
    local from = def and def.underDE and itemID and Sniper.bandFrom[itemID]
    return from and (" - band from " .. from) or ""
end

-- DE SAFETY (Walord 10-17: "I would rather them have a slightly harder
-- time making money than have them lose money"). A disenchant table is
-- verified once disenchants have confirmed it (Market.DEVerified).
Sniper.DE_SAFE = {
    { key = "verified", name = "Verified only", short = "Verified only",
        line = "only items whose disenchant table is verified (safest)" },
    { key = "two", name = "Up to 2 unverified", short = "2 unverified",
        line = "plus 2 of each unverified item, to verify it (low risk)" },
    { key = "any", name = "Any item (risky)", short = "Any (risky)",
        line = "trusts the predicted table - can buy many that lose money" },
}
local UNVERIFIED_MAX = 2

--- Unverified items of this kind bought so far, and queued or waiting now.
local function unverifiedTaken(itemID)
    local db = A.DB()
    local n = (db.deUnverBought and db.deUnverBought[itemID]) or 0
    for _, e in ipairs(Sniper.queue or {}) do
        if e.key and e.key.itemID == itemID then n = n + (e.qty or 1) end
    end
    for _, f in ipairs(Sniper.inflight or {}) do
        if f.entry and f.entry.key and f.entry.key.itemID == itemID then n = n + (f.entry.qty or 1) end
    end
    return n
end

----------------------------------------------------------- Vendor safety

-- Under vendor price (Equinox 11-11): new Forever items can carry a sell
-- price in the item data that no vendor actually pays - 35 Waylaid Crates
-- bought "under vendor" that a vendor won't take at all. So:
--   - an item a vendor refused (Auction remembers it, below) is never
--     bought under vendor price again;
--   - an item whose price was never seen paid at a vendor (core's
--     VendorPriceLearned, from your buyback list) is bought 2 at most in
--     all - sell one, and it's verified: no limit any more.
local VENDOR_TRY_MAX = 2
Sniper.VENDOR_TRY_MAX = VENDOR_TRY_MAX

local function vendorTaken(itemID)
    local db = A.DB()
    local n = (db.vendorUnverBought and db.vendorUnverBought[itemID]) or 0
    for _, e in ipairs(Sniper.queue or {}) do
        local id = e.itemID or (e.key and e.key.itemID)
        if id == itemID then n = n + (e.qty or 1) end
    end
    for _, f in ipairs(Sniper.inflight or {}) do
        if f.entry and f.entry.key and f.entry.key.itemID == itemID then n = n + (f.entry.qty or 1) end
    end
    if Sniper.commodity and Sniper.commodity.itemID == itemID then n = n + (Sniper.commodity.qty or 0) end
    return n
end

--- Did a vendor refuse this item?
function Sniper.Unsellable(itemID)
    local u = itemID and A.DB().unsellable
    return u and u[itemID] and true or false
end

--- Is the vendor price of this item verified (seen paid at a vendor)?
function Sniper.VendorVerified(itemID)
    return F.VendorPriceLearned and F.VendorPriceLearned(itemID) ~= nil or false
end

--- How many more an under-vendor target may buy of this item (huge for
--- any other target, or a verified price).
function Sniper.VendorSafeLeft(def, itemID)
    if not (def and def.underVendor) then return math.huge end
    if Sniper.Unsellable(itemID) then return 0 end
    if Sniper.VendorVerified(itemID) then return math.huge end
    return math.max(0, VENDOR_TRY_MAX - vendorTaken(itemID))
end

-- Vendor safety used to stop without a word (Lulweeb 11-19: Sungrass at
-- 2c, the sniper "kept scanning saying it was there, but no purchase").
-- Now the LIVE BOARD tile, the LOG and the error log say why.
Sniper.VENDOR_HOLD_WHY = {
    check = "bought " .. VENDOR_TRY_MAX .. " to check its vendor price - sell one to a vendor and the sniper buys more",
    unsellable = "a vendor won't buy it, so the sniper never buys it under vendor price",
}

--- Is vendor safety holding an under-vendor target back from this item?
--- "unsellable" (a vendor refused it), "check" (its vendor price never
--- seen paid and VENDOR_TRY_MAX already bought - sell one to a vendor),
--- or nil. Gone by itself once a vendor has paid for one.
function Sniper.VendorHold(def, itemID)
    if not (type(def) == "table" and def.underVendor and itemID) then return nil end
    if def.sell or def.watch then return nil end
    if Sniper.Unsellable(itemID) then return "unsellable" end
    if Sniper.VendorVerified(itemID) then return nil end
    local db = A.DB()
    local bought = (db.vendorUnverBought and db.vendorUnverBought[itemID]) or 0
    if bought >= VENDOR_TRY_MAX then return "check" end
    return nil
end

--- A listing under the target's price that vendor safety kept back: one
--- LOG line and one error-log note per item a session.
function Sniper.NoteVendorHold(def, key, unit)
    local itemID = key and key.itemID
    if Sniper.VendorHold(def, itemID) ~= "check" then return end
    Sniper.vendorNoted = Sniper.vendorNoted or {}
    if Sniper.vendorNoted[itemID] then return end
    Sniper.vendorNoted[itemID] = true
    local okI, info = pcall(A.KeyInfo, key)
    local name = (okI and info and info.name) or itemName(key) or ("item " .. itemID)
    local why = Sniper.VENDOR_HOLD_WHY.check
    Sniper.Note("skipped", name, 1, unit, why)
    A.ErrNote("Sniper: " .. name .. ": " .. why .. ".", { item = tostring(name), itemID = tostring(itemID) })
end

--- A vendor wouldn't buy it: remembered for good (account-wide).
function Sniper.MarkUnsellable(itemID, name)
    if not itemID then return end
    local db = A.DB()
    db.unsellable = db.unsellable or {}
    if db.unsellable[itemID] then return end
    db.unsellable[itemID] = true
    A.Say(string.format("a vendor won't buy %s - the sniper won't buy it under vendor price again, and tooltips won't suggest vendoring it.",
        name or "that item"))
end

do
    -- The item last right-clicked at a vendor, and the vendor's answer.
    local last
    local function onUse(bag, slot)
        if not (MerchantFrame and MerchantFrame:IsShown()) then return end
        local id = C_Container and C_Container.GetContainerItemID and C_Container.GetContainerItemID(bag, slot)
        if id then last = { id = id, at = GetTime() } end
    end
    if C_Container and C_Container.UseContainerItem and hooksecurefunc then
        hooksecurefunc(C_Container, "UseContainerItem", onUse)
    end
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("UI_ERROR_MESSAGE")
    ev:SetScript("OnEvent", function(_, _, _, msg)
        if not last or GetTime() - last.at > 2 or type(msg) ~= "string" then return end
        if (issecretvalue and issecretvalue(msg)) then return end
        local refused = (_G.ERR_VENDOR_DOESNT_BUY and msg == _G.ERR_VENDOR_DOESNT_BUY)
            or string.find(string.lower(msg), "doesn't want", 1, true)
            or string.find(string.lower(msg), "does not want", 1, true)
        if not refused then return end
        local id = last.id
        last = nil
        local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id) or nil
        Sniper.MarkUnsellable(id, name)
    end)
    Sniper.NoteVendorUse = onUse   -- (tests)
end

--- May a disenchant target buy `qty` of this item? Verified tables always;
--- "two" also up to 2 of an unverified one in all; "any" anything.
function Sniper.DESafeOK(def, itemID, qty)
    if not def.underDE then return true end
    local mode = def.deSafe or "verified"
    if mode == "any" then return true end
    -- (MONEY SAFETY 2.8.7: your disenchants or Classic's records only -
    -- other players' verifications never count here.)
    if A.Market.DEVerifiedForBuy and A.Market.DEVerifiedForBuy(itemID) then return true end
    if mode ~= "two" then return false end
    return unverifiedTaken(itemID) + (qty or 0) <= UNVERIFIED_MAX
end

--- Is this target's limit worked out per item (under vendor / under DE
--- value) rather than one fixed price?
local function byValue(def) return (def.underVendor or def.underDE or def.underMarket or def.underNext) and true or false end

-- Under usual price: days of full scans an item needs first (one odd day
-- of prices is not "usual"), and the share of it paid by default.
Sniper.MARKET_DAYS = 2
Sniper.MARKET_PCT = 50
-- Under the next price (thezeke74 11-10): fresh mistakes like a missing
-- zero - listings at or under this share of the next price up.
Sniper.NEXT_PCT = 50
-- Days of your own scans Buy: Next needs without a recent going rate (2.8.9).
Sniper.NEXT_USUAL_DAYS = 2
Sniper.ByValue = byValue

--- The most a target pays for one of this item. A fixed price, or for an
--- "under vendor price" / "under DE value" target a copper under what a
--- vendor pays / what it disenchants into - then also that value. nil:
--- nothing to gain (worth 1c or nothing) or the value isn't known yet.
-- The deposit posting one costs. nil when it can't be known yet - the
-- vendor price (what deposits are worked out from) isn't loaded - so a
-- resale is never judged as if posting were free (fails closed -
-- Parzival 11-25). 0 when there is no deposit model.
local function depositFor(itemID)
    local M = A.Market
    if not (M and M.Deposit) then return 0 end
    local okU, unstack = pcall(M.Unstackable or function() return false end, itemID)
    unstack = okU and unstack or false
    local vendor = vendorPrice(itemID)
    if vendor == nil then return nil end
    local ok, d = pcall(M.Deposit, vendor, unstack)
    d = ok and tonumber(d)
    if not d then return nil end
    return d
end
Sniper.ResaleDeposit = depositFor   -- (tests)

--- What reselling one at `price` brings: less the 5% cut and a deposit.
--- nil when the deposit isn't known yet (nothing is bought on a guess).
local function resaleNet(itemID, price)
    local deposit = depositFor(itemID)
    if not deposit then return nil end
    return math.floor(price * 0.95 - deposit)
end

--- Under usual price's limit and resale net from a reference price
--- (the usual price, or - MONEY SAFETY 2.8.2 - the live going rate when
--- that is lower): at most the share you set of it, and never as much as
--- reselling one really brings (less the 5% cut and a deposit).
local function usualCap(def, itemID, ref)
    if not ref or ref <= 1 then return nil end
    local pct = math.max(1, math.min(99, tonumber(def.marketPct) or Sniper.MARKET_PCT))
    local max = math.floor(ref * pct / 100)
    -- Deposit not known yet (vendor price not loaded): no limit, so
    -- nothing bought this pass - the price is asked for, the next pass
    -- has it (fails closed - Parzival 11-25).
    local net = resaleNet(itemID, ref)
    if not net then return nil, nil, "its vendor price isn't loaded yet, so the deposit to resell it isn't known" end
    if net <= 1 then return nil end
    max = math.min(max, net - 1)
    if max < 1 then return nil end
    return max, net
end
Sniper.UsualCap = usualCap   -- (tests)

--- MONEY SAFETY (2.8.2, Equinox 11-17: 720 Raw Spotted Yellowtail at the
--- going rate of 14c, "65% of usual" from an old, higher usual price):
--- the going rate of a stackable from the listings the sniper just read -
--- the average price of the cheapest 15% of everything listed (a handful
--- of cheap ones can't make it - a real bargain still is one). nil when
--- nothing is listed.
function Sniper.LiveRate(itemID)
    local prices, counts, total = {}, {}, 0
    for i = 1, AH.GetNumCommoditySearchResults(itemID) do
        local res = AH.GetCommoditySearchResultInfo(itemID, i)
        if not res then break end
        local u, q = res.unitPrice, res.quantity or 0
        if u and q > 0 then
            if not counts[u] then prices[#prices + 1] = u end
            counts[u] = (counts[u] or 0) + q
            total = total + q
        end
    end
    if total <= 0 then return nil end
    table.sort(prices)
    local want, got, sum = math.max(1, total * 0.15), 0, 0
    for _, u in ipairs(prices) do
        local take = math.min(counts[u], want - got)
        sum, got = sum + u * take, got + take
        if got >= want then break end
    end
    if got <= 0 then return prices[1] end
    return math.floor(sum / got + 0.5)
end

--- MONEY SAFETY (2.8.3, Parzival 11-17, old prices audit): the same for
--- gear (Buy: Usual, one listing each). The 2.8.2 fix only covered
--- stackables, so with an old, higher usual price every boot listed at
--- today's price still looked like a bargain. Gear has too few listings
--- for an average, so the live check is what reselling one really brings:
--- the cheapest listing that is NOT bought (above the limit, not yours).
--- Limit and profit come from the lower of that and the usual price, again
--- until it settles - so everything bought is under its share of the
--- cheapest one left up. Nothing listed above the limit (the whole market
--- is "a bargain"): nothing proves it resells at the usual price - nil,
--- nothing bought. Returns max, sell (each no higher than given).
function Sniper.GearLiveCap(def, key, max, sell)
    local n = AH.GetNumItemSearchResults(key) or 0
    for _ = 1, 50 do
        local up
        for i = 1, n do
            local res = AH.GetItemSearchResultInfo(key, i)
            if res and res.buyoutAmount and res.buyoutAmount > 0 and not res.containsOwnerItem then
                local u = res.buyoutAmount / A.ItemResultQty(res, key.itemID)
                if u > max and (not up or u < up) then up = u end
            end
        end
        if not up then return nil end
        local lmax, lnet = usualCap(def, key.itemID, math.floor(up))
        if not lmax then return nil end
        if lnet and sell and lnet < sell then sell = lnet end
        if lmax >= max then return max, sell end
        max = lmax
    end
    return nil   -- never settled: not bought
end

--- MONEY SAFETY (2.8.6, Equinox 11-18: salt listed at 25c under a 50c
--- going rate was "a bargain" - but a vendor sells it for 20c). The
--- cheapest a shop sells one for, from core's Where to buy book (F.Shops:
--- only shops seen on Forever, by you or other ForeverForge players; your
--- faction's and neutral ones). Gold only and always in stock: shops that
--- also want tokens or items, or sell only a few, don't count. nil:
--- no such shop known (or an older core). Also returns the shop's row.
local shopPrices, shopHooked = {}, false
function Sniper.ShopPrice(itemID)
    local SH = F.Shops
    itemID = tonumber(itemID)
    if not (itemID and SH and SH.For) then return nil end
    if not shopHooked and SH.OnChange then
        shopHooked = true
        SH.OnChange(function() wipe(shopPrices) end)
    end
    local hit = shopPrices[itemID]
    if hit == nil then
        hit = false
        local ok, rows = pcall(SH.For, itemID)
        if ok and type(rows) == "table" then
            -- MONEY SAFETY (2.8.8, audit 11-19): a shop another player
            -- shared only ever LOWERS the cap - it's simply one more row,
            -- and core 2.9.4 never lets it replace a shop you opened. One
            -- that says a shop sells it for less than a vendor pays for it
            -- can't be right: left out.
            local floorP = vendorPrice(itemID)
            for _, row in ipairs(rows) do
                local p = type(row) == "table" and tonumber(row.price)
                local believable = p and not (row.src == "shared" and floorP and floorP > 0 and p < floorP)
                if p and p > 0 and believable and not row.ext and not row.limited and (not hit or p < hit.price) then hit = row end
            end
        end
        shopPrices[itemID] = hit
    end
    if not hit then return nil end
    return tonumber(hit.price), hit
end
--- (Tests: forget the prices read from the book.)
function Sniper.ForgetShopPrices() wipe(shopPrices) end

--- The most a buy-to-resell target (Buy: Usual, Buy: Next) pays for one
--- of an item a shop sells: a copper under the shop's price (setting
--- sniper.underShopPrice, on). Fixed prices are the player's own choice
--- (often a shopping list), so they are left alone. nil: no cap. Also
--- returns the shop's price for one.
function Sniper.ShopCap(def, itemID)
    if not (type(def) == "table" and (def.underMarket or def.underNext)) then return nil end
    if def.sell or def.watch or def.forAlts then return nil end
    if A.Get("sniper.underShopPrice", true) == false then return nil end
    local p = Sniper.ShopPrice(itemID)
    if not p then return nil end
    return math.ceil(p) - 1, p
end

--- A LOG line once an item a run: a listing a buy-to-resell target would
--- have bought (`limit` = its price limit without the shop cap) isn't,
--- because a shop sells it for as little or less.
function Sniper.NoteShopSkip(def, key, unit, limit)
    if not (def and key and key.itemID and unit and limit) or unit > limit then return end
    local cap, p = Sniper.ShopCap(def, key.itemID)
    if not cap or unit <= cap then return end
    Sniper.shopNoted = Sniper.shopNoted or {}
    local id = A.KeyId(key)
    if Sniper.shopNoted[id] then return end
    Sniper.shopNoted[id] = true
    local _, row = Sniper.ShopPrice(key.itemID)
    local SH = F.Shops
    local okP, text = pcall(SH and SH.PriceText or error, row, true)
    if not (okP and type(text) == "string") then text = A.MoneyPlain(math.ceil(p)) end
    local info = A.KeyInfo(key)
    Sniper.Note("skipped", info and info.name or itemName(key) or ("item " .. key.itemID), 1, unit,
        "a vendor sells it for " .. text)
end

--- The most a target pays for one of an item, and what reselling one
--- brings (see valueMax). A buy-to-resell target never pays as much as a
--- shop sells it for (Sniper.ShopCap): then a third value, the limit it
--- had before that (for the LOG).
local valueMax
function Sniper.MaxFor(def, itemID, suffix)
    local max, sell = valueMax(def, itemID, suffix)
    if not max then return nil, sell end
    local shop = itemID and Sniper.ShopCap(def, itemID)
    if shop and max > shop then
        if shop < 1 then return nil, nil, max end
        return shop, sell, max
    end
    return max, sell
end

valueMax = function(def, itemID, suffix)
    if not byValue(def) then return def.maxPrice end
    -- Under the next price: to find candidates, a share of what it goes
    -- for; each listing is then judged against the real next price up
    -- (Sniper.NextRef). MONEY SAFETY (2.8.1, Joey 11-15: 101 Lesser
    -- Healing Potions at 11c that resell at a loss): with both a going rate
    -- and a usual price, the LOWER one - a stale or inflated one must never
    -- raise what a purchase may cost.
    if def.underNext then
        if not (itemID and A.Market) then return nil end
        -- MONEY SAFETY (2.8.7, sageris 11-19): both from your own scans
        -- (a shared one only when lower - Market:BuyRate / BuyUsual).
        -- MONEY SAFETY (2.8.8, audit 11-19): the going rate only when it's
        -- recent (Market:BuyRate - a month-old rate made a 1s market look
        -- like a bargain); with neither a recent rate nor days of your own
        -- scans, nothing is bought.
        -- MONEY SAFETY (2.8.9, sageris 11-19: one day of your scans 13 days
        -- ago still set the price): without a recent going rate, the usual
        -- price counts only with at least NEXT_USUAL_DAYS days of your own
        -- scans, one of them in the last Market.OWN_RATE_DAYS
        -- (Market:BuyUsual's `recentDays`). Two days, not one: the usual
        -- price of two days is the LOWER day, so one odd day can't set it.
        -- With a recent going rate, any day of yours may only lower it.
        local pk = A.PriceKey(itemID, suffix)
        local rate = tonumber((A.Market:BuyRate(pk))) or 0
        local usual
        if rate > 0 then
            usual = tonumber((A.Market:BuyUsual(pk, 1))) or 0
        else
            usual = tonumber((A.Market:BuyUsual(pk, Sniper.NEXT_USUAL_DAYS, A.Market.OWN_RATE_DAYS or 2))) or 0
        end
        local ref
        if rate > 0 and usual > 0 then ref = math.min(rate, usual)
        elseif rate > 0 then ref = rate
        elseif usual > 0 then ref = usual
        else return nil end
        if ref <= 1 then return nil end
        local pct = math.max(1, math.min(99, tonumber(def.nextPct) or Sniper.NEXT_PCT))
        local net = resaleNet(itemID, ref)
        if not net or net <= 1 then return nil end
        local max = math.min(math.floor(ref * pct / 100), net - 1)
        if max < 1 then return nil end
        return max, net
    end
    -- Under usual price (Wrest 10-20): at most the share you set of what
    -- it usually goes for, from your full scans over the last two weeks;
    -- items without enough days of prices are skipped.
    if def.underMarket then
        -- MONEY SAFETY (2.8.7, sageris 11-19): only days your own full
        -- scans saw count (Market:BuyUsual) - shared prices can only lower it.
        if not (itemID and A.Market and A.Market.BuyUsual) then return nil end
        local usual = A.Market:BuyUsual(A.PriceKey(itemID, suffix), Sniper.MARKET_DAYS)
        if not usual or usual <= 1 then return nil end
        -- What reselling one really brings: the usual price less the 5%
        -- cut and a deposit (MrWissenschaft 11-12: buys near the limit
        -- lost money once posted). Never pay that much or more.
        local umax, unet = usualCap(def, itemID, usual)
        return umax, unet
    end
    local sell
    if def.underDE then sell = deValue(def, itemID) else sell = vendorPrice(itemID) end
    if not sell or sell <= 1 then return nil end
    if def.underVendor and Sniper.Unsellable(itemID) then return nil end
    if def.underDE and not Sniper.DESafeOK(def, itemID, 0) then return nil end
    return sell - 1, sell
end

--- MONEY SAFETY (2.8.1): an under-the-next-price find's profit is judged
--- by what reselling at the REAL next price up brings, when that is less
--- than the price MaxFor worked from. Other targets: `sell` unchanged.
function Sniper.NextSell(def, itemID, sell, nextRef)
    if not (def and def.underNext and sell and nextRef and itemID) then return sell end
    local net = resaleNet(itemID, nextRef)
    if not net then return nil end   -- (unknown: profitOK says no)
    return math.min(sell, net)
end

--- MONEY SAFETY (2.8.5, Equinox 11-18: "Next: 60%", How many 20 - bought
--- 20 Goldthorn Tea at 4s, the going rate, because the next price up was
--- 12s - but 56 more stayed listed at 4s). "The next price up" is the
--- price of the first one you DON'T buy: when a purchase takes only part of
--- the cheap ones (How many, Spend up to, Leave, money), the rest are what
--- you'd resell against. Settles the amount: the most of the cheapest that
--- are each at or under the share of the first price left up. `full` = the
--- cheap tiers as listed (not yours), cheapest first. Returns qty, sell.
function Sniper.NextSettle(def, itemID, full, nextRef, qty, sell)
    if not (def and def.underNext and full) then return qty, sell end
    local pct = math.max(1, math.min(99, tonumber(def.nextPct) or Sniper.NEXT_PCT))
    for _ = 1, 50 do
        if qty < 1 then return 0, sell end
        local left, ref = qty, nil
        for _, t in ipairs(full) do
            if left < t.qty then ref = t.price break end
            left = left - t.qty
        end
        ref = ref or nextRef
        if not ref then return 0, sell end
        local fits = 0
        for _, t in ipairs(full) do
            if fits >= qty or t.price * 100 > ref * pct then break end
            fits = fits + math.min(t.qty, qty - fits)
        end
        if fits >= qty then return qty, Sniper.NextSell(def, itemID, sell, ref) end
        qty = fits
    end
    return 0, sell
end

--- SELLS AT LEAST (Walord 11-12): only items that sell. The share of an
--- item's cheap listings that sell in a day, from your full scans
--- (Market:SellRate) - for buying to sell again, so fixed price and under
--- usual price only (under vendor and DE value never go back up). Items
--- without two scan-to-scan checks yet are skipped, not guessed at.
Sniper.SELLS_CHECKS = 2
function Sniper.UsesSells(def)
    return def and not def.forAlts and not def.underVendor and not def.underDE and not def.sell or false
end
function Sniper.SellsOK(def, itemID, suffix)
    local want = tonumber(def and def.minSells)
    if not (want and want > 0) or not Sniper.UsesSells(def) then return true end
    if not (itemID and A.Market and A.Market.SellRate) then return false end
    local rate = A.Market:SellRate(A.PriceKey(itemID, suffix), Sniper.SELLS_CHECKS)
    -- Nothing known yet (thezeke74): a small test - 2 at most - so your
    -- own sales can start telling.
    if rate == nil then return Sniper.TestLeft(itemID) > 0 end
    return rate * 100 >= want
end

-- Test buys of items whose sales aren't known yet, per item, for good.
Sniper.TEST_BUY = 2
function Sniper.TestLeft(itemID)
    local t = A.DB().sellsTest
    return math.max(0, Sniper.TEST_BUY - ((t and t[itemID]) or 0))
end

-- Bought this run, per item (a purchase takes a while to reach your bags).
Sniper.runBought = {}

--- What you already hold: bags and bank, plus your alts (core's alt data).
function Sniper.Held(itemID)
    local n = 0
    local ok, c = pcall(GetItemCount or function() return 0 end, itemID, true)
    if ok and tonumber(c) then n = tonumber(c) end
    local AL = Sniper.AltsAPI and Sniper.AltsAPI()
    if AL and AL.Totals then
        local ok2, tot = pcall(AL.Totals, AL, itemID)
        if ok2 and type(tot) == "table" then n = n + (tonumber(tot.alts) or 0) end
    end
    -- Bought and not in your bags yet: this run's purchases, or (2.8.8)
    -- everything still on its way by mail from earlier runs.
    -- MONEY SAFETY (2.8.9, sageris 11-19): and everything in your mailbox.
    -- Opening the mailbox starts "on its way" afresh (Mail.lua ReadInbox),
    -- so what was left in it (bags full, or not taken yet) counted as
    -- nothing and a later run could buy past SELLS. Sniper.InMail: the
    -- mailbox at its last read plus what was bought since (an item is in
    -- one or the other, never both).
    return n + math.max(Sniper.runBought[itemID] or 0, Sniper.InMail(itemID))
end

--- How many of an item are queued, being bought or waiting on the server
--- (all targets). `committed`: only those being bought or waiting (a
--- purchase about to go out: the rest of the queue isn't bought yet).
local function pendingOf(itemID, committed)
    local n = 0
    if not committed then
        for _, e in ipairs(Sniper.queue or {}) do
            local id = e.itemID or (e.key and e.key.itemID)
            if id == itemID then n = n + (e.qty or 1) end
        end
    end
    for _, f in ipairs(Sniper.inflight or {}) do
        if f.entry and f.entry.key and f.entry.key.itemID == itemID then n = n + (f.entry.qty or 1) end
    end
    if Sniper.commodity and Sniper.commodity.itemID == itemID then n = n + (Sniper.commodity.qty or 0) end
    return n
end
Sniper.PendingOf = pendingOf

--- SELLS targets buy at most about 2 days of sales, less what you already
--- hold (thezeke74 11-10: a stack of Dark Rum came back in the mail). For
--- an item whose sales aren't known: the test's 2. math.huge without SELLS.
--- MONEY SAFETY (2.8.8, audit 11-19: 2 left, 6 listings found - 6 bought):
--- everything queued, being bought or waiting on the server counts too
--- (`committed`: only what's being bought or waiting - the check just
--- before a purchase), and the finds of one look are added up as they're
--- queued.
Sniper.SELL_DAYS = 2
function Sniper.SellsLeft(def, itemID, suffix, committed)
    local want = tonumber(def and def.minSells)
    if not (want and want > 0) or not Sniper.UsesSells(def) or not itemID then return math.huge end
    local pk = A.PriceKey(itemID, suffix)
    local rate = A.Market.SellRate and A.Market:SellRate(pk, Sniper.SELLS_CHECKS)
    if rate == nil then return math.max(0, Sniper.TestLeft(itemID) - pendingOf(itemID, committed)) end
    local e = A.Market:Get(pk)
    local cheap = type(e) == "table" and (e.cheap or e.qty) or 0
    local perDay = rate * cheap
    return math.max(0, math.ceil(Sniper.SELL_DAYS * perDay) - Sniper.Held(itemID) - pendingOf(itemID, committed))
end

------------------------------------------------------------- Other addons

-- Hooks for other addons (thezeke74 11-10). Walord would rather build
-- what's missing in - so each one is listed (/ffah api) to show what
-- people reach for. A.API.Users: name -> what it registered.
A.API = A.API or { users = {} }
local API = A.API
local function noteUser(name, what)
    name = tostring(name or "?")
    API.users[name] = API.users[name] or {}
    API.users[name][what] = true
end
API.sniperFilters = {}
--- fn(info) -> how many it may buy (0 skips it) [, a short reason].
--- info = { itemID, key, qty, unit, target }. A filter that errors allows
--- none of it (fails closed - Parzival 11-25).
function API.AddSniperFilter(name, fn)
    if type(fn) ~= "function" then return end
    API.sniperFilters[#API.sniperFilters + 1] = { name = tostring(name or "?"), fn = fn }
    noteUser(name, "sniper filter")
end
--- How many of this find the other addons' filters allow (qty itself
--- when there are none), and the reason of the one that cut it.
function Sniper.FilterQty(def, key, qty, unit)
    local allowed, why = qty, nil
    for _, f in ipairs(API.sniperFilters) do
        local ok, n, reason = pcall(f.fn, { itemID = key and key.itemID, key = key, qty = qty, unit = unit, target = def })
        -- Fail closed (Parzival 11-25): a filter that errors - it can't
        -- say yes or no - allows none, never all.
        if not ok then
            return 0, f.name .. ": its filter failed, so nothing is bought"
        end
        if tonumber(n) and tonumber(n) < allowed then
            allowed = math.max(0, math.floor(tonumber(n)))
            why = f.name .. (reason and (": " .. tostring(reason)) or "")
        end
    end
    return allowed, why
end
API.NoteUser = noteUser

API.scanItem, API.letters, API.tipLines = {}, {}, {}
--- After a full scan works out each item: fn(priceKey, entry, counts) -
--- entry = { low, rate, qty, ... }, counts = { [copper each] = how many }.
function API.OnFullScanItem(name, fn)
    if type(fn) ~= "function" then return end
    API.scanItem[#API.scanItem + 1] = { name = tostring(name or "?"), fn = fn }
    noteUser(name, "full scan items")
end
--- Each letter when your inbox is read: fn(index, { sender, subject,
--- money, daysLeft, itemCount, invoice = GetInboxInvoiceInfo's kind }).
function API.OnMailLetter(name, fn)
    if type(fn) ~= "function" then return end
    API.letters[#API.letters + 1] = { name = tostring(name or "?"), fn = fn }
    noteUser(name, "mail letters")
end
--- A line of your own under Auction's on item tooltips: fn(tooltip,
--- itemID, link) - add lines with tooltip:AddLine / AddDoubleLine.
function API.AddTooltipLine(name, fn)
    if type(fn) ~= "function" then return end
    API.tipLines[#API.tipLines + 1] = { name = tostring(name or "?"), fn = fn }
    noteUser(name, "tooltip lines")
end
--- Call every registered fn in `list` with the arguments, errors ignored.
function API.Run(list, ...)
    for i = 1, #list do pcall(list[i].fn, ...) end
end
--- "/ffah api": which addons use these hooks, and for what.
function API.Status()
    local out = {}
    for name, what in pairs(API.users) do
        local w = {}
        for k in pairs(what) do w[#w + 1] = k end
        table.sort(w)
        out[#out + 1] = name .. ": " .. table.concat(w, ", ")
    end
    table.sort(out)
    if #out == 0 then out[1] = "no other addon uses ForeverForge Auction's hooks." end
    return out
end

--- Enough profit in one purchase of `qty` costing `cost`, sold to a
--- vendor (or disenchanted) at `sell` each? (Fixed-price targets: always.)
--- Their example: 40 Linen Cloth at 3c under vendor is 1s 20c, over a 1s
--- minimum. A percent (minPct, PlutoYork's idea 10-11) is profit on what
--- the buy costs - 20%: 1s on a 3s buy passes, 1s on a 5g one doesn't.
--- Gold, percent, both or neither: a buy must meet every one set, and
--- always makes at least 1c.
local function profitOK(def, sell, qty, cost)
    if not byValue(def) then return true end
    if sell == nil then return false end
    local profit = sell * qty - cost
    if profit < math.max(1, def.minProfit or 0) then return false end
    local pct = def.minPct
    return not (pct and pct > 0) or profit * 100 >= cost * pct
end

-- (Suffix ID -> its words, "of the monkey": built once from A.SUFFIX_ID.)
local skipTails
--- On the sniper's skip list (A.Skip)? true, false, or nil when only the
--- name could tell and it isn't loaded yet.
local function skipped(key)
    if not (A.Skip and key) then return false end
    local name = A.Skip:HasWords() and itemName(key) or nil
    -- Fail closed (Parzival 11-25): a random-suffix item's name can be the
    -- plain item's ("Robe of Power", or one whose full name hadn't loaded -
    -- A.KeyInfo keeps it), so a skip word in its suffix ("monkey") never
    -- caught it. Its suffix's words count too, as the search words do.
    local suffix = name and tonumber(key.itemSuffix)
    if suffix and suffix ~= 0 then
        if not skipTails then
            skipTails = {}
            for tail, id in pairs(A.SUFFIX_ID or {}) do skipTails[id] = tail end
        end
        local tail = skipTails[suffix]
        if tail and not string.find(string.lower(name), tail, 1, true) then name = name .. " " .. tail end
    end
    return A.Skip:Catches(key.itemID, name)
end
Sniper.Skipped = skipped

------------------------------------------------------------------ Your alts

--- Core's alt features (F.Alts) when they're there and switched on
--- (Core » Your characters), else nil.
local function altsAPI()
    local AL = F.Alts
    if type(AL) ~= "table" or type(AL.Enabled) ~= "function" then return nil end
    local ok, on = pcall(AL.Enabled, AL)
    if not (ok and on) then return nil end
    return AL
end
Sniper.AltsAPI = altsAPI

--- Can "Upgrades for my alts" work? true, or false and why: "core" (a
--- ForeverForge core from before 2.0) or "off" (alt-aware features are
--- switched off).
function Sniper.AltsReady()
    local AL = F.Alts
    if type(AL) ~= "table" or not (AL.BestUpgrades and AL.Upgrade and AL.List and AL.AddIntent) then
        return false, "core"
    end
    if not altsAPI() then return false, "off" end
    return true
end

--- The alts gear may be bought for: included, this faction, mailable.
function Sniper.AltRows()
    local AL = altsAPI()
    if not (AL and AL.List) then return {} end
    local ok, rows = pcall(AL.List, AL, { mailableOnly = true, sort = "name" })
    return (ok and type(rows) == "table") and rows or {}
end

--- An alt's name to show, "Brandy Mae (Bank)"; plain: no class color.
function Sniper.AltName(key, plain)
    local AL = F.Alts
    if type(AL) == "table" and AL.Name then
        local ok, n = pcall(AL.Name, AL, key, { plain = plain })
        if ok and type(n) == "string" and n ~= "" then return n end
    end
    return (string.gsub(tostring(key or "?"), "%-[^%-]*$", ""))
end

local function stripRealm(s) return (string.gsub(s, "%-[^%-]*$", "")) end
local function secretValue(v) return issecretvalue ~= nil and issecretvalue(v) or false end
local function serverNow() return (F.Now and F.Now()) or time() end

-- A saved listing with no end time is trusted this long after the read
-- (auctions last 48 hours at most).
local LISTING_FOR = 48 * 3600
local OWN_FOR = 30

--- Each live listing in an alt's saved "ah" section: fn(itemID, unit
--- price). The section is written by UI/MyAuctions.lua (A.AltAH.Publish /
--- AddPosted) as { { id, q, u, exp, est, s }, ... } - u is the price each
--- in copper (nil: a bid-only listing, never bought here), exp its end
--- time. The plan's longer names (qty, unit, buyout) are read too.
local function eachListing(sec, readAt, fn)
    if type(sec) ~= "table" then return end
    local list = type(sec.listings) == "table" and sec.listings or sec
    local t = serverNow()
    for _, l in pairs(list) do
        if type(l) == "table" then
            local s = l.s or l.itemString or l.link
            local id = tonumber(l.id or l.itemID)
                or (type(s) == "string" and tonumber(s:match("item:(%-?%d+)") or s:match("^(%d+)")))
            local qty = math.max(1, tonumber(l.q or l.qty or l.quantity) or 1)
            local unit = tonumber(l.u or l.unit or l.unitPrice)
            if not unit and tonumber(l.buyout) then unit = tonumber(l.buyout) / qty end
            local ends = tonumber(l.exp or l.ends)
            local live
            if ends then live = ends > t else live = readAt ~= nil and t - readAt < LISTING_FOR end
            if id and unit and unit > 0 and live then fn(id, unit) end
        end
    end
end

-- Your other characters (this account and linked ones, either faction):
-- full names and keys, lower-case -> key, and their saved listings by
-- item. Rebuilt at most every 30 s, and whenever core says their data
-- changed.
local own, ownAt = nil, -100

local function ownCharacters()
    if own and GetTime() - ownAt < OWN_FOR then return own end
    local out = { names = {}, listings = {}, any = false }
    local AL = altsAPI()
    if AL and AL.List then
        local ok, rows = pcall(AL.List, AL, { faction = "all", includeExcluded = true })
        for _, row in ipairs((ok and type(rows) == "table") and rows or {}) do
            local key = type(row) == "table" and row.key
            if type(key) == "string" and key ~= "" and not row.isMe then
                out.any = true
                out.names[key:lower()] = key
                -- Never by a first name alone: they aren't unique on Forever.
                local bare = stripRealm(key)
                if bare:find("%s") then out.names[bare:lower()] = key end
                if type(row.name) == "string" and row.name:find("%s") then out.names[row.name:lower()] = key end
                local okGet, v = pcall(AL.Get, AL, key)
                if okGet and type(v) == "table" and type(v.ah) == "table" then
                    local readAt = type(v.at) == "table" and tonumber(v.at.ah) or nil
                    eachListing(v.ah, readAt, function(id, unit)
                        out.listings[id] = out.listings[id] or {}
                        table.insert(out.listings[id], { unit = unit, key = key })
                    end)
                end
            end
        end
    end
    own, ownAt = out, GetTime()
    return out
end

if F.Registry and F.Registry.On then
    local function forget() own = nil end
    F.Registry:On("FG_ALTS_CHANGED", forget)
    F.Registry:On("FG_ALT_SETTINGS_CHANGED", forget)
    F.Registry:On("FG_ALT_FORGOTTEN", forget)
    F.Registry:On("FG_ALT_RENAMED", forget)
end

--- Is this search result one of your other characters' listings? true,
--- how it was told ("account", "owner", "listing") and the alt's key when
--- known. The server's own flag first, then the owner's full name; when
--- the owners aren't all named in full, your alts' saved listings of this
--- item at this unit price (a stranger at exactly that price is skipped
--- too - never buy your own).
function Sniper.FromAlt(res, itemID, unit)
    if type(res) ~= "table" then return false end
    if res.containsAccountItem then return true, "account" end
    local o = ownCharacters()
    if not o.any then return false end
    local owners, named = res.owners, false
    if type(owners) == "table" and #owners > 0 then
        named = true
        for _, name in ipairs(owners) do
            if type(name) ~= "string" or secretValue(name) then
                named = false
            else
                local low = name:lower()
                local hit = o.names[low] or (low:find("%s") and o.names[stripRealm(low)])
                if hit then return true, "owner", hit end
                -- A first name alone proves nothing either way.
                if not stripRealm(name):find("%s") then named = false end
            end
        end
        if (tonumber(res.totalNumberOfOwners) or #owners) > #owners then named = false end
    end
    if named then return false end
    -- Saved prices are whole copper (MyAuctions rounds them): compare the
    -- same way.
    local l = itemID and unit and o.listings[itemID]
    if l then
        local want = math.floor(unit + 0.5)
        for _, x in ipairs(l) do
            if math.floor(x.unit + 0.5) == want then return true, "listing", x.key end
        end
    end
    return false
end

-- Counted once each in "skipped N from your alts".
local function altSkip(res, itemID, unit, id)
    if not Sniper.FromAlt(res, itemID, unit) then return false end
    id = id or res.auctionID or (tostring(itemID) .. ":" .. tostring(unit))
    if not Sniper.altSkipSeen[id] then
        Sniper.altSkipSeen[id] = true
        Sniper.stats.altSkipped = (Sniper.stats.altSkipped or 0) + 1
    end
    return true
end

-- New alt upgrade checks per look at most; the rest wait for the next
-- look (each answer is kept for the run).
local ALT_CHECKS = 12
-- Kinds of gear that go in the same place on a character count as one
-- kind: a robe is a chest piece; every weapon, shield and off-hand item
-- shares the hands; wands, bows, guns and thrown weapons share the ranged
-- slot.
local SLOT_GROUP = {
    INVTYPE_ROBE = "INVTYPE_CHEST",
    INVTYPE_WEAPON = "HANDS", INVTYPE_WEAPONMAINHAND = "HANDS", INVTYPE_WEAPONOFFHAND = "HANDS",
    INVTYPE_2HWEAPON = "HANDS", INVTYPE_SHIELD = "HANDS", INVTYPE_HOLDABLE = "HANDS",
    INVTYPE_RANGEDRIGHT = "INVTYPE_RANGED", INVTYPE_THROWN = "INVTYPE_RANGED", INVTYPE_RELIC = "INVTYPE_RANGED",
}
-- How many of one kind fit on one alt: two rings, two trinkets, two hands.
local TWO_SLOTS = { INVTYPE_FINGER = 2, INVTYPE_TRINKET = 2, HANDS = 2 }
-- A two-hander fills both hands.
local SLOT_SIZE = { INVTYPE_2HWEAPON = 2 }
Sniper.SLOT_GROUP = SLOT_GROUP

-- What was bought for an alt is kept (per character, Sniper.State().altClaims)
-- past the run: until that alt's gear is read again after the purchase
-- (they've logged in since, and wear it or don't need it), or as long as
-- core keeps a purchase noted for an alt (its intents: 7 days).
local CLAIM_LIFE = 7 * 24 * 3600

local function equipLocOf(link)
    local get = F.API and F.API.GetItemInfo
    if not get then return nil end
    local ok, name, _, _, _, _, _, _, _, loc = pcall(get, link)
    if ok and name then return loc or "" end
    return nil
end

--- Which of your alts this gear is an upgrade for, worked out once per
--- item per run: { list = { { key, result }, ... best first }, equipLoc,
--- sure, link }, false for nobody, or nil when it can't be told yet (the
--- item is still loading, or this look's checks are used up) - asked
--- again on the next look. link: a real listing's link (sure); without
--- one the item key's own link stands in.
local function altFitFor(key, link, budget)
    if not key then return false end
    local id = A.KeyId(key)
    local hit = Sniper.altFit[id]
    if hit ~= nil and (hit == false or hit.sure or not link) then return hit end
    if budget then
        if budget.n <= 0 then return nil end
        budget.n = budget.n - 1
    end
    local AL = altsAPI()
    if not (AL and AL.BestUpgrades and AL.Upgrade) then
        Sniper.altFit[id] = false
        return false
    end
    local l = link or A.ListingLink(key) or A.LinkFromKey(key)
    if not l then return nil end
    local loc = equipLocOf(l)
    if not loc then
        if key.itemID and C_Item and C_Item.RequestLoadItemDataByID then
            pcall(C_Item.RequestLoadItemDataByID, key.itemID)
        end
        return nil
    end
    local ok, best = pcall(AL.BestUpgrades, AL, l)
    if not ok or type(best) ~= "table" then best = {} end
    if #best == 0 then
        -- An answer still loading for one of them isn't a no.
        for _, row in ipairs(Sniper.altRows or {}) do
            local ok2, res = pcall(AL.Upgrade, AL, row.key, l)
            if ok2 and type(res) == "table" and res.pending then return nil end
        end
    end
    local fit = false
    if #best > 0 then
        -- equipLoc: the kind counted per alt (SLOT_GROUP); size: how many
        -- of it this one takes (a two-hander: both hands).
        fit = { list = best, equipLoc = SLOT_GROUP[loc] or loc, invType = loc, size = SLOT_SIZE[loc] or 1,
            link = l, sure = link ~= nil or A.ListingLink(key) ~= nil }
    end
    Sniper.altFit[id] = fit
    return fit
end
Sniper.AltFit = altFitFor

-- How many of this kind are bought (or may have been) for an alt: kept
-- from earlier runs, bought this run, out now, or a purchase we never heard
-- back about whose cost is still held (it may yet go through - and its late
-- answer files it for that alt).
local function altTakenFor(altKey, loc)
    local n = (Sniper.altTaken[altKey] and Sniper.altTaken[altKey][loc]) or 0
    local out = {}
    for _, f in ipairs(Sniper.inflight) do
        local e = f.entry
        if e.alt == altKey and (e.altLoc or "") == loc then n = n + (e.altSize or 1) end
        if e.auctionID then out[e.auctionID] = true end
    end
    for id, m in pairs(Sniper.missed) do
        if m.held and m.alt == altKey and (m.altLoc or "") == loc and not out[id] then
            n = n + (m.altSize or 1)
        end
    end
    return n
end

--- The alt a find is bought for: the one it's the best upgrade for that
--- still has room for one of its kind. nil: none left.
local function pickAlt(fit)
    if not fit then return nil end
    local loc = fit.equipLoc or ""
    local size = fit.size or 1
    for _, b in ipairs(fit.list or {}) do
        if altTakenFor(b.key, loc) + size <= (TWO_SLOTS[loc] or 1) then return b end
    end
    return nil
end
Sniper.PickAlt = pickAlt

--- Purchases for alts kept from earlier runs, pruned: gone once that
--- alt's gear has been read since (or after CLAIM_LIFE). Sniper.altTaken
--- starts each run from what's left.
function Sniper.LoadClaims()
    wipe(Sniper.altTaken)
    local st = Sniper.State()
    if type(st.altClaims) ~= "table" then st.altClaims = {} end
    local t = serverNow()
    local AL = altsAPI()
    for alt, list in pairs(st.altClaims) do
        local readAt
        if AL and AL.Age then
            local ok, secs = pcall(AL.Age, AL, alt, "equip")
            if ok and type(secs) == "number" then readAt = t - secs end
        end
        if type(list) == "table" then
            for i = #list, 1, -1 do
                local c = list[i]
                if type(c) ~= "table" or type(c.at) ~= "number" or t - c.at > CLAIM_LIFE
                    or (readAt and readAt > c.at) then
                    table.remove(list, i)
                end
            end
        end
        if type(list) ~= "table" or #list == 0 then
            st.altClaims[alt] = nil
        else
            local taken = {}
            for _, c in ipairs(list) do
                local loc = c.loc or ""
                taken[loc] = (taken[loc] or 0) + (tonumber(c.n) or 1)
            end
            Sniper.altTaken[alt] = taken
        end
    end
end

--- A purchase went through: note it for its alt (Bags with alt groupings
--- files it in that alt's group when it arrives; without them the item's
--- tooltip names the alt) and count it against that alt's slot -
--- this run and the next ones (Sniper.LoadClaims).
local function claimAlt(entry)
    if not (entry and entry.alt) then return end
    local loc = entry.altLoc or ""
    local size = entry.altSize or 1
    local t = Sniper.altTaken[entry.alt] or {}
    Sniper.altTaken[entry.alt] = t
    t[loc] = (t[loc] or 0) + size
    local st = Sniper.State()
    st.altClaims = type(st.altClaims) == "table" and st.altClaims or {}
    local list = st.altClaims[entry.alt] or {}
    st.altClaims[entry.alt] = list
    list[#list + 1] = { loc = loc, n = size, at = serverNow() }
    -- Core's note while Bags sets it aside, else Auction's own (Buy.lua).
    local item = entry.link or (entry.key and entry.key.itemID)
    if A.NoteBoughtFor then
        pcall(A.NoteBoughtFor, item, entry.alt, "sniper", 1, entry.buyout)
    end
end

--- The one item a target names (its search, as an item name), or nil.
local function targetItemID(def)
    local s = def and def.search
    if type(s) ~= "string" or s == "" then return nil end
    local IX = F.ItemIndex
    if IX and IX.NameToID then
        local ok, id = pcall(IX.NameToID, IX, s)
        if ok and tonumber(id) then return tonumber(id) end
    end
    local get = F.API and F.API.GetItemInfo
    if get then
        local ok, _, link = pcall(get, s)
        local id = ok and type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then return id end
    end
    -- A name in the game's own language (Tibero 11-18, Spanish client:
    -- "Cuero ligero"): core's index knows English names only, and the
    -- client's item cache may not have it - so its EXACT tile never knew
    -- its item and only looked. Learned from the looks (Sniper.LearnName).
    local learned = Sniper.LearnedNames()
    local id = learned and tonumber(learned[norm(s)])
    if id then return id end
    return nil
end
Sniper.TargetItemID = targetItemID

--- LIVE BOARD (2.8.12, a CurseForge comment 11-21: skipped items kept
--- their tiles, closed again every GO / STOP): Auction » Sniper » "Live
--- board: hide skipped items" (on by default).
function Sniper.HideSkipped() return A.Get("sniper.board.hideSkipped", true) ~= false end

--- Is this board item hidden as skipped? Only a target's own tiles - a
--- SELL target's and your watched items' (the eye) always show. With no
--- `key`: an EXACT target's one item (nil when that isn't known).
local function skipHidden(def, key)
    if not (def and Sniper.HideSkipped()) or def.sell or def.watch then return false end
    if not key then
        if not def.exact or def.forAlts then return false end
        local id = tonumber(def.itemID) or targetItemID(def)
        if not id then return false end
        key = { itemID = id, itemLevel = 0, itemSuffix = tonumber(def.suffix) or 0, battlePetSpeciesID = 0 }
    end
    return skipped(key) == true
end
Sniper.SkipHidden = skipHidden   -- (tests)

--- Item names learned from the looks, in the game's language: lower-case
--- name -> itemID (saved for all your characters; nil without the DB).
function Sniper.LearnedNames()
    local ok, db = pcall(A.DB)
    if not (ok and type(db) == "table") then return nil end
    if type(db.sniperNameIDs) ~= "table" then db.sniperNameIDs = {} end
    return db.sniperNameIDs
end
--- A look answered an EXACT or SELL target with an item named exactly its
--- search (the name as this client shows it): its item is known from now
--- on - its tile is searched, it joins the combined look (Tibero 11-18).
function Sniper.LearnName(def, key)
    if not (def and (def.exact or def.sell) and key and key.itemID) or (key.itemSuffix or 0) ~= 0 then return false end
    if type(def.search) ~= "string" or def.search == "" then return false end
    local ok, info = pcall(A.KeyInfo, key)
    local name = ok and type(info) == "table" and info.name or nil
    if type(name) ~= "string" or norm(name) ~= norm(def.search) then return false end
    local learned = Sniper.LearnedNames()
    if not learned then return false end
    local k = norm(def.search)
    if learned[k] == key.itemID then return false end
    learned[k] = key.itemID
    return true
end

--- "Count what my alts already have": how many of the target's item your
--- included alts of this faction hold (bags, bank, keyring, worn), the
--- item ID and the oldest read counted - or nil when it can't be told (no
--- alt features, or the search doesn't name one item).
--- This character's copies of an item in the mail: what the mailbox held
--- at its last read, plus what the sniper bought since (bought items come
--- by mail).
function Sniper.InMail(itemID)
    local c = A.CharDB and A.CharDB()
    if type(c) ~= "table" or not itemID then return 0 end
    local n = (type(c.inbox) == "table" and tonumber(c.inbox[itemID])) or 0
    return n + ((type(c.incoming) == "table" and tonumber(c.incoming[itemID])) or 0)
end

function Sniper.AltStock(def)
    local AL = altsAPI()
    if not (AL and AL.Totals) then return nil end
    local id = targetItemID(def)
    if not id then return nil end
    -- You and your counted alts (bags, bank, keyring, worn), plus your mail
    -- (ibelox 11-13: restarting bought 200 more - the first 200 were in the
    -- mailbox, and your own weren't counted at all).
    local ok, n = pcall(AL.Totals, AL, id, { pool = "all" })
    if not ok or type(n) ~= "number" then return nil end
    n = n + Sniper.InMail(id)
    local oldest
    if n > 0 and AL.Who then
        local okW, w = pcall(AL.Who, AL, id)
        if okW and type(w) == "table" then oldest = w.oldest end
    end
    return n, id, oldest
end

--- " (oldest read 3d ago)" for the oldest read a count used, the age in
--- core's stale tint (red past "Mark alt info older than"); "" without one.
function Sniper.AgeNote(at)
    local AL = F.Alts
    if type(at) ~= "number" or type(AL) ~= "table" or not AL.Ago then return "" end
    local ok, ago = pcall(AL.Ago, AL, at, true)
    if not ok or type(ago) ~= "string" or ago == "" then return "" end
    local text = ago == "now" and "just now" or (ago .. " ago")
    if AL.AgeColor then
        local okC, _, _, _, hex = pcall(AL.AgeColor, AL, at)
        if okC and type(hex) == "string" then text = hex .. text .. "|r" end
    end
    return " (oldest read " .. text .. ")"
end

--- Is a target's HOW MANY counting your alts' stock? Only for one item
--- named in full with EXACT on: without it the sniper also buys other
--- items that share the words ("Bolt of Linen Cloth"), which the count of
--- the named item says nothing about.
local function countsAlts(def)
    return def.countAlts and def.exact and type(def.search) == "string" and def.search ~= ""
        and not def.forAlts and not byValue(def) and def.maxQty and def.maxQty > 0 and true or false
end
Sniper.CountsAlts = countsAlts

--- One line describing a target, for the list and the running panel.
--- A target in words. A saved search's own name (RENAME in the drawer,
--- Wrest 10-20) comes first; raw = true always gives the description.
function Sniper.Describe(t, raw)
    if not raw and type(t.label) == "string" and t.label ~= "" then return t.label end
    -- A SELL target names one item: "SELL Linen Cloth".
    if t.sell then return "SELL " .. tostring(t.search or "?") end
    local parts = {}
    if t.forAlts then parts[#parts + 1] = "Upgrades for my alts" end
    if t.search and t.search ~= "" then parts[#parts + 1] = "\"" .. t.search .. "\"" end
    if t.forAlts and not Sniper.IsGearPath(t.catPath) then
        parts[#parts + 1] = Sniper.CategoryName(Sniper.GEAR)
    elseif t.catPath then
        parts[#parts + 1] = Sniper.CategoryName(t.catPath)
    end
    local q = {}
    for qual = 0, 5 do
        if t.qualities and t.qualities[F_POOR + qual] then
            q[#q + 1] = (F.Media.qualityNames and F.Media.qualityNames[qual]) or tostring(qual)
        end
    end
    if #q > 0 and #q < 6 then parts[#parts + 1] = table.concat(q, "/") end
    if t.minLevel or t.maxLevel then
        parts[#parts + 1] = "lvl " .. (t.minLevel or 1) .. "-" .. (t.maxLevel or "any")
    end
    if #parts == 0 then parts[1] = "Everything" end
    return table.concat(parts, " \194\183 ")
end

------------------------------------------------------------- SELL targets

-- SELL (Parzival 11-14 / Walord): a target that posts instead of buying -
-- one item you carry (def.search, EXACT; def.itemID when known), the
-- lowest price you'll take for one (def.minPrice), and how many to post
-- (def.sellQty; blank: all you carry).
Sniper.SELL_STALE = 30      -- seconds: a find from an older reading is looked at again first
Sniper.SELL_RECHECK = 20    -- seconds: a waiting find's listings are searched again this often
Sniper.POST_TIMEOUT = 10    -- seconds without an answer before a post is let go

local bagCache = {}
--- How many of an item are in your bags (not the bank: only bags post).
--- Read at most once a second, and again when the bags change.
function Sniper.InBags(itemID)
    if not itemID then return 0 end
    local t = GetTime()
    local c = bagCache[itemID]
    if c and t - c.at < 1 then return c.n end
    local n = 0
    local P = A.Post
    if P and P.InBags then
        local ok, v = pcall(P.InBags, itemID)
        n = ok and tonumber(v) or 0
    else
        local ok, v = pcall(GetItemCount or function() return 0 end, itemID)
        n = ok and tonumber(v) or 0
    end
    bagCache[itemID] = { n = n, at = t }
    return n
end
A:On("BAG_UPDATE_DELAYED", function() wipe(bagCache) end)
Sniper.ForgetBags = function() wipe(bagCache) end   -- (tests)

--- The item a SELL target sells: its saved ID, else its name's.
function Sniper.SellItem(def)
    if not (def and def.sell) then return nil end
    return tonumber(def.itemID) or targetItemID(def)
end

--- How many a SELL target may still post: HOW MANY less what it posted
--- (blank: all you carry), and never more than your bags hold.
function Sniper.SellLeft(r)
    local d = r.def
    local held = Sniper.InBags(r.sellItem or Sniper.SellItem(d))
    local want = tonumber(d.sellQty)
    local left = (want and want > 0) and (want - (r.posted or 0)) or held
    return math.max(0, math.min(left, held))
end

--- The price a SELL find posts at: what UNDERCUT takes off (Auction »
--- Posting: an amount - 0 matches - or a percent) under the cheapest other
--- seller, never under your minimum.
function Sniper.SellPrice(def, lowest)
    local cut = A.Post and A.Post.CutOff and A.Post.CutOff(lowest, true)
        or math.max(0, tonumber(A.Get("post.undercut", 1)) or 1)
    return math.max(tonumber(def.minPrice) or 0, 1, math.floor(lowest - cut))
end

--- The deposit for posting `qty` of an item, at your posting duration
--- (the Market's measured rate); 0 when it can't be told.
function Sniper.DepositFor(itemID, qty)
    local M = A.Market
    if not (itemID and M and M.Deposit) then return 0 end
    local okU, unstack = pcall(M.Unstackable or function() return false end, itemID)
    unstack = okU and unstack or false
    local ok, d = pcall(M.Deposit, vendorPrice(itemID) or 0, unstack)
    return (ok and tonumber(d) or 0) * math.max(1, qty or 1)
end

------------------------------------------------------------------ Start / stop

local function now() return GetTime() end

--- An auction you bought already (Buy.lua remembers them, any window).
local function wonAuction(auctionID)
    return auctionID ~= nil and A.Buy and A.Buy.Won and A.Buy.Won(auctionID) or false
end

--- Every look's "already searched" mark for an item, whatever its key's
--- item level (2.8.12, Yugitoe 11-21: a stackable's purchase that failed
--- cleared only "itemID:0:0:0" - a look's key with another item level kept
--- its mark, so the same listings were never searched again that run).
local function forgetSeen(itemID)
    if not itemID then return end
    local prefix = tostring(itemID) .. ":"
    for id in pairs(Sniper.seen) do
        if type(id) == "string" and id:sub(1, #prefix) == prefix then Sniper.seen[id] = nil end
    end
end
Sniper.ForgetSeen = forgetSeen   -- (tests)

local function resetStats()
    Sniper.stats = { looks = {}, searches = {}, bought = 0, spent = 0, missed = 0, started = now(),
        bids = 0, confirmed = 0, errors = {}, timeouts = 0, waitSpins = 0, answer = 0, answers = 0,
        altSkipped = 0 }
end
resetStats()

local function push(list)
    list[#list + 1] = now()
    local cutoff = now() - RATE_WINDOW
    while list[1] and list[1] < cutoff do table.remove(list, 1) end
end

function Sniper:Rate(kind)
    local list = self.stats[kind] or {}
    local cutoff = now() - RATE_WINDOW
    local n = 0
    for _, t in ipairs(list) do if t >= cutoff then n = n + 1 end end
    return n / RATE_WINDOW
end

local wheel   -- the hidden button both wheel directions click while running

--- The sniper's stackable purchase still waiting for its price (not
--- confirmed: no gold moved) is called off, and the money and HOW MANY it
--- held for its target are free again. One already confirmed is with the
--- server: left alone, and counted when its answer comes. True when one
--- was called off. (STOP and Watch only - Wohee audit P1-2, 11-25/26.)
function Sniper.CancelUnconfirmed()
    local bp = A.Buy and A.Buy.pending
    if not (bp and bp.from == "Sniper" and not bp.confirmed) then return false end
    A.Buy:Cancel()
    local c = Sniper.commodity
    if c and c.itemID == bp.itemID then
        Sniper.commodity = nil
        local r = c.run
        if r then
            r.waitCost = math.max(0, (r.waitCost or 0) - (c.waitCost or c.cost or 0))
            r.waitQty = math.max(0, (r.waitQty or 0) - (c.qty or 0))
        end
    end
    return true
end

--- Is the sniper's stackable purchase confirmed and still with the server
--- (its "bought" or "failed" still to come)?
function Sniper.CommodityConfirmed()
    local c, bp = Sniper.commodity, A.Buy and A.Buy.pending
    return (c and bp and bp.from == "Sniper" and bp.confirmed and bp.itemID == c.itemID) and true or false
end

function Sniper:Start()
    if not A.IsOpen() then return false, "open the auction house first." end
    Sniper.runBought = {}
    Sniper.keepNoted = nil   -- the "keeping your gold" line, once a run
    Sniper.mismatchNoted = nil   -- "skipped: not in the category" lines, once an item a run
    Sniper.shopNoted = nil   -- "skipped: a vendor sells it for ..." lines, once an item a run
    local run, notes, warns = {}, {}, {}
    local altRows
    for _, t in ipairs(Sniper.State().targets) do
        if t.on ~= false and t.sell then
            -- SELL: one item you carry, with the lowest price you'll take.
            if (tonumber(t.minPrice) or 0) > 0 then
                local id = Sniper.SellItem(t)
                if not id then
                    notes[#notes + 1] = Sniper.Describe(t) .. " skipped - the game doesn't know that item yet: check its full name."
                elseif Sniper.InBags(id) < 1 then
                    notes[#notes + 1] = Sniper.Describe(t) .. " skipped - none in your bags."
                else
                    run[#run + 1] = { def = t, sell = true, sellItem = id, posted = 0,
                        spent = 0, bought = 0, waitCost = 0, waitQty = 0 }
                end
            end
        elseif t.on ~= false and t.countDown and tonumber(t.maxQty) and tonumber(t.maxQty) <= 0 then
            -- COUNT DOWN used up: 0 left is never "no limit" (Wohee 11-23).
            notes[#notes + 1] = Sniper.Describe(t) .. " skipped - COUNT DOWN has used up its HOW MANY (0 left). Set HOW MANY again to buy more."
        elseif t.on ~= false and ((t.maxPrice and t.maxPrice > 0) or byValue(t)) then
            local r = { def = t, spent = 0, bought = 0, waitCost = 0, waitQty = 0 }
            local note
            if t.forAlts then
                local ok, why = Sniper.AltsReady()
                if ok then
                    altRows = altRows or Sniper.AltRows()
                    if #altRows == 0 then
                        note = Sniper.Describe(t) .. " skipped - no alts to shop for. Include them under Core \194\187 Your characters."
                    end
                else
                    note = Sniper.Describe(t) .. " skipped - " .. (why == "off"
                        and "alt-aware features are off (Core \194\187 Your characters)."
                        or "it needs ForeverForge 2.0 (the core addon).")
                end
            elseif countsAlts(t) then
                -- Counted once, at GO.
                local have, _, oldest = Sniper.AltStock(t)
                if have then
                    r.have, r.haveAt = have, oldest
                    if have >= t.maxQty then
                        note = string.format("%s skipped - your alts already hold %d%s (you wanted %d).",
                            Sniper.Describe(t), have, Sniper.AgeNote(oldest), t.maxQty)
                    end
                elseif altsAPI() then
                    warns[#warns + 1] = string.format("%s: Count alts is off this run - the search must be one item's full name.",
                        Sniper.Describe(t))
                end
            elseif t.countAlts and not t.forAlts and not byValue(t) and t.maxQty and t.maxQty > 0 and altsAPI() then
                -- Ticked, but this target can't be counted: say so rather
                -- than let HOW MANY look as if it took your alts' stock off.
                warns[#warns + 1] = string.format("%s: Count alts is off this run - tick Exact (only that one item is counted).",
                    Sniper.Describe(t))
            end
            if note then notes[#notes + 1] = note else run[#run + 1] = r end
        elseif t.on ~= false and not t.sell then
            -- Switched on but no price to buy under (alexander100gris 11-15:
            -- a target left out of the run without a word).
            notes[#notes + 1] = Sniper.Describe(t) .. " skipped - it has no max price. Set one (or a price rule) and press GO again."
        end
    end
    -- Each target left out, kept in the error log's info lines too (core
    -- 2.8.0): "why didn't the sniper buy it?" can be answered later. The
    -- chat lines below stay - they answer your GO.
    for _, n in ipairs(notes) do A.ErrNote("Sniper GO: " .. n) end
    -- WATCH LIST: watched items are looked at too (never bought) - and GO
    -- with only watched items just watches.
    local watching = Sniper.RefreshWatchRuns(run)
    if #run == 0 and #watching == 0 then
        if #notes > 0 then
            for i = 1, #notes - 1 do A.Say(notes[i]) end
            return false, notes[#notes]
        end
        return false, "add a target with a max price first."
    end
    self:Stop(true)
    Sniper.watchRuns = watching
    self.run = run
    self.cursor = 0
    self.running = true
    self.altRows = altRows or {}
    wipe(self.queue); wipe(self.seen); wipe(self.owner); wipe(self.last)
    wipe(self.checking)
    -- Purchases from before STOP that may still be answered (Wohee audit
    -- P1-2, 11-26) carry over: each is counted for its own target when
    -- its answer comes, and holds its gold until then. Ones too old for
    -- any answer now are let go.
    local t0 = now()
    for i = #self.inflight, 1, -1 do
        if t0 - (self.inflight[i].at or 0) > INFLIGHT_TIMEOUT + HOLD_TIMEOUT then table.remove(self.inflight, i) end
    end
    for id, m in pairs(self.missed) do
        if not (m.held and t0 <= (m.holdUntil or 0)) then self.missed[id] = nil end
    end
    wipe(self.dead); wipe(self.fails)
    -- (2.8.12, Yugitoe 11-21: a PASSed stackable stayed passed until a
    -- /reload - every GO starts with nothing passed, as with the rest.)
    wipe(self.passed.auctions); wipe(self.passed.commodities); wipe(self.passed.at)
    wipe(self.recheckAt); wipe(self.heldNoted); wipe(self.heldLast); wipe(self.heldOnce)
    wipe(self.altFit); wipe(self.altSkipSeen)
    wipe(self.sellQueue); wipe(self.sellOwner)
    -- Tiles hidden with their X come back at every GO.
    wipe(self.boardHidden)
    wipe(self.urgentList)
    -- (A held or looping tile carries on: it works with GO off too.)
    self.posting = nil
    self.batchMisses = 0
    -- A fresh GO tries combined looks again (off only after failures).
    if self.batchRetry then self.batchOff, self.batchRetry = nil, nil end
    self.batchWaitSince = nil
    -- What earlier runs bought for each alt still counts (LoadClaims).
    Sniper.LoadClaims()
    own = nil
    for _, n in ipairs(notes) do A.Say(n) end
    for _, n in ipairs(warns) do A.Say(n) end
    -- (A confirmed stackable purchase, or one let go of whose late answer
    -- may still come, carries over too - P1-2 above.)
    if self.lateHold and now() > (self.lateHold.untilT or 0) then self.lateHold = nil end
    if not Sniper.CommodityConfirmed() then self.commodity = nil end
    self.browsing = nil
    self.staleBrowse = nil
    resetStats()
    A.Search:ResetStats()
    -- WATCH ONLY (Parzival 11-14): looks as usual, buys nothing - the
    -- wheel keeps scrolling, and the live board opens to watch on.
    self:BindWheel(not Sniper.WatchOnly())
    if Sniper.WatchOnly() and A.LiveBoard and A.LiveBoard.Toggle and not A.LiveBoard:IsShown() then
        pcall(A.LiveBoard.Toggle, A.LiveBoard, true)
    end
    A:Fire("SNIPER_CHANGED")
    return true
end

--- True while there's something to buy or a purchase is out (or one of
--- your SELL targets' posts).
function Sniper:Buying()
    -- Watch only: finds never hold up looking (nothing will buy them).
    if Sniper.WatchOnly() then return #self.inflight > 0 or self.commodity ~= nil or self.posting ~= nil end
    return #self.queue > 0 or #self.inflight > 0 or self.commodity ~= nil or self.posting ~= nil
end

--- WATCH ONLY (Parzival 11-14 / Walord): GO looks at your targets and
--- watched items as usual but never buys or posts - finds just light
--- their tiles on the live board. The wheel isn't taken. Per character.
Sniper.WATCH_FIND_LIFE = 20   -- seconds a find stays lit before it's looked at afresh
Sniper.FIND_LIFE = 30         -- seconds a find waits for the wheel before it's looked at afresh (round 9)
function Sniper.WatchOnly() return A.CharDB().sniperWatchOnly and true or false end
--- Does the sniper own the mouse wheel right now (GO on, not Watch only)?
--- Lists and boxes only give up their wheel while this is true.
function Sniper.WheelTaken()
    return (Sniper.running and not Sniper.WatchOnly()) and true or false
end
--- Ticked or unticked - also while GO runs (Parzival 11-17: it works the
--- same as STOP then GO, without them). Watch only lets the wheel go and
--- gives every muted list its wheel back; back to buying, the wheel is
--- taken again and the windows on screen muted. Purchases already sent are
--- never touched (their money is still held) - only a stackable one still
--- waiting for its price is called off; finds that only lit a tile
--- while watching are dropped and looked at afresh before anything buys
--- them, as a new GO would.
function Sniper.SetWatchOnly(on)
    on = on and true or false
    local was = Sniper.WatchOnly()
    A.CharDB().sniperWatchOnly = on
    if Sniper.running then
        -- Wohee audit (P1-2, 11-26): ticked while a stackable purchase
        -- waited for its price - that price could still confirm it. Called
        -- off as STOP does (not confirmed yet: nothing spent). A confirmed
        -- one is left to finish and is counted as usual.
        if on then Sniper.CancelUnconfirmed() end
        if was and not on then
            for i = #Sniper.queue, 1, -1 do
                local e = Sniper.queue[i]
                if e.keyId then Sniper.seen[e.keyId] = nil end
                table.remove(Sniper.queue, i)
            end
            for i = #Sniper.sellQueue, 1, -1 do
                local e = Sniper.sellQueue[i]
                if e.run then e.run.sellSeen = nil end
                table.remove(Sniper.sellQueue, i)
            end
        end
        Sniper:BindWheel(not on)
        if on and A.LiveBoard and A.LiveBoard.Toggle and A.LiveBoard.IsShown and not A.LiveBoard:IsShown() then
            pcall(A.LiveBoard.Toggle, A.LiveBoard, true)
        end
    elseif Sniper.UnmuteAll then
        -- (GO off: nothing should be muted - anything left gets its wheel.)
        Sniper.UnmuteAll()
    end
    A:Fire("SNIPER_CHANGED")
end

--- @param quiet  no summary line (closing the auction house, restarting)
function Sniper:Stop(quiet)
    local was = self.running
    if was then
        -- Kept for tuning: what the server did during the last run.
        local st = self.stats
        self.State().lastRun = {
            seconds = math.floor(now() - st.started), bought = st.bought, spent = st.spent, missed = st.missed,
            bids = st.bids, confirmed = st.confirmed, errors = F.CopyTable(st.errors), timeouts = st.timeouts,
            waitSpins = st.waitSpins, avgAnswer = st.answers > 0 and (st.answer / st.answers) or nil,
        }
        A:Fire("SNIPER_RUN_DONE", st)   -- (Usage.lua: lifetime counters)
    end
    self.running = false
    -- A look still out: its line says so (it said "waiting" for ever).
    local req = self.browsing and self.browsing.req
    if req and not req.took then req.took, req.how = now() - (req.sent or now()), "stopped" end
    self.browsing = nil
    self.staleBrowse = nil
    wipe(self.queue)
    wipe(self.checking)
    -- Wohee audit (sniper P1-2, 11-26): purchases already sent are NOT
    -- forgotten here. A bid (self.inflight) or a confirmed stackable
    -- purchase (self.commodity) can still go through after STOP; it used to
    -- be wiped, so its "bought" matched nothing - its gold, COUNT DOWN, the
    -- DE / vendor safety counts and "on its way by mail" went uncounted.
    -- They stay until the server answers (GO carries them over - Start).
    wipe(self.sellQueue)
    wipe(self.urgentList)
    -- (LOOP and a held right button carry on with GO off - Parzival 11-15.)
    -- Wohee audit (sniper P1-2, 11-25): a stackable purchase of the
    -- sniper's still waiting for its quote could be confirmed after STOP.
    -- Not confirmed yet = no gold moved: cancel it. (One already confirmed
    -- is with the server and can't be called back.)
    Sniper.CancelUnconfirmed()
    if self.commodity and not Sniper.CommodityConfirmed() then self.commodity = nil end
    if A.Browse.owner == "snipe" then A.Browse.owner = nil end
    self:BindWheel(false)
    if was and not quiet then
        A.Say(string.format("sniper stopped - bought %d for %s%s.", self.stats.bought, A.MoneyPlain(self.stats.spent),
            (self.stats.posted or 0) > 0 and (", posted " .. self.stats.posted) or ""))
    end
    A:Fire("SNIPER_CHANGED")
end

--- A running target's HOW MANY, or nil for no limit. COUNT DOWN (Wohee
--- 11-23) takes each confirmed purchase off the saved HOW MANY at once;
--- r.cd is what this run took off, added back here so the run still stops
--- at the number it started with - each purchase counts once (in
--- r.bought), never twice (r.bought and the lower HOW MANY).
local function qtyCap(r)
    local n = tonumber(r.def.maxQty)
    if not n then return nil end
    n = n + (r.cd or 0)
    return n > 0 and n or nil
end
Sniper.QtyCap = qtyCap   -- (the live board, tests)

--- What a target may still spend, and still buy, counting purchases that
--- are waiting on the server.
local function room(r)
    local d = r.def
    local money = d.spendCap and d.spendCap > 0
        and (d.spendCap - r.spent - r.waitCost - (r.held or 0)) or math.huge
    -- r.have: what your alts already hold, counted at GO ("count what my
    -- alts already have").
    local cap = qtyCap(r)
    local qty = cap and (cap - (r.have or 0) - r.bought - r.waitQty - (r.heldQty or 0)) or math.huge
    return money, qty
end

--- Done for good: its limit is reached by what was actually bought.
--- Money that is only waiting on the server doesn't count here - that
--- purchase may fail, and the target carries on.
local function finished(r)
    local d = r.def
    -- SELL: done once HOW MANY is posted, or your bags ran out after posting.
    if d.sell then
        local posted = r.posted or 0
        local want = tonumber(d.sellQty)
        if want and want > 0 and posted >= want then return true end
        return posted > 0 and Sniper.InBags(r.sellItem) < 1
    end
    if r.full then return true end
    if d.spendCap and d.spendCap > 0 and d.spendCap - r.spent < 1 then return true end
    local cap = qtyCap(r)
    if cap and (r.have or 0) + r.bought >= cap then return true end
    return false
end
Sniper.Finished = finished   -- (the Sniper tab's rows, tests)

--- Money came free for a target: the finds it skipped for lack of room
--- (only those) are searched again on the next look.
local function reseek(r)
    if not r.skipped then return end
    for id in pairs(r.skipped) do Sniper.seen[id] = nil end
    wipe(r.skipped)
end

--- Out of money for good (Equinox 11-19): one of this find (`unit`, the
--- price of ONE) would fit SPEND UP TO, but not what the target has left
--- after what it really bought. A find dearer than the whole of SPEND UP
--- TO (a 2g 40c bag for a 2g target that bought nothing) says nothing
--- about the target's money - that find is just skipped and the target
--- carries on (it used to end the run with "reached its money limit"). A
--- fixed-price target whose SPEND UP TO is under its own max price still
--- stops: nothing at its price could ever be bought (user, 10-03).
--- Only what was really bought counts: money waiting on the server or held
--- is never "spent" (callers check nothing is waiting first).
local function outOfMoney(r, unit)
    local d = r.def
    if not (d.spendCap and d.spendCap > 0 and unit and unit > 0) then return false end
    local left = d.spendCap - (r.spent or 0)
    if unit <= left then return false end
    if unit <= d.spendCap or (not byValue(d) and d.maxPrice and d.spendCap < d.maxPrice and (r.spent or 0) == 0) then
        r.full, r.fullLeft, r.fullNeed = true, left, unit
        return true
    end
    return false
end

--- A find that didn't fit what the target may still spend. With nothing
--- waiting on the server it never will: if the money it really spent is
--- what's in the way, the target is done (outOfMoney); a find that costs
--- more than SPEND UP TO itself is just left. Otherwise (money waiting on
--- the server) it is searched again when money comes free. `unit`: the
--- price of one (cost when not given).
local function skipForRoom(r, id, cost, unit)
    if r.waitCost == 0 and (r.held or 0) == 0 and (r.heldQty or 0) == 0 and r.waitQty == 0 then
        -- Only when nothing of this target's is queued: results come
        -- cheapest first, so cheaper finds may have just been queued.
        for _, e in ipairs(Sniper.queue) do
            if e.run == r then return end
        end
        local money = room(r)
        if cost > money then outOfMoney(r, unit or cost) end
        return
    end
    r.skipped = r.skipped or {}
    r.skipped[id] = true
end

--- Hold (or release) a purchase's cost against its target while we don't
--- know whether it went through.
local function hold(r, cost, qty, on)
    local sign = on and 1 or -1
    r.held = math.max(0, (r.held or 0) + sign * cost)
    r.heldQty = math.max(0, (r.heldQty or 0) + sign * qty)
    if not on then reseek(r) end
end

--- Which limit a finished target reached: "sell", "item" or "money".
local function limitOf(r)
    local d = r.def
    if d.sell then return "sell" end
    local cap = qtyCap(r)
    local items = cap and (r.have or 0) + r.bought >= cap
    return items and "item" or "money"
end

--- What a finished target did, in its own numbers (Equinox 11-19: the old
--- line named the target but gave the whole run's numbers, so "Regular
--- Bags reached its money limit. Bought 69 for 28s 70c" read as if the
--- bags had spent it). "Regular Bags: spent 2g of 2g (2 bought)".
function Sniper.DoneText(r)
    local d = r.def
    local name = Sniper.Describe(d)
    local why = limitOf(r)
    if why == "sell" then
        return string.format("%s: posted %d%s", name, r.posted or 0,
            (tonumber(d.sellQty) or 0) > 0 and (r.posted or 0) >= tonumber(d.sellQty) and "" or " (your bags are out of it)")
    end
    local bought = string.format("%d bought", r.bought or 0)
    if why == "item" then
        local alts = (r.have and r.have > 0) and string.format(" (+%d on alts)", r.have) or ""
        -- COUNT DOWN: the saved HOW MANY is used up (once, with this line).
        local saved = r.newDef or d
        local down = (r.cd or 0) > 0 and saved.countDown and tonumber(saved.maxQty) == 0
            and " - HOW MANY has counted down to 0: set it again to buy more" or ""
        return string.format("%s: bought %d of %d%s, for %s%s", name, r.bought or 0, qtyCap(r) or 0, alts,
            A.MoneyPlain(r.spent or 0), down)
    end
    if (r.spent or 0) == 0 and d.spendCap and d.maxPrice and d.spendCap < d.maxPrice and not byValue(d) then
        -- SPEND UP TO under the price of a single one: nothing could ever be
        -- bought, and "reached its money limit" read like the sniper broke
        -- (user, 10-03: 1c typed in the copper box).
        return string.format("%s can spend only %s, less than one costs at your max price (%s) - raise SPEND UP TO (or clear it for no limit)",
            name, A.MoneyPlain(d.spendCap), A.MoneyPlain(d.maxPrice))
    end
    local text = string.format("%s: spent %s of %s (%s)", name, A.MoneyPlain(r.spent or 0), A.MoneyPlain(d.spendCap or 0), bought)
    if r.full and r.fullNeed and r.fullLeft and r.fullLeft >= 1 then
        text = text .. string.format(" - the %s left won't buy the next one (%s)", A.MoneyPlain(r.fullLeft), A.MoneyPlain(math.floor(r.fullNeed + 0.5)))
    end
    return text
end

--- A target that reaches its item or money limit stops on its own, and
--- chat says so in its own numbers; the others carry on. The run ends when
--- EVERY target is done (Equinox 11-19: one target's limit ended the whole
--- run - and a find dearer than SPEND UP TO counted as that limit). Not
--- quiet (the user, 10-02: a target that stopped without a word looked
--- like it was still watching): the chat line, its row ("done") and its
--- live board tile ("finished") all say so. GO starts a fresh run.
--- Purchases go out one at a time, so this waits for the one in flight.
local function checkDone()
    if not Sniper.running or #Sniper.inflight > 0 or Sniper.commodity or Sniper.posting then return end
    local run = Sniper.run or {}
    if #run == 0 then return end
    local live, newly = 0, {}
    for _, r in ipairs(run) do
        if finished(r) then
            if not r.doneSaid then
                r.doneSaid = true
                newly[#newly + 1] = r
            end
        else
            live = live + 1
        end
    end
    if live > 0 then
        for _, r in ipairs(newly) do
            A.Say("sniper: " .. Sniper.DoneText(r) .. ". That target stops; the others carry on.")
        end
        if #newly > 0 then A:Fire("SNIPER_CHANGED") end
        return
    end
    -- Every target is done: the last ones' own lines, then the run's total.
    for _, r in ipairs(newly) do A.Say("sniper: " .. Sniper.DoneText(r) .. ".") end
    A.Say(string.format("sniper done - every target reached its limit. Bought %d for %s; press GO to start again.",
        Sniper.stats.bought, A.MoneyPlain(Sniper.stats.spent)))
    Sniper.PlaySound("done")
    Sniper:Stop(true)
end

------------------------------------------------------------------ Wheel

-- Both wheel directions click this button while GO is on. A binding counts
-- as a key press, which is what the server wants for every purchase.
local function wheelButton()
    if wheel then return wheel end
    wheel = CreateFrame("Button", "ForeverForgeAuctionSniperWheel", UIParent)
    wheel:SetSize(1, 1)
    wheel:RegisterForClicks("AnyDown")
    wheel:SetScript("OnClick", function() Sniper:Next() end)
    return wheel
end

-- A window that scrolls with the wheel takes the spin before the binding
-- sees it, so the chat windows (and their scroll bars) stop scrolling
-- while GO is on and get their wheel back at STOP.
local chatMuted = {}

-- The Posting pop-out's lists too (ROOKIE 10-17: with POSTING BESIDE open,
-- spinning over it scrolled the list instead of buying).
local function muteTree(frame)
    if not frame then return end
    if frame.IsMouseWheelEnabled and frame:IsMouseWheelEnabled() then
        frame:EnableMouseWheel(false)
        chatMuted[#chatMuted + 1] = frame
    end
    for _, child in ipairs({ frame:GetChildren() }) do muteTree(child) end
end

local function muteChatWheel(off)
    -- Watch only never mutes a wheel (Parzival 11-17): the wheel isn't bound.
    if off and Sniper.WatchOnly() then return end
    if off then
        for i = 1, (NUM_CHAT_WINDOWS or 10) do
            local cf = _G["ChatFrame" .. i]
            for _, f in ipairs({ cf, cf and cf.ScrollBar }) do
                if type(f) == "table" and f.IsMouseWheelEnabled and f:IsMouseWheelEnabled() then
                    f:EnableMouseWheel(false)
                    chatMuted[#chatMuted + 1] = f
                end
            end
        end
        local pop = A.SoldView and A.SoldView.pop
        if pop and pop:IsShown() then muteTree(pop) end
        -- The LIVE BOARD under the window (Parzival 11-14): never scrolls
        -- while the wheel buys.
        local board = A.LiveBoard and A.LiveBoard.frame
        if board and board:IsShown() then muteTree(board) end
        local hood = A.LiveBoard and A.LiveBoard.hoodWin
        if hood and hood:IsShown() then muteTree(hood) end
        -- The auction windows too (Silentknight 10-20: with the mouse
        -- resting on a list there, the wheel scrolled it and bought
        -- nothing). Ours and Blizzard's; the lists get it back at STOP.
        local W = A.Window and A.Window.frame
        if W and W:IsShown() then muteTree(W) end
        local B = _G.AuctionHouseFrame
        if B and B:IsShown() then muteTree(B) end
    else
        for _, f in ipairs(chatMuted) do f:EnableMouseWheel(true) end
        wipe(chatMuted)
    end
end

--- A window opened while GO is on (the LIVE BOARD): its wheel is muted
--- too, and given back at STOP with the rest.
-- (Watch only: never - the wheel scrolls as normal, Parzival 11-17.)
function Sniper.MuteWheelOn(frame)
    if frame and Sniper.WheelTaken() then muteTree(frame) end
end

--- Every muted window gets its wheel back (Watch only ticked, or GO off).
function Sniper.UnmuteAll()
    muteChatWheel(false)
end
--- How many frames are muted right now (tests, /ffah sniper).
function Sniper.MutedCount() return #chatMuted end

-- Side mouse buttons over the auction window (Papsie 11-13: bound "sniper
-- buy next" to Mouse Button 5 and only the wheel bought). The game only
-- runs a mouse-button key binding when the pointer is over the game world:
-- over a window the click goes to the window. So while GO is on, a press
-- on the auction windows of the mouse button (middle, 4 or 5, with the same
-- Shift / Ctrl / Alt) bound to "Post next / sniper buy next" buys, as the
-- binding would. Left and right clicks are never taken.
local SIDE = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }
Sniper.BINDING = "FOREVERFORGE_AUCTION_NEXT"

--- Is this mouse button (OnMouseDown's name) the one bound to buy next?
function Sniper.SideButtonBuys(button)
    local b = SIDE[button]
    if not b or type(GetBindingKey) ~= "function" then return false end
    local mods = ""
    if IsAltKeyDown and IsAltKeyDown() then mods = mods .. "ALT-" end
    if IsControlKeyDown and IsControlKeyDown() then mods = mods .. "CTRL-" end
    if IsShiftKeyDown and IsShiftKeyDown() then mods = mods .. "SHIFT-" end
    local key = mods .. b
    local k1, k2 = GetBindingKey(Sniper.BINDING)
    return key == k1 or key == k2
end

local sideHooked = setmetatable({}, { __mode = "k" })
local function onSideDown(_, button)
    if Sniper.running and Sniper.SideButtonBuys(button) then Sniper:Next() end
end
-- Only frames that already take clicks (buttons, rows, panels): on this
-- client a frame given a mouse-down script starts catching clicks itself,
-- so hooking the window's invisible layout frames too swallowed every
-- click and hover in the auction window after GO (Parzival 11-14). A click
-- on a frame that ignores the mouse lands on one under it, hooked here.
local function takesClicks(frame)
    if frame.IsMouseClickEnabled then
        local ok, on = pcall(frame.IsMouseClickEnabled, frame)
        return ok and on and true or false
    end
    if frame.IsMouseEnabled then
        local ok, on = pcall(frame.IsMouseEnabled, frame)
        return ok and on and true or false
    end
    return false
end
local function hookSideTree(frame)
    if type(frame) ~= "table" then return end
    if not sideHooked[frame] and frame.HookScript and takesClicks(frame) then
        sideHooked[frame] = true
        pcall(frame.HookScript, frame, "OnMouseDown", onSideDown)
    end
    if frame.GetChildren then
        for _, child in ipairs({ frame:GetChildren() }) do hookSideTree(child) end
    end
end
--- Hook every part of the open auction windows (again at each GO: lists
--- add rows as they grow). Each frame once.
function Sniper.HookSideButtons()
    local W = A.Window and A.Window.frame
    if W then hookSideTree(W) end
    local pop = A.SoldView and A.SoldView.pop
    if pop then hookSideTree(pop) end
    local board = A.LiveBoard and A.LiveBoard.frame
    if board then hookSideTree(board) end
    local B = _G.AuctionHouseFrame
    if B and B:IsShown() then hookSideTree(B) end
end

function Sniper:BindWheel(on)
    local owner = wheelButton()
    muteChatWheel(false)
    if on then
        muteChatWheel(true)
        pcall(Sniper.HookSideButtons)
    end
    if InCombatLockdown() then return end
    ClearOverrideBindings(owner)
    self.wheelBound = false
    if on then
        SetOverrideBindingClick(owner, true, "MOUSEWHEELUP", owner:GetName())
        SetOverrideBindingClick(owner, true, "MOUSEWHEELDOWN", owner:GetName())
        self.wheelBound = true
    end
end

------------------------------------------------------------------ Looking

-- The server's "ready", with the way out when it sticks (Query.lua).
local function ready() return A.ThrottleReady() end
local function readyToBuy() return A.ThrottleReady(false, BUY_STUCK) end

--- The Market tab is on screen (Parzival 11-13 / Walord): the sniper stops
--- LOOKING so the Market's searches get the server. It doesn't stop - what
--- it already found can still be bought (the wheel buys as before), and
--- it looks again the moment you leave the tab.
function Sniper.PausedForMarket()
    local MT = A.MarketTab
    if not (MT and MT.OnScreen) then return false end
    local ok, on = pcall(MT.OnScreen)
    return ok and on == true
end

--- Send the next look, round the targets that still have room.
-- SPEED and GIVE WAY (user_m7uims 11-12: with the sniper running,
-- Auctionator's shopping lists lagged and posting in Blizzard's window
-- said "you're going too fast"). The server answers one message at a time
-- for everyone on your account, so every look the sniper sends is one the
-- other window waits behind.
--   Speed (sniper.speed, 25-100%): below 100 the sniper rests between
--     looks - at 50%, as long as a look takes.
--   Give way (sniper.giveWay, on): another addon's search or anyone's
--     posting pauses the looking for a few seconds (buying carries on).
Sniper.GIVE_WAY = 3
Sniper.LOOK_TIME = 0.3        -- a look's answer time until one is measured
function Sniper.Speed()
    local v = tonumber(A.Get("sniper.speed", 100)) or 100
    return math.max(25, math.min(100, v))
end
--- Seconds to rest after a look before the next (0 at full speed).
function Sniper.LookRest()
    local pct = Sniper.Speed()
    if pct >= 100 then return 0 end
    return (Sniper.lookTime or Sniper.LOOK_TIME) * (100 / pct - 1)
end
--- Is someone else using the auction house right now?
-- Never stalled by it (windowshaker1 11-13): another addon that searches
-- non-stop (a shopping list on repeat) still leaves the sniper a look
-- every GIVE_WAY_MAX seconds.
Sniper.GIVE_WAY_MAX = 2
function Sniper.GivingWay()
    if A.Get("sniper.giveWay", true) == false then return false end
    local t = A.Browse and A.Browse.otherAt
    if not (t ~= nil and now() - t < Sniper.GIVE_WAY) then
        Sniper.wayStart = nil
        return false
    end
    Sniper.wayStart = Sniper.wayStart or now()
    if now() - Sniper.wayStart > Sniper.GIVE_WAY * 2
        and now() - (Sniper.lookDone or 0) >= Sniper.GIVE_WAY_MAX then
        return false   -- giving way for a while now: one look anyway
    end
    return true
end

-- BATCH LOOKS (Parzival 11-14 / Walord): every EXACT target that names one
-- known item is looked at in ONE message (C_AuctionHouse.SearchForItemKeys -
-- a list of items, answered like a browse: one row per item with its lowest
-- price and how many). The round goes: all the exact ones, then each word
-- search on its own, then all the exact ones again. Fewer looks per round,
-- so each target is seen more often. A single exact target is looked at
-- the old way (nothing to put together).
-- Back to one target a look for the rest of the session (said once in
-- chat and in /ffah sniper) when the client hasn't got it, it errors, or
-- two batch looks in a row get no answer. Auction » Sniper can turn it off.
Sniper.BATCH_MIN = 2
-- Parzival 11-14 (test.7): a combined look is answered more slowly, and
-- sent back to back - or pushed past the "busy" override - it was dropped
-- or answered late, which switched batch looks off. So it waits for the
-- server's real "ready" (a single look takes its turn when that's too
-- long coming), gets BATCH_TIMEOUT for its answer, needs BATCH_MISSES
-- failures in a row to be switched off, and comes back by itself after
-- BATCH_RETRY seconds - and at every GO.
Sniper.BATCH_MISSES = 3
Sniper.BATCH_TIMEOUT = 3
Sniper.BATCH_BUSY_MAX = 3
Sniper.BATCH_RETRY = 300
Sniper.batchMisses = 0

--- Are batch looks on? true, or false and why.
function Sniper.BatchOn()
    if A.Get("sniper.batch", true) == false then return false, "turned off under Auction \194\187 Sniper" end
    if Sniper.batchOff then return false, Sniper.batchOff end
    if not (AH and type(AH.SearchForItemKeys) == "function") then return false, "this game client can't" end
    return true
end

--- Batch looks off for this session, said once.
--- `retry`: a failure (no answer, refused) - tried again after a rest and
--- at the next GO; without it (the client hasn't got it) it stays off.
local function batchOff(why, retry)
    if Sniper.batchOff then return end
    Sniper.batchOff = why
    Sniper.batchOffAt, Sniper.batchRetry = now(), retry and true or false
    A.Say("the sniper looks at your exact targets one at a time for now (" .. why .. ")"
        .. (retry and " - it tries the combined look again in 5 minutes, and at every GO." or ". It works as before, just a little slower with many targets."))
    A:Fire("SNIPER_CHANGED")
end
Sniper.BatchOff = batchOff

--- A failed combined look: counted; BATCH_MISSES in a row switch it off.
local function batchMiss(why)
    Sniper.batchMisses = (Sniper.batchMisses or 0) + 1
    if Sniper.batchMisses >= Sniper.BATCH_MISSES then batchOff(why, true) end
end
Sniper.BatchMiss = batchMiss   -- (tests)

--- The item key a batch look asks about for a target, or nil when it
--- can't go in one: EXACT, one item the game knows, no random suffixes,
--- not "Upgrades for my alts". The key a look already returned for that
--- item is used when there is one (its exact item level), else the game's
--- own MakeItemKey, else a plain key.
local function batchKey(def)
    if not (def and def.exact and type(def.search) == "string" and def.search ~= "") or def.forAlts then return nil end
    local id = tonumber(def.itemID) or targetItemID(def)
    if not id then return nil end
    if A.HasSuffixes and A.HasSuffixes(id) then return nil end
    -- Gear: the same item is listed at several item levels (a key each),
    -- so it keeps its own look, which finds them all.
    local instant = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
    if instant then
        local ok, _, _, _, equipLoc = pcall(instant, id)
        if ok and type(equipLoc) == "string" and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" then return nil end
    end
    local known = Sniper.knownKeys[id]
    if known then return known end
    if AH and type(AH.MakeItemKey) == "function" then
        local ok, k = pcall(AH.MakeItemKey, id)
        if ok and type(k) == "table" and k.itemID then return k end
    end
    return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
end
Sniper.BatchKey = batchKey

--- SKIP LIST (2.8.12): an EXACT target whose one item is on the skip list
--- can never buy, and with skipped items hidden on the live board
--- (Sniper.HideSkipped) its look would feed nothing - so none is sent.
--- (With them shown, its tile still gets its readings.)
-- Unticked while GO runs (Wildclaws 11-23): paused - its own looks stop, so
-- the others get its share of the server's searches; tick it again and they
-- carry on. (A target unticked before GO isn't in the run at all.)
-- Wohee audit (sniper P1-1, 11-26): the tick that counts is the one on the
-- target's row in your list NOW. A target saved again while GO runs is a
-- new copy in the list (r.listDef, Sniper.ReplaceDef) - unticking it left
-- the run's old copy ticked, so its finds still bought and posted. Every
-- buy, post and look asks this.
function Sniper.TargetOff(r)
    if not r or r.watch then return false end
    local d = r.listDef or r.newDef or r.def
    return (type(d) == "table" and d.on == false) or false
end
local function lookless(r)
    if Sniper.TargetOff(r) then return true end
    return r and not r.watch and skipHidden(r.def) or false
end
Sniper.Lookless = lookless   -- (tests)

--- The targets this round's batch look takes ({ run, key, itemID }), or
--- an empty list (fewer than two, or batch looks are off). Watched items
--- that are one exact item ride along (WATCH LIST below).
-- (An idea, Parzival 11-14, not done: resolve word-search targets into
-- item keys at GO so they could join the combined look too. Left out - a
-- new item matching the words, listed after GO, would never be seen.)
local function batchable()
    local list = {}
    -- Off after failures: tried again after a rest, said once.
    if Sniper.batchOff and Sniper.batchRetry and Sniper.running
        and now() - (Sniper.batchOffAt or 0) >= Sniper.BATCH_RETRY then
        Sniper.batchOff, Sniper.batchMisses = nil, 0
        A.Say("the sniper tries the combined look for your exact targets again.")
    end
    if A.Get("sniper.batch", true) == false or Sniper.batchOff then return list end
    for _, r in ipairs(Sniper.run or {}) do
        if not finished(r) and not lookless(r) then
            local key = batchKey(r.def)
            if key then list[#list + 1] = { run = r, key = key, itemID = key.itemID } end
        end
    end
    for _, w in ipairs(Sniper.watchRuns or {}) do
        local key = batchKey(w.def)
        if key then list[#list + 1] = { run = w, key = key, itemID = key.itemID } end
    end
    if #list < Sniper.BATCH_MIN then return {} end
    if not (AH and type(AH.SearchForItemKeys) == "function") then
        batchOff("this game client can't look at several items at once")
        return {}
    end
    return list
end

--- One round's looks, in order: the batch look first (when there is one),
--- then each target that isn't in it, then ONE watched item that isn't
--- (a different one each round) - so watching never holds a buy look up
--- by more than one look a round.
local function lookSlots()
    local slots, inBatch = {}, {}
    local batch = batchable()
    if #batch > 0 then
        slots[1] = { batch = batch }
        for _, e in ipairs(batch) do inBatch[e.run] = true end
    end
    for _, r in ipairs(Sniper.run or {}) do
        if not finished(r) and not inBatch[r] and not lookless(r) then slots[#slots + 1] = { run = r } end
    end
    local loose = {}
    for _, w in ipairs(Sniper.watchRuns or {}) do
        if not inBatch[w] then loose[#loose + 1] = w end
    end
    if #loose > 0 then
        slots[#slots + 1] = { run = loose[(Sniper.watchTurn or 0) % #loose + 1], watch = true }
    end
    return slots
end
Sniper.LookSlots = lookSlots   -- (tests)

-- UNDER THE HOOD (Parzival 11-14 / Walord): the sniper's last messages to
-- the server - looks, combined looks and item searches - with how long
-- each took to answer. Newest first, this session only.
Sniper.REQ_MAX = 1000   -- (Parzival 11-20: was 200; the window draws only the lines in view)
Sniper.reqLog = {}
Sniper.reqSeq = 0
-- The time of day to the millisecond (GetTimePreciseSec / debugprofilestop
-- from one reading of the clock); just to the second without either.
local clockBase, clockFine
local function clockNow()
    if clockFine == nil then
        if type(GetTimePreciseSec) == "function" then
            clockFine = function() return GetTimePreciseSec() end
        elseif type(debugprofilestop) == "function" then
            clockFine = function() return debugprofilestop() / 1000 end
        else
            clockFine = false
        end
        if clockFine then clockBase = time() - clockFine() end
    end
    if clockFine then return clockBase + clockFine(), true end
    return time(), false
end
--- "13:45:02.123" (or "13:45:02" without a fine clock).
function Sniper.ClockText(at, fine)
    if not at then return "" end
    local secs = math.floor(at)
    local ok, text = pcall(date, "%H:%M:%S", secs)
    -- A client whose date() won't format: the clock worked out here.
    if not (ok and type(text) == "string" and text:match("^%d%d:%d%d:%d%d$")) then
        local t = secs % 86400
        text = string.format("%02d:%02d:%02d", math.floor(t / 3600), math.floor(t / 60) % 60, t % 60)
    end
    if fine then text = text .. string.format(".%03d", math.floor((at - secs) * 1000)) end
    return text
end
Sniper.ClockNow = clockNow

--- A line in UNDER THE HOOD. The sniper's own (its looks and searches,
--- answered by its own code) are marked `sniper`; `from` is who sent it.
-- Bumped on every change to the log: UNDER THE HOOD redraws the moment a
-- line is added or answered (Parzival 11-17: on a fixed 0.25 s tick the
-- lines came in at a stutter while their times were steady).
Sniper.reqVersion = 0
local function touchLog() Sniper.reqVersion = (Sniper.reqVersion or 0) + 1 end
Sniper.TouchLog = touchLog
local function noteRequest(kind, what, id, from)
    touchLog()
    Sniper.reqSeq = Sniper.reqSeq + 1
    local clock, fine = clockNow()
    local e = { kind = kind, what = what, id = id, sent = now(), seq = Sniper.reqSeq, clock = clock, fine = fine,
        from = from, sniper = true }
    table.insert(Sniper.reqLog, 1, e)
    for i = #Sniper.reqLog, Sniper.REQ_MAX + 1, -1 do Sniper.reqLog[i] = nil end
    -- A look goes out right after its line: the message's own hook (EVERY
    -- MESSAGE below) finds the line here instead of adding a second one.
    if type(kind) == "string" and (kind:sub(1, 4) == "look" or kind == "combined look") then Sniper.hoodPending = e end
    return e
end
local function answerRequest(e, how)
    if e and not e.took then
        e.took = now() - e.sent
        e.how = how
        touchLog()
    end
end
local function isSearch(e)
    return type(e.kind) == "string" and e.kind:sub(1, 6) == "search"
end
--- A search's answer: EVERY search of that item still waiting - "search
--- (asked)" and "search (loop)" too (Parzival 11-15: only plain "search"
--- matched, so a right-click's search said "waiting" for ever while its
--- price list filled in). One given up on that answers after all: "late".
-- (Parzival round 10: a tile search waiting behind the server's lock had
-- its line answered by the search before it - then, when it went out,
-- UNDER THE HOOD logged it again, untagged. A line whose own search is
-- still in the queue waits for it.)
local function stillQueued(id)
    local S = A.Search
    for _, q in ipairs(S.queue or {}) do
        if q.key and q.key.itemID == id and not (S.Deferred and S:Deferred(q)) then return true end
    end
    return false
end
local function answerSearch(id)
    local t = now()
    local queued
    for _, e in ipairs(Sniper.reqLog) do
        if e.id == id and isSearch(e) then
            if not e.took then
                local waits = false
                if e.sniper and not e.bound then
                    if queued == nil then queued = stillQueued(id) end
                    waits = queued
                end
                if not waits then answerRequest(e) end
            elseif e.how == "no answer" and t - (e.sent or t) < 60 then
                e.took, e.how = t - e.sent, "late"
                touchLog()
            end
        end
    end
end
Sniper.AnswerSearch = answerSearch   -- (tests)

--- A logged search with nothing of that item queued or out any more, for
--- SEARCH_GIVE_UP seconds: "no answer" - never "waiting" for ever.
Sniper.SEARCH_GIVE_UP = 10
local function sweepSearchLog()
    local t = now()
    local busy = {}
    for _, q in ipairs(A.Search.queue or {}) do
        -- (A search put off until GO stops doesn't keep a line waiting.)
        if q.key and q.key.itemID and not (A.Search.Deferred and A.Search:Deferred(q)) then busy[q.key.itemID] = true end
    end
    for _, f in ipairs(A.Search.inflight or {}) do
        local k = f.entry and f.entry.key
        if k and k.itemID then busy[k.itemID] = true end
    end
    for _, e in ipairs(Sniper.reqLog) do
        if not e.took and isSearch(e) and t - (e.sent or t) >= Sniper.SEARCH_GIVE_UP and not busy[e.id] then
            answerRequest(e, "no answer")
        elseif not e.took and e.wait and not e.sniper
            and t - (e.sent or t) >= (Sniper.HOOD_WAITS[e.wait] or Sniper.SEARCH_GIVE_UP) then
            answerRequest(e, "no answer")
        end
    end
end
Sniper.SweepSearchLog = sweepSearchLog   -- (tests)
--- The sniper's item search, logged.
local function requestSearch(key, urgent, why)
    noteRequest(why and ("search (" .. why .. ")") or "search", itemName(key) or ("item " .. tostring(key.itemID)), key.itemID, "Sniper")
    A.Search:Request(key, "buy", urgent, nil, "Sniper")
end
Sniper.NoteRequest = noteRequest   -- (tests)

--- HELD BACK (2.8.12, Yugitoe 11-21: a LOOP's searches were answered with
--- listings under the max price, yet nothing was offered and nothing said
--- why - until a /reload): a search's listings that would have been a find
--- but weren't - or a find let go before the wheel bought it - get a line
--- saying why ("HELD BACK  Silk Cloth - you PASSed it at 50c ..."). One
--- line per item and reason, again after HELD_NOTE_GAP seconds at most, so
--- a LOOP can't flood the log.
--- 2.8.13 (Parzival 11-22: UNDER THE HOOD lists only messages to the
--- server): the line goes in the sniper's LOG (Sniper.Note, kind "held"),
--- not UNDER THE HOOD.
--- 2.8.13 (Yugitoe, a CurseForge user 11-22): the newest reason per item
--- is kept for the live board's hover too (Sniper.heldLast; a find of the
--- item clears it) - every time, the LOG line only as above. `once`: a
--- reason a look gave (not a search's answer): its LOG line once an item a
--- run - a look over "Everything" can hold back dozens of items each time.
Sniper.HELD_NOTE_GAP = 10
Sniper.heldNoted = {}   -- itemID -> { why, at }
Sniper.heldLast = {}    -- itemID -> { why, at }: the newest, for the tile's hover
Sniper.heldOnce = {}    -- itemID .. why -> true: `once` lines this run
function Sniper.NoteHeld(itemID, why, key, once)
    if not (itemID and why) then return nil end
    local t = now()
    Sniper.heldLast[itemID] = { why = why, at = t }
    if once then
        local k = tostring(itemID) .. "|" .. why
        if Sniper.heldOnce[k] then return nil end
        Sniper.heldOnce[k] = true
    end
    local last = Sniper.heldNoted[itemID]
    if last and last.why == why and t - last.at < Sniper.HELD_NOTE_GAP then return nil end
    -- (Vendor safety's "sell one to a vendor" is in the LOG already, once -
    -- Sniper.NoteVendorHold, Lulweeb 11-19 - not again every 10 s.)
    if Sniper.VENDOR_HOLD_WHY and why == "vendor safety: " .. tostring(Sniper.VENDOR_HOLD_WHY.check) then return nil end
    Sniper.heldNoted[itemID] = { why = why, at = t }
    local name = itemName(key or { itemID = itemID }) or ("item " .. tostring(itemID))
    Sniper.Note("held", name, nil, nil, why)
    return Sniper.Log()[1]
end

--- UNDER THE HOOD's CLEAR (Parzival 11-15): the log starts again. A look
--- or search still out just isn't listed when it answers.
function Sniper.ClearRequestLog()
    wipe(Sniper.reqLog)
    touchLog()
end

-- EVERY MESSAGE (Parzival round 8: "log ALL auction house calls"): UNDER
-- THE HOOD lists every message sent to the auction house - the sniper's,
-- the live board's, the Market tab's, Posting's, Browse's, My auctions',
-- the full scan's, purchases and posts - and another addon's or
-- Blizzard's own window's ("other"). A secure hook after each call
-- (hooksecurefunc: nothing of Blizzard's is replaced or tainted) notes one
-- line: the time, what it was, who sent it (A.From, Query.lua) and, when
-- its answer comes, how long that took. A line the sniper noted already
-- (its looks and searches, "(asked)" / "(loop)") is only marked sent.
-- Cheap: one small table per message, 1000 kept (Sniper.REQ_MAX); the window reads the list
-- only while it is open.
local function keyItem(a)
    if type(a) == "table" then return a.itemID end
    return tonumber(a)
end
local function keyName(a)
    local k = type(a) == "table" and a or { itemID = tonumber(a) }
    return itemName(k) or ("item " .. tostring(k.itemID))
end
local function many(n, what) return tostring(n or 1) .. " " .. what end
Sniper.HOOD_CALLS = {
    SendBrowseQuery = { kind = "browse", browse = true, wait = "browse",
        what = function(q)
            local s = type(q) == "table" and q.searchString
            return (type(s) == "string" and s ~= "") and ('"' .. s .. '"') or "a category"
        end },
    SearchForItemKeys = { kind = "browse", browse = true, wait = "browse",
        what = function(keys) return many(type(keys) == "table" and #keys or 0, "items") end },
    SearchForFavorites = { kind = "favorites", browse = true, wait = "browse", what = function() return "your favorites" end },
    RequestMoreBrowseResults = { kind = "more results", wait = "more", what = function() return "the next page" end },
    SendSearchQuery = { kind = "search", search = true, what = keyName },
    RefreshItemSearchResults = { kind = "search", search = true, what = keyName },
    RefreshCommoditySearchResults = { kind = "search", search = true, what = keyName },
    SendSellSearchQuery = { kind = "search", search = true, what = keyName },
    RequestMoreItemSearchResults = { kind = "search (more)", search = true, what = keyName },
    RequestMoreCommoditySearchResults = { kind = "search (more)", search = true, what = keyName },
    PlaceBid = { kind = "buy", wait = "bid",
        what = function(id, amount) return A.MoneyPlain(tonumber(amount) or 0) .. " (auction " .. tostring(id) .. ")" end },
    StartCommoditiesPurchase = { kind = "buy (quote)", wait = "quote", what = function(id, qty) return many(qty, keyName(id)) end },
    ConfirmCommoditiesPurchase = { kind = "buy (confirm)", wait = "confirm", what = function(id, qty) return many(qty, keyName(id)) end },
    CancelCommoditiesPurchase = { kind = "buy (cancel)", what = function() return "the purchase waiting" end },
    PostItem = { kind = "post", wait = "post", what = function(_, _, qty) return many(qty, "item(s)") end },
    PostCommodity = { kind = "post", wait = "post", what = function(_, _, qty) return many(qty, "item(s)") end },
    ConfirmPostItem = { kind = "post (confirm)", wait = "post", what = function(_, _, qty) return many(qty, "item(s)") end },
    ConfirmPostCommodity = { kind = "post (confirm)", wait = "post", what = function(_, _, qty) return many(qty, "item(s)") end },
    CancelAuction = { kind = "cancel", wait = "cancel", what = function(id) return "auction " .. tostring(id) end },
    QueryOwnedAuctions = { kind = "my auctions", wait = "owned", what = function() return "your listings" end },
    QueryBids = { kind = "bids", wait = "bids", what = function() return "your bids" end },
    ReplicateItems = { kind = "full scan", wait = "scan", what = function() return "every auction" end },
    SetFavoriteItem = { kind = "favorite", what = function(key, on) return (on and "star " or "unstar ") .. keyName(key) end },
}
-- The events that answer them (the oldest line still waiting of that kind;
-- a second word: how it went when it isn't plain "answered").
Sniper.HOOD_ANSWERS = {
    AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = { "browse" },
    AUCTION_HOUSE_BROWSE_RESULTS_ADDED = { "more" },
    AUCTION_HOUSE_BROWSE_FAILURE = { "browse", "refused" },
    AUCTION_HOUSE_PURCHASE_COMPLETED = { "bid" },
    COMMODITY_PRICE_UPDATED = { "quote" },
    COMMODITY_PRICE_UNAVAILABLE = { "quote", "no price" },
    COMMODITY_PURCHASE_SUCCEEDED = { "confirm" },
    COMMODITY_PURCHASE_FAILED = { "confirm", "failed" },
    AUCTION_HOUSE_AUCTION_CREATED = { "post" },
    AUCTION_HOUSE_POST_ERROR = { "post", "error" },
    AUCTION_HOUSE_POST_WARNING = { "post", "asks" },
    AUCTION_CANCELED = { "cancel" },
    OWNED_AUCTIONS_UPDATED = { "owned" },
    BIDS_UPDATED = { "bids" },
    REPLICATE_ITEM_LIST_UPDATE = { "scan" },
}
Sniper.HOOD_WAITS = { scan = 150 }   -- seconds before "no answer" (else SEARCH_GIVE_UP)

--- Is this call stack (from `level` up) this addon's own code? False when
--- the game can't say (no debugstack). The hooks below read it from just
--- above themselves, so only the caller's frames are looked at.
function Sniper.OurCaller(level)
    if type(debugstack) ~= "function" then return false end
    local ok, st = pcall(debugstack, (level or 2) + 1, 10, 0)
    if not (ok and type(st) == "string") then return false end
    return st:find("ForeverForge_Auction", 1, true) ~= nil
end
Sniper.hookOurs = false   -- set by the hook around each HoodCall

--- A message any window sent (the hooks below call this).
function Sniper.HoodCall(fn, ...)
    local spec = Sniper.HOOD_CALLS[fn]
    if not spec then return end
    local from = A.hoodFrom
    if not from and (fn == "ConfirmCommoditiesPurchase" or fn == "CancelCommoditiesPurchase") then
        -- (Confirmed from an event, not a click: the purchase says whose.)
        local p = A.Buy and A.Buy.pending
        from = p and p.from
    end
    -- Nobody named it: ours (a call site that forgot A.From - "unlogged/
    -- ours", Parzival 11-17) or another addon's / Blizzard's ("other").
    if not from then from = Sniper.hookOurs and "unlogged/ours" or "other" end
    local t = now()
    -- How long the server's lock stood open before this message (Query.lua):
    -- a slow step with the lock idle is ours being late; with it busy,
    -- something else had the server.
    -- (idleBy: "event" - the server's ready event - or "poll", our ticker
    -- seeing it open: the hood marks that one "~", 2.8.13.)
    local idle, idleBy
    if (spec.browse or spec.search) and A.LockIdle then idle, idleBy = A.LockIdle(t) end
    if idle == nil then idleBy = nil end
    -- The lock never said "ready" and this one was let through anyway
    -- (Query.lua's stuck-lock rule - Parzival 11-20: one +2.03 s step in a
    -- loop): the line says "lock stuck 1.2s" - how long it waited (2.8.13).
    local stuck = ((spec.browse or spec.search) and A.lastForcedAt ~= nil and A.lastForcedAt == t) or nil
    local stuckFor = stuck and A.lastForcedWait or nil
    if (spec.browse or spec.search) and A.LockSent then A.LockSent(t) end
    if spec.browse then
        local p = Sniper.hoodPending
        Sniper.hoodPending = nil
        if p and p.sent == t and not p.bound then
            p.bound, p.from, p.idle, p.stuck = true, p.from or from, idle, stuck
            p.idleBy, p.stuckFor = idleBy, stuckFor
            touchLog()
            return
        end
    elseif spec.search then
        local id = keyItem((...))
        for _, e in ipairs(Sniper.reqLog) do
            -- The sniper's (or a tile's) line for this search, noted when
            -- it was asked for: now it went out. (A cached answer the queue
            -- passed on this moment doesn't count as its answer.)
            local cachedNow = e.took and e.how == nil and math.abs(e.sent + e.took - t) < 0.001
            if e.sniper and not e.bound and e.id == id and isSearch(e) and (not e.took or cachedNow)
                and (e.from == nil or e.from == from) then
                local clock, fine = clockNow()
                e.bound, e.from, e.sent, e.clock, e.fine = true, from, t, clock, fine
                e.took, e.how, e.idle, e.stuck = nil, nil, idle, stuck
                e.idleBy, e.stuckFor = idleBy, stuckFor
                touchLog()
                return
            end
        end
    end
    local id = spec.search and keyItem((...)) or nil
    local okW, what = pcall(spec.what, ...)
    local e = noteRequest(spec.kind, okW and what or "?", id, from)
    e.sniper, e.wait, e.idle, e.stuck = nil, spec.wait, idle, stuck
    e.idleBy, e.stuckFor = idleBy, stuckFor
    if Sniper.hoodPending == e then Sniper.hoodPending = nil end
    -- Nothing answers it: just sent.
    if not spec.wait and not spec.search then e.took, e.how = 0, "sent" end
end

--- An answer to a message of this kind: the oldest line still waiting.
function Sniper.HoodAnswer(wait, how)
    for i = #Sniper.reqLog, 1, -1 do
        local e = Sniper.reqLog[i]
        if e.wait == wait and not e.took and not e.sniper then
            answerRequest(e, how)
            return e
        end
    end
end

local hoodHooked = {}
-- Others that want to hear about a call (one hook per call, never two):
-- Mail.lua notes every post as it goes out (zen__zo 11-15: the SOLD list
-- didn't know which item a quick sale was). Sniper.OnHoodCall(fn, cb):
-- cb(...) gets the call's own arguments, after the call.
Sniper.hoodListen = {}
function Sniper.OnHoodCall(fn, cb)
    if type(fn) ~= "string" or type(cb) ~= "function" then return end
    local l = Sniper.hoodListen[fn] or {}
    Sniper.hoodListen[fn] = l
    l[#l + 1] = cb
end

--- Hook every message the client has (at load, and when the auction house
--- opens, in case some weren't there yet).
-- SERVER CALLS ONLY (Parzival 11-19): the hood is there to show what goes to
-- the server and counts against its limit, so only calls that send a
-- request are hooked - an ALLOWLIST, so a new client-only function can't
-- sneak in. Besides HOOD_CALLS above (all server messages), from the
-- Forever C_AuctionHouse documentation (wow-ui-source, forever branch):
--   CloseAuctionHouse              tells the server the window closed
--   RequestOwnedAuctionBidderInfo  asks the server who bid on your auction
--   CancelSell                     UNCERTAIN (may only clear the pending
--                                  sale on the client) - kept in, to be safe
-- and, for a function the documentation doesn't have yet, any name that
-- starts with a sending verb (HOOD_SERVER_VERBS; a capital after the verb,
-- so "Cancel" can't catch a "Cancelled..." read). Left out on purpose -
-- answered by the client from what it already has: Get*, Has*, Is*, Can*,
-- Calculate*Deposit, Make*/GetItemKeyFromItem, FavoritesAreAvailable,
-- SupportsCopperValues, ShouldAutoPopulatePrice, GetQuoteDurationRemaining,
-- GetAuctionItemSubClasses, IsThrottledMessageSystemReady, and
-- GetItemKeyInfo (a missing item key's info is fetched in the background;
-- that isn't an auction message and doesn't count against the limit).
-- These are listed as "unlogged/other" with their name. Nothing here is
-- sent or changed; it only notes the call.
Sniper.HOOD_SERVER = { CloseAuctionHouse = true, RequestOwnedAuctionBidderInfo = true, CancelSell = true }
Sniper.HOOD_SERVER_VERBS = { "^Send%u", "^Search%u", "^Refresh%u", "^Place%u", "^Confirm%u", "^Start%u",
    "^Cancel%u", "^Post%u", "^Request%u", "^Query%u", "^Replicate%u" }
--- Does this C_AuctionHouse call send a request to the server?
function Sniper.IsHoodServer(fn)
    if type(fn) ~= "string" then return false end
    if Sniper.HOOD_CALLS[fn] or Sniper.HOOD_SERVER[fn] then return true end
    for _, p in ipairs(Sniper.HOOD_SERVER_VERBS) do
        if fn:find(p) then return true end
    end
    return false
end
--- A call the client answers on its own (not logged).
function Sniper.IsHoodRead(fn) return not Sniper.IsHoodServer(fn) end

--- A call to one of those (the catch-all hooks call this).
function Sniper.HoodOther(fn)
    local from = A.hoodFrom
    if not from then from = Sniper.hookOurs and "unlogged/ours" or "other" end
    -- The same call again within a second: counted on its line, not a
    -- line each (a read the list above doesn't know can't flood the log).
    local last = Sniper.reqLog[1]
    local t = now()
    if last and last.kind == "unlogged/other" and last.fn == fn and last.from == from and t - (last.sent or 0) < 1 then
        last.n = (last.n or 1) + 1
        last.what = tostring(fn) .. "() x" .. last.n
        touchLog()
        return last
    end
    local e = noteRequest("unlogged/other", tostring(fn) .. "()", nil, from)
    e.sniper, e.took, e.how, e.fn = nil, 0, "sent", fn
    if Sniper.hoodPending == e then Sniper.hoodPending = nil end
    return e
end

function Sniper.HookHood()
    if not (hooksecurefunc and AH) then return end
    -- (Only looked for when nobody named the sender: no stack read for
    -- our own tagged calls.)
    local function around(fn, note, ...)
        Sniper.hookOurs = (A.hoodFrom == nil) and Sniper.OurCaller(3) or false
        pcall(note, fn, ...)
        Sniper.hookOurs = false
    end
    for fn, f in pairs(AH) do
        if type(f) == "function" and not hoodHooked[fn] and not Sniper.HOOD_CALLS[fn] and Sniper.IsHoodServer(fn) then
            hoodHooked[fn] = true
            hooksecurefunc(AH, fn, function(...) around(fn, Sniper.HoodOther, ...) end)
        end
    end
    for fn in pairs(Sniper.HOOD_CALLS) do
        if not hoodHooked[fn] and type(AH[fn]) == "function" then
            hoodHooked[fn] = true
            hooksecurefunc(AH, fn, function(...)
                around(fn, Sniper.HoodCall, ...)
                local l = Sniper.hoodListen[fn]
                if l then
                    for _, cb in ipairs(l) do
                        local ok, err = pcall(cb, ...)
                        if not ok then A.ReportError(err, "auction call " .. fn) end
                    end
                end
            end)
        end
    end
end
Sniper.HookHood()
A:On("OPENED", function() Sniper.HookHood() end)

-- Answers: an item's listings (any window's search) and the events above.
local hoodEvents = CreateFrame("Frame")
do
    local list = { "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED",
        "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED", "AUCTION_HOUSE_SHOW_ERROR",
        "ITEM_KEY_ITEM_INFO_RECEIVED" }
    for ev in pairs(Sniper.HOOD_ANSWERS) do list[#list + 1] = ev end
    table.sort(list)
    F.RegisterEvents(hoodEvents, unpack(list))
end
hoodEvents:SetScript("OnEvent", function(_, event, a)
    if event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
        if type(a) == "table" and a.itemID then answerSearch(a.itemID) end
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
        if a then answerSearch(a) end
    elseif event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
        -- The game fetched an item's details from the server (an item the
        -- client didn't know yet). Listed while GO or a LOOP runs - one
        -- line a second at most, with a count - to see whether those
        -- fetches come between the looks (Parzival 11-17).
        if Sniper.running or #Sniper.loops > 0 or Sniper.holdLook then
            local last = Sniper.reqLog[1]
            local t = now()
            if last and last.kind == "item info" and t - (last.sent or 0) < 1 then
                last.n = (last.n or 1) + 1
                last.what = "fetched x" .. last.n
                touchLog()
            else
                local e = noteRequest("item info", "fetched", tonumber(a), "game")
                e.sniper, e.took, e.how, e.n = nil, 0, "event", 1
            end
        end
    elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
        -- (Whichever purchase or post is waiting.)
        for _, w in ipairs({ "bid", "confirm", "quote", "post", "cancel" }) do
            if Sniper.HoodAnswer(w, "error") then break end
        end
    else
        local x = Sniper.HOOD_ANSWERS[event]
        if x then Sniper.HoodAnswer(x[1], x[2]) end
    end
end)

--- How a round of looks is made up, for the board's title line and
--- /ffah sniper (Parzival 11-14 / Walord: what slows the sniper down):
--- items in the combined look (0: none), single looks, batch looks on, why
--- not. From this run, or - GO off - from your targets and watch list.
function Sniper.RoundInfo()
    local defs, watched = {}, {}
    if Sniper.running then
        for _, r in ipairs(Sniper.run or {}) do if not finished(r) then defs[#defs + 1] = r.def end end
        for _, w in ipairs(Sniper.watchRuns or {}) do watched[#watched + 1] = w.def end
    else
        for _, t in ipairs(Sniper.State().targets) do
            if t.on ~= false and ((t.maxPrice and t.maxPrice > 0) or byValue(t) or (t.sell and (tonumber(t.minPrice) or 0) > 0)) then
                defs[#defs + 1] = t
            end
        end
        for _, e in ipairs(Sniper.WatchList and Sniper.WatchList() or {}) do watched[#watched + 1] = Sniper.WatchDef(e) end
        for _, t in ipairs(Sniper.OffTargets and Sniper.OffTargets() or {}) do watched[#watched + 1] = t end
    end
    local on, why = Sniper.BatchOn()
    local exact, single, wExact, wSingle = 0, 0, 0, 0
    for _, d in ipairs(defs) do if on and batchKey(d) then exact = exact + 1 else single = single + 1 end end
    for _, d in ipairs(watched) do if on and batchKey(d) then wExact = wExact + 1 else wSingle = wSingle + 1 end end
    local n = exact + wExact
    if not on or n < Sniper.BATCH_MIN then
        return 0, exact + single + ((wExact + wSingle) > 0 and 1 or 0), on, why
    end
    return n, single + (wSingle > 0 and 1 or 0), on, why
end

--- "per cycle: 1 look for 4 exact items + 2 single looks" (Parzival 11-14).
function Sniper.RoundText()
    local n, singles, on = Sniper.RoundInfo()
    local function looks(k) return k .. " look" .. (k == 1 and "" or "s") end
    if not on then return "batch looks off: " .. looks(singles) .. " per cycle" end
    if n > 0 then
        return string.format("per cycle: 1 look for %d exact items + %d single look%s", n, singles, singles == 1 and "" or "s")
    end
    return "per cycle: " .. looks(singles) .. (singles == 1 and "" or ", one each")
end

--- LOOK AGAIN NOW (Parzival 11-14; round 7, 11-15): a tile's right-click.
---   - One item (an EXACT, SELL or watched item's tile): ONE search of its
---     listings through the usual search queue - the price list, the
---     lowest price and how many are listed all come from it, so no look
---     goes with it (Sniper.SearchTile).
---   - A broad tile (word search, "Everything"): its look - first in the
---     sniper's next looks while GO runs, else one look of its own
---     (Sniper.LookTile).
--- Both work with GO off (the auction house open). However often it's
--- asked, one waits at a time. Returns true (and why it may wait), or
--- false and why not.
Sniper.urgentList = {}   -- looks asked for (right-click), in order, one per target

local function runFor(def)
    for _, x in ipairs(Sniper.run or {}) do
        -- (newDef: the target saved again while GO runs - Sniper.ReplaceDef.)
        if x.def == def or (def and x.newDef == def) then return x end
    end
    for _, x in ipairs(Sniper.watchRuns or {}) do
        if x.def == def then return x end
    end
end

--- Why the sniper isn't looking right now, or nil (an asked-for look waits
--- for these like any other).
function Sniper.NotLookingWhy()
    if not Sniper.running then return "press GO first - the sniper only looks while it runs." end
    local h = Sniper.ActiveTile and Sniper.ActiveTile()
    if h and h.loop then return "a tile is on LOOP - the sniper's usual looks wait until you switch it off." end
    if Sniper.PausedForMarket() then return "the sniper doesn't look while the Market tab is open - it looks the moment you leave it." end
    if #Sniper.inflight > 0 or Sniper.commodity or Sniper.posting then return "it looks right after the purchase that's out." end
    if #Sniper.queue > 0 and not Sniper.WatchOnly() then
        return "a find is waiting for your wheel - it looks again once that's bought (or after " .. Sniper.FIND_LIFE .. " s)."
    end
    if Sniper.GivingWay() then return "giving way to another window for a moment - it looks right after." end
    return nil
end

Sniper.SEARCH_STUCK = 3   -- seconds before an unanswered search no longer counts as "already asked"
Sniper.urgentWhy = setmetatable({}, { __mode = "k" })   -- run -> "asked" / "loop" (UNDER THE HOOD)
-- A tile's own search (round 7): one at a time, the next only after the
-- last one's answer (or TILE_WAIT without one). The sniper's buy searches
-- always go first.
-- Round 10 (Parzival's measurements, 11-15): looks, batch looks, item
-- searches and refreshes all wait on the same client lock
-- (IsThrottledMessageSystemReady, open again ~0.69-0.74 s after each
-- message); searches sent at "answered + lock open" ran 81 a minute with
-- nothing dropped and no slowdown after 20 in a row. So the next tile
-- search goes the moment the last one is answered AND the lock is open -
-- the looks' pace (~80 a minute; it was ~57 with a 1 s gap after each
-- answer). TILE_GAP (after the answer) is 0. A dropped message
-- (AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED) slows them down a while:
-- TILE_SLOW_GAP after each answer for TILE_SLOW_FOR seconds.
Sniper.TILE_WAIT = 5
Sniper.TILE_GAP = 0
Sniper.TILE_SLOW_GAP = 1
Sniper.TILE_SLOW_FOR = 10
-- A right-click on the item whose tile search was answered this long ago
-- or less goes in line (tileAsk) for the server's lock, not on top of the
-- answer (a refresh's answer can be the game's own copy, at once, with the
-- server's still on its way - round 10).
Sniper.TILE_ECHO = 1
--- The gap after a tile search's answer before the next: 0, or
--- TILE_SLOW_GAP for TILE_SLOW_FOR s after a dropped message.
function Sniper.TileGap()
    local d = A.lastDrop
    if d and now() - d < Sniper.TILE_SLOW_FOR then return Sniper.TILE_SLOW_GAP end
    return Sniper.TILE_GAP
end
--- Is the server's lock open for a tile's next message? (Shut for the
--- stuck-lock wait or more - the client's stuck "not ready" - the queue
--- pushes one through, Query.lua's A.ThrottleReady: then a tile search may
--- go too. That wait is 1.2 s, 2 s or 4 s since 2.8.13 - Query.lua's
--- back-off; LOCK_STUCK is only the fallback.)
Sniper.LOCK_STUCK = 2
local function lockOpen()
    if A.ThrottleReady(true) then return true end
    local wait = A.ThrottleStuckWait and A.ThrottleStuckWait() or Sniper.LOCK_STUCK
    return A.ThrottleWait() >= wait
end
Sniper.LockOpen = lockOpen   -- (tests)
-- A tile's search still in the queue (not sent) is waited on while buying
-- holds it, else this long at most - then it's given up and asked again
-- (round 9: nothing waits for ever).
Sniper.TILE_HELD_MAX = 15
Sniper.tileSearch = nil   -- { itemID, key, req, at }: the tile search waited on
Sniper.boardLook = nil    -- { def, req, at }: a broad tile's own look (GO off)
-- Round 8 (Parzival): a LOOP and a held right button are kept apart, so a
-- right-click (click or hold) on another tile takes over for a moment and
-- the loop carries on after it - the loop stays on.
Sniper.holdLook = nil     -- { def, watch, key }: the right button held on a tile
Sniper.loopLook = nil     -- the first LOOP (Sniper.loops[1]) - older code and tests
-- LOOP on several tiles (Parzival round 10): served in turn, one search (or
-- look) each - Sniper.loopTurn is whose turn is next. A right-click and a
-- held right button go first (a hold has the server to itself while
-- held); the loops share what's left, equally.
Sniper.loops = {}         -- { { def, watch, key, loop = true }, ... }
Sniper.loopTurn = 1
Sniper.tileAsk = {}       -- right-clicks waiting for the tile search out: { def, key, why }
Sniper.tileDoneKey = nil  -- the item whose tile search ended last (at tileDone)

--- Every LOOP, in order. (Sniper.loopLook set to nil from outside - older
--- code, tests - means every loop off; set to another entry: that one.)
local function loops()
    local L = Sniper.loops
    local first = Sniper.loopLook
    if first == nil then
        if #L > 0 then wipe(L) end
    elseif L[1] ~= first then
        local found = false
        for _, l in ipairs(L) do if l == first then found = true break end end
        if not found then wipe(L) L[1] = first end
    end
    return L
end
Sniper.Loops = loops
--- After the list changed: loopLook is its first, the turn stays in range.
local function syncLoops()
    Sniper.loopLook = Sniper.loops[1]
    if Sniper.loopTurn > #Sniper.loops or Sniper.loopTurn < 1 then Sniper.loopTurn = 1 end
end
--- The next loop's turn.
function Sniper.NextLoop()
    local n = #loops()
    local t = Sniper.loopTurn or 1
    if n == 0 or t < 1 or t >= n then Sniper.loopTurn = 1 else Sniper.loopTurn = t + 1 end
end

local function oneItem(def)
    return def and (def.exact or def.sell or def.watch) and true or false
end

--- The item a tile's search asks about, or nil (a broad tile with no item
--- read yet, or an item the game doesn't know yet).
-- Tibero / Parzival 11-18: ANY tile that shows one item - a word search's
-- tiles too ("wool cloth": Wool Cloth and Bolt of Woolen Cloth, a tile
-- each) - is searched like an EXACT or watched item's tile: right-click,
-- hold and LOOP are searches of that item, each tile on its own. (A word
-- search's tile only looked again, so its open price list never updated
-- while it looped.) Only a broad tile with no item yet still gets a look.
local function tileKey(def, key)
    if key and key.itemID then return key end
    if not oneItem(def) then return nil end
    local k = batchKey(def)
    if k then return k end
    local id
    if def.watch then
        id = tonumber(def.itemID)
    elseif def.sell and Sniper.SellItem then
        id = Sniper.SellItem(def)
    end
    if not id then return nil end
    local suffix = tonumber(def.suffix) or 0
    return (suffix == 0 and Sniper.knownKeys[id])
        or { itemID = id, itemLevel = 0, itemSuffix = suffix, battlePetSpeciesID = 0 }
end
Sniper.TileItemKey = tileKey

local function sameItem(a, b)
    return a and b and a.itemID == b.itemID and (a.itemSuffix or 0) == (b.itemSuffix or 0)
end

--- Is this loop (or held button) this tile's? A word search's tiles are one
--- each by their item (Parzival 11-18: looping one never loops its
--- neighbour); a target's one tile by the target. No item given: any of
--- the target's.
local function loopIs(l, def, key)
    if not l or l.def ~= def then return false end
    if oneItem(def) or not (key and key.itemID) or not (l.key and l.key.itemID) then return true end
    return sameItem(l.key, key) and true or false
end

--- Is a queued search put off (Search.defer: My auctions' undercut checks
--- and Browse's stat ranges while GO runs)? It doesn't go out until GO
--- stops, so it never counts as "on its way" for anyone else.
local function deferred(q)
    local S = A.Search
    return (S and S.Deferred and S:Deferred(q)) and true or false
end

--- Waiting in the search queue (not sent yet) - and going to be sent.
-- (Parzival round 9: an undercut check My auctions queued after a post, a
-- sale or a purchase - OWNED_AUCTIONS_UPDATED - waits while GO runs; a
-- looping tile of that item took it for its own search and waited on it
-- for good: no tile search, and in tile mode no look either, until STOP.)
local function searchQueued(key)
    for _, q in ipairs(A.Search.queue or {}) do
        if sameItem(q.key, key) and not deferred(q) then return true end
    end
    return false
end
Sniper.SearchQueued = searchQueued   -- (tests)

--- Is a search of this item queued or out - anyone's: the sniper's, the
--- Market tab's, Posting's - and not lost (SEARCH_STUCK)? Its answer
--- serves the tile too.
local function searchPending(key)
    if searchQueued(key) then return true end
    local t = now()
    for _, f in ipairs(A.Search.inflight or {}) do
        if f.entry and sameItem(f.entry.key, key) and t - (f.sent or t) < Sniper.SEARCH_STUCK then return true end
    end
    return false
end
Sniper.SearchPending = searchPending

--- BUYING FIRST (Parzival round 9): a find waiting for your wheel, the
--- sniper's purchase or post out, any window's purchase out, or a search
--- for buying out? Then no tile search or look is sent - or newly queued -
--- until it's bought or has failed; then they carry on.
function Sniper.HoldForBuy()
    if A.BuyingNow and A.BuyingNow() then return true end
    return (A.PurchaseChain and A.PurchaseChain()) and true or false
end

local function tileWaitWhy()
    if Sniper.HoldForBuy() or (A.Search.hold and A.Search.hold()) then
        return "it goes out once the find waiting for your wheel is bought (or the purchase out is done)."
    end
    return nil
end

--- A LOOP's own item? (Its next search comes by itself.) Returns its
--- place in the loops, or nil.
local function loopOf(key)
    for i, l in ipairs(loops()) do
        local lk = tileKey(l.def, l.key)
        if lk ~= nil and sameItem(lk, key) then return i end
    end
    return nil
end
local function loopItem(key)
    return loopOf(key) ~= nil
end

--- A right-click that goes after the tile search out (or just answered):
--- one in line per item; none for the LOOP's own item.
local function askAfter(def, key, why)
    if loopItem(key) then return end
    for _, x in ipairs(Sniper.tileAsk) do
        if sameItem(x.key, key) then return end
    end
    Sniper.tileAsk[#Sniper.tileAsk + 1] = { def = def, key = key, why = why }
end

--- One item's tile: one search of its listings (the usual queue, kind
--- "board": after the sniper's buy searches). Asked again while its answer
--- is on the way, still one; a search of it already queued or out (the
--- sniper's, the Market tab's) answers it instead.
-- Round 10 (Parzival, rapid right-clicks): clicked again after its search
-- went out, ONE more goes after the answer (TilePump, when the lock opens) -
-- never one on top of another; a click on the LOOP's own item is the
-- loop's next search. `pumped`: TilePump's own call (the line's turn).
function Sniper.SearchTile(def, key, why, pumped)
    if not A.IsOpen() then return false, "open the auction house first." end
    key = tileKey(def, key)
    if not key then return false, "the game hasn't loaded that item yet - try again in a moment." end
    why = why or "asked"
    Sniper.ladderWant[A.KeyId(key)] = true
    Sniper.ladderWant[key.itemID] = true
    local t = now()
    local ts = Sniper.tileSearch
    local click = not pumped and why ~= "loop"
    if click then
        -- (Several loops: the clicked one's turn comes next - still no
        -- search on top of the loop's.)
        local li = loopOf(key)
        if li then
            Sniper.loopTurn = li
            return true, tileWaitWhy()
        end
    end
    -- (One that's had no answer for SEARCH_STUCK seconds doesn't count: a
    -- lost search never blocks the next right-click - round 6.)
    if ts and sameItem(ts.key, key) and t - ts.at < Sniper.SEARCH_STUCK then
        -- (Still in the queue, or the same moment it went: that search
        -- answers this click too.)
        if click and t > (ts.since or ts.at) and not searchQueued(key) then ts.again = { def = def, key = key, why = why } end
        return true, tileWaitWhy()
    end
    -- Its answer came a moment ago (a refresh's answer can come at once -
    -- the game's own copy - while the server's is still on its way): the
    -- next one waits in line for the server's lock (TilePump), not on top
    -- of it.
    if click and Sniper.tileDone and t - Sniper.tileDone < Sniper.TILE_ECHO
        and Sniper.tileDoneKey and sameItem(Sniper.tileDoneKey, key) then
        askAfter(def, key, why)
        return true, tileWaitWhy()
    end
    -- Buying first (round 9): nothing is sent or queued now. A right-click
    -- waits in line (tileAsk) and goes once the purchase is done; a held or
    -- looping tile's next search comes by itself then (TilePump).
    if Sniper.HoldForBuy() then
        -- (A LOOP's own item needs no place in line: the loop goes on by
        -- itself. A held button's does - it may be let go before then.)
        if not loopItem(key) then
            local dup = false
            for _, x in ipairs(Sniper.tileAsk) do
                if sameItem(x.key, key) then dup = true break end
            end
            if not dup then Sniper.tileAsk[#Sniper.tileAsk + 1] = { def = def, key = key, why = why } end
        end
        return true, tileWaitWhy()
    end
    -- Another tile's search is out (a LOOP's, say): this one goes right
    -- after its answer - one tile search out at a time, never two sent on
    -- top of each other (round 8). Asked again meanwhile: still one.
    if ts and t - ts.at < Sniper.SEARCH_STUCK then
        for _, x in ipairs(Sniper.tileAsk) do
            if sameItem(x.key, key) then return true, tileWaitWhy() end
        end
        Sniper.tileAsk[#Sniper.tileAsk + 1] = { def = def, key = key, why = why }
        return true, tileWaitWhy()
    end
    -- GO on: the answer is the sniper's own search for a target of this
    -- item - its finds are queued as always (round 8).
    Sniper.AdoptSearch(key)
    if searchPending(key) then
        Sniper.tileSearch = { itemID = key.itemID, key = key, at = t, since = t }
        return true, tileWaitWhy()
    end
    local req = noteRequest("search (" .. why .. ")", itemName(key) or ("item " .. tostring(key.itemID)), key.itemID, "Live board")
    Sniper.tileSearch = { itemID = key.itemID, key = key, req = req, at = t, since = t }
    A.Search:Request(key, "board", nil, nil, "Live board")
    return true, tileWaitWhy()
end

--- A search of a target's item that isn't the sniper's own - a live board
--- tile's (right-click, hold, LOOP) or the Market tab's - answers for the
--- sniper too while GO runs (Parzival round 8: "the item search answer is
--- used as the sniper's own item search"). Only EXACT and SELL targets of
--- that one item. Nothing new about buying: the answer goes through the
--- very same ITEM_RESULTS / COMMODITY_RESULTS handling as the sniper's own
--- search - Sniper.Matches (name, category, filters), MaxFor, SELLS, the
--- skip list, HOW MANY / spend limits, MIN STACK, LEAVE, DE and vendor
--- safety, other addons' filters - into the same queue, cheapest first,
--- bought only by your wheel notch (tryBuy: Keep gold, the server's ready).
--- SELL targets: the same sell checks (sellFind). Watch only: never.
--- Returns true when a target took it.
-- 2.8.13 (Yugitoe on Discord, a CurseForge user 11-22: "the live board
-- shows listings BELOW my max price and the sniper never offers them"):
-- EVERY target that buys the item takes it - a word search's, a category's,
-- "Everything", under vendor / DE value, Buy: Usual, Buy: Next - not only
-- an EXACT target's (Sniper.Covers: what its own look would have searched).
-- A broad tile's answers lit the tile and fed nothing, and while it loops
-- the sniper's usual looks wait - so nothing at all found what it showed.
-- Which target judges the answer is settled when it comes (Sniper.PickOwner).
function Sniper.AdoptSearch(key)
    if not (Sniper.running and type(key) == "table" and key.itemID) or Sniper.WatchOnly() then return false end
    local id = A.KeyId(key)
    local took = false
    for _, r in ipairs(Sniper.run or {}) do
        local d = r.def
        if not finished(r) and not r.watch then
            if d.sell then
                if Sniper.SellItem(d) == key.itemID and Sniper.SellLeft(r) >= 1 then
                    Sniper.sellOwner[id] = Sniper.sellOwner[id] or r
                    Sniper.sellOwner[key.itemID] = Sniper.sellOwner[key.itemID] or r
                    r.sellKey = r.sellKey or key
                    took = true
                end
            elseif Sniper.Covers(r, key) then
                Sniper.owner[id] = Sniper.owner[id] or r
                took = true
            elseif oneItem(d) and Sniper.TargetItem(d) == key.itemID then
                if Sniper.ExactName(d, key) then
                    -- Its name, not its category / rarity / level: the LOG
                    -- says why, once a run, as for a look (SKIPPED).
                    Sniper.NoteMismatch(d, key, nil)
                end
            end
        end
    end
    return took
end

--- A broad tile's look of its own, with GO off (one at a time; its answer
--- goes on the board only - never a find).
function Sniper.LookTile(def, why)
    if not A.IsOpen() then return false, "open the auction house first." end
    if Sniper.running then return false, "the sniper is looking - press GO again." end
    if Sniper.boardLook then return true end
    -- A look slows a purchase on its way (Parzival 11-14): not meanwhile.
    if A.PurchaseChain() then return false, "a purchase is on its way to the server - right-click again in a moment." end
    local B = A.Browse
    if B.pending and B.owner ~= "boardlook" and now() - (B.sentAt or 0) < Sniper.SEARCH_STUCK then
        return false, "the auction house is still answering another search - try again in a moment."
    end
    Sniper.boardLook = { def = def, at = now(), req = noteRequest("look (" .. (why or "asked") .. ")", Sniper.Describe(def), nil, "Live board") }
    B:Send(queryFor(def), false, "boardlook")
    return true
end

function Sniper.LookAgain(def, watch, key, lookOnly, why)
    why = why or "asked"
    if not lookOnly and tileKey(def, key) then return Sniper.SearchTile(def, key, why) end
    if not Sniper.running then return Sniper.LookTile(def, why) end
    local r = runFor(def)
    if not r then return false, "that one isn't part of this run." end
    if not r.watch and finished(r) then return false, "that target is finished." end
    local queued = false
    for _, x in ipairs(Sniper.urgentList) do if x == r then queued = true break end end
    if not queued then
        Sniper.urgentList[#Sniper.urgentList + 1] = r
        Sniper.urgentWhy[r] = why
    end
    return true, Sniper.NotLookingWhy()
end

--- A held right button (Parzival 11-14): that tile is asked about again
--- and again until it's let go (Sniper.TilePump: each after the last
--- answer). nil lets go.
function Sniper.HoldLook(def, watch, key)
    if not def then
        Sniper.holdLook = nil
        return true
    end
    Sniper.holdLook = { def = def, watch = watch and true or false, key = key }
    local ok, why = Sniper.LookAgain(def, watch, key)
    if not ok then Sniper.holdLook = nil end
    return ok, why
end

--- LOOP (Parzival 11-14 / 11-15): the same as holding, until it's
--- switched off or the auction house closes - GO or not.
-- (Round 8: a right-click or a held right button on another tile no
-- longer switches the loop off - it takes over for a moment, then the loop
-- goes on.)
-- Round 10 (Parzival): several tiles may LOOP at once ("EXCLUSIVE LOOP"
-- is now "LOOP"): each gets the next turn in order (Sniper.TilePump /
-- step); a newly looped tile's turn is next. The first one is asked about
-- at once, as before; another waits for its turn.
function Sniper.SetLoop(def, watch, key, on)
    local L = loops()
    if on then
        for i, l in ipairs(L) do
            if loopIs(l, def, key) then
                Sniper.loopTurn = i
                return true
            end
        end
        local entry = { def = def, watch = watch and true or false, key = key, loop = true }
        L[#L + 1] = entry
        syncLoops()
        Sniper.loopTurn = #L
        local ok, why = true, nil
        if #L == 1 then
            ok, why = Sniper.LookAgain(def, watch, key, false, "loop")
        elseif not A.IsOpen() then
            ok, why = false, "open the auction house first."
        elseif oneItem(def) or (key and key.itemID) then
            if not tileKey(def, key) then ok, why = false, "the game hasn't loaded that item yet - try again in a moment." end
        elseif Sniper.running then
            local r = runFor(def)
            if not r then
                ok, why = false, "that one isn't part of this run."
            elseif not r.watch and finished(r) then
                ok, why = false, "that target is finished."
            end
        end
        if not ok then
            for i = #L, 1, -1 do
                if L[i] == entry then table.remove(L, i) end
            end
            syncLoops()
        end
        return ok, why
    end
    -- (A word search's tile: that item's loop only - Parzival 11-18.)
    for i = #L, 1, -1 do
        if loopIs(L[i], def, key) then table.remove(L, i) end
    end
    syncLoops()
    if Sniper.holdLook and Sniper.holdLook.loop and loopIs(Sniper.holdLook, def, key) then Sniper.holdLook = nil end
    return true
end

--- Every loop off (the live board closed).
function Sniper.StopLoops()
    local n = #loops()
    wipe(Sniper.loops)
    syncLoops()
    return n
end

--- Is this target (or watched item) looping? `key`: a word search's tile -
--- that item's loop (Parzival 11-18); nil: any of the target's.
function Sniper.IsLooping(def, key)
    for _, l in ipairs(loops()) do
        if loopIs(l, def, key) then return true end
    end
    local h = Sniper.holdLook
    return h and h.loop and loopIs(h, def, key) or false
end

--- Can this loop be served now? One item's tile: always (its search). A
--- broad tile: its look - with GO on, only while it's part of the run.
local function servable(l)
    if tileKey(l.def, l.key) then return true end
    if not Sniper.running then return true end
    local r = runFor(l.def)
    return (r and (r.watch or not finished(r))) and true or false
end

--- The loop whose turn it is (one that can be served now), or nil.
function Sniper.CurrentLoop()
    local L = loops()
    local n = #L
    if n == 0 then return nil end
    if Sniper.loopTurn > n or Sniper.loopTurn < 1 then Sniper.loopTurn = 1 end
    for k = 0, n - 1 do
        local i = (Sniper.loopTurn - 1 + k) % n + 1
        if servable(L[i]) then
            Sniper.loopTurn = i
            return L[i]
        end
    end
    return nil
end

--- The tile being asked about over and over: the held right button first
--- (it takes over), else the LOOP whose turn it is. nil: none.
function Sniper.ActiveTile()
    return Sniper.holdLook or Sniper.CurrentLoop()
end

--- A target (or watched item) is gone - removed, CLEAR, its X: its LOOP,
--- held button and waiting right-clicks end with it. (Round 9: only the
--- held button did since round 8 split the loop off, so a loop on a
--- removed tile ran on unseen and held the usual looks.)
function Sniper.ForgetDef(def)
    if not def then return end
    local L = loops()
    for i = #L, 1, -1 do
        if L[i].def == def then table.remove(L, i) end
    end
    syncLoops()
    if Sniper.holdLook and Sniper.holdLook.def == def then Sniper.holdLook = nil end
    for i = #Sniper.tileAsk, 1, -1 do
        if Sniper.tileAsk[i].def == def then table.remove(Sniper.tileAsk, i) end
    end
    local ts = Sniper.tileSearch
    if ts and ts.again and ts.again.def == def then ts.again = nil end
end

--- SKIP LIST (2.8.12): an item just skipped while its tile LOOPs (or its
--- right button is held) - with skipped items hidden on the live board
--- (Sniper.HideSkipped) its tile is gone, so its loop ends too: a loop you
--- can't see would only keep searching an item that's never bought.
function Sniper.DropSkippedLoops()
    if not Sniper.HideSkipped() then return 0 end
    local L, n = loops(), 0
    for i = #L, 1, -1 do
        local l = L[i]
        if not l.watch and skipHidden(l.def, l.key) then
            table.remove(L, i)
            n = n + 1
        end
    end
    if n > 0 then syncLoops() end
    local h = Sniper.holdLook
    if h and not h.watch and skipHidden(h.def, h.key) then Sniper.holdLook = nil end
    return n
end
A:On("SKIP_CHANGED", function() Sniper.DropSkippedLoops() end)

--- SAVE TARGET puts a new copy of the target in the list (Parzival round
--- 9): everything the board and the loop keep for it moves to the new
--- copy - its readings, its EXCLUSIVE LOOP / held button, waiting
--- right-clicks, its place on the board (ARRANGE), hidden tiles and open
--- price lists - so the tile doesn't reset while the loop runs on unseen.
--- Edited to look for another item: its loop ends instead (and its old
--- readings stay behind). A run already going keeps buying by the old copy
--- until the next GO, as always (run.newDef only ties the two together).
--- Returns the old and new tile group keys (the board moves open price
--- lists with them).
function Sniper.ReplaceDef(old, new)
    if not (old and new) or old == new then return end
    local function itemOf(d)
        return tostring(targetItemID(d) or "") .. "|" .. tostring(d.sell and true or false) .. "|"
            .. tostring(d.exact and true or false) .. "|" .. string.lower(tostring(d.search or ""))
    end
    local same = itemOf(old) == itemOf(new)
    local og, ng = Sniper.GroupKey(old), Sniper.GroupKey(new)
    -- Its row's tick follows the new copy, whatever was changed (Wohee
    -- audit P1-1, 11-26: Sniper.TargetOff) - untick it and the run going
    -- for the old copy pauses too.
    for _, r in ipairs(Sniper.run or {}) do
        if r.def == old or r.newDef == old or r.listDef == old then r.listDef = new end
    end
    if not same then
        Sniper.ForgetDef(old)
        A:Fire("SNIPER_BOARD")
        return og, ng, false
    end
    for _, r in ipairs(Sniper.run or {}) do
        if r.def == old or r.newDef == old then r.newDef = new end
    end
    if Sniper.board[old] and not Sniper.board[new] then Sniper.board[new] = Sniper.board[old] end
    if Sniper.boardKept[old] and not Sniper.boardKept[new] then Sniper.boardKept[new] = Sniper.boardKept[old] end
    for _, l in ipairs(loops()) do
        if l.def == old then l.def = new end
    end
    if Sniper.holdLook and Sniper.holdLook.def == old then Sniper.holdLook.def = new end
    for _, x in ipairs(Sniper.tileAsk) do
        if x.def == old then x.def = new end
    end
    local ts = Sniper.tileSearch
    if ts and ts.again and ts.again.def == old then ts.again.def = new end
    if Sniper.boardLook and Sniper.boardLook.def == old then Sniper.boardLook.def = new end
    if og ~= ng then
        local order = Sniper.BoardOrder()
        for i, k in ipairs(order) do
            if k == og then order[i] = ng end
        end
        local prefix = og .. "|"
        local moved = {}
        for k in pairs(Sniper.boardHidden) do
            if k:sub(1, #prefix) == prefix then moved[#moved + 1] = k end
        end
        for _, k in ipairs(moved) do
            Sniper.boardHidden[k] = nil
            Sniper.boardHidden[ng .. k:sub(#og + 1)] = true
        end
    end
    A:Fire("SNIPER_DEF_REPLACED", og, ng)
    A:Fire("SNIPER_BOARD")
    return og, ng, true
end

--- Is a tile's search out (sent, not answered, not given up on)? The
--- sniper's next look waits for it: sent on top of it, one of them was
--- dropped (Parzival 11-15: "no answer" back to back).
function Sniper.TileSearchOut()
    local ts = Sniper.tileSearch
    if not ts or searchQueued(ts.key) then return false end
    return now() - ts.at < Sniper.SEARCH_STUCK
end

--- Is a held or looping tile's next search due (its last answer back,
--- Sniper.TileGap() passed)? The sniper's next look waits, so the search
--- can go between two looks - else a look always out would starve it.
function Sniper.TileSearchDue()
    if Sniper.tileSearch or not A.IsOpen() then return false end
    if Sniper.tileDone and now() - Sniper.tileDone < Sniper.TileGap() then return false end
    if #Sniper.tileAsk > 0 then return true end
    local h = Sniper.ActiveTile()
    return h ~= nil and tileKey(h.def, h.key) ~= nil
end

--- The tiles' clock (ten times a second while the auction house is open,
--- GO or not, and the moment the server's lock opens): gives up on an
--- answer that doesn't come, and sends a held or looping tile's next
--- search (or broad look) - once the last one was answered AND the
--- server's lock is open (round 10: the looks' pace; TileGap() after a
--- dropped message), never while the sniper's own look is out, a purchase
--- is on its way or a search for buying waits.
function Sniper.TilePump()
    if not A.IsOpen() then return end
    local t = now()
    local ts = Sniper.tileSearch
    if ts then
        if searchQueued(ts.key) and (Sniper.HoldForBuy() or t - (ts.since or ts.at) < Sniper.TILE_HELD_MAX) then
            ts.at = t   -- (held behind a purchase: not sent yet)
        elseif t - ts.at >= Sniper.TILE_WAIT then
            if ts.req then answerRequest(ts.req, "no answer") end
            Sniper.tileSearch = nil
            Sniper.tileDone, Sniper.tileDoneKey = t, ts.key
            if ts.again then askAfter(ts.again.def, ts.again.key, ts.again.why) end
            ts = nil
        end
    end
    local bl = Sniper.boardLook
    if bl and t - bl.at >= Sniper.TILE_WAIT then
        answerRequest(bl.req, "no answer")
        Sniper.boardLook, bl = nil, nil
        Sniper.tileDone = t
    end
    if ts or bl then return end
    if Sniper.tileDone and t - Sniper.tileDone < Sniper.TileGap() then return end
    if Sniper.running and Sniper.browsing then return end
    -- Buying first (round 9): a find waiting for the wheel or a purchase
    -- out - no tile search or look until it's bought or has failed.
    if Sniper.HoldForBuy() then return end
    -- (And a search for buying waiting in the queue goes before it - round 10.)
    if A.Search:Pending("buy") > 0 then return end
    -- The server's lock (round 10): sent only when it would go at once, so
    -- it never waits in the queue in front of something more urgent.
    if not lockOpen() then return end
    -- A right-click that waited for the search before it (round 8: one on
    -- another tile while a LOOP runs - then the loop goes on).
    local ask = table.remove(Sniper.tileAsk, 1)
    if ask then
        Sniper.SearchTile(ask.def, ask.key, ask.why, true)
        return
    end
    local h = Sniper.ActiveTile()
    if not h then return end
    local why = h.loop and "loop" or "asked"
    -- (Several loops: the next one's turn after this one's - a held
    -- button has no turn, it's served until let go.)
    local isLoop = h ~= Sniper.holdLook
    if tileKey(h.def, h.key) then
        Sniper.SearchTile(h.def, h.key, why, true)
        if isLoop then Sniper.NextLoop() end
    elseif not Sniper.running and not A.PurchaseChain() then
        local ok = Sniper.LookTile(h.def, why)
        if ok and isLoop then Sniper.NextLoop() end
    end
    -- (A broad tile while GO runs: its look is the sniper's look - step.)
end
-- The lock opened (Query.lua): the next tile search goes now, not at the
-- clock's next tick.
A:On("THROTTLE_READY", function()
    if A.IsOpen() then Sniper.TilePump() end
end)

--- A tile's search answered (any search of its item).
local function tileAnswered(itemID, suffix)
    local ts = Sniper.tileSearch
    if ts and ts.itemID == itemID and (suffix == nil or (ts.key.itemSuffix or 0) == suffix) then
        Sniper.tileSearch = nil
        Sniper.tileDone, Sniper.tileDoneKey = now(), ts.key
        -- Clicked again after it went out: one more, when the lock opens.
        if ts.again then askAfter(ts.again.def, ts.again.key, ts.again.why) end
    end
end

--- `askedOnly`: only a look asked for (right-click, LOOP) - a find is
--- waiting to be bought, and buying still comes before the usual looks.
local function lookNext(askedOnly)
    -- A look asked for by right-click goes first, once.
    local u = table.remove(Sniper.urgentList, 1)
    while u and not (u.watch or not finished(u)) do u = table.remove(Sniper.urgentList, 1) end
    if u then
        local why = Sniper.urgentWhy[u] or "asked"
        Sniper.urgentWhy[u] = nil
        -- (A looping broad tile's look: the next loop's turn after it.)
        if why == "loop" and not Sniper.holdLook then Sniper.NextLoop() end
        Sniper.browsing = { run = u, at = now(), req = noteRequest("look (" .. why .. ")", Sniper.Describe(u.def)) }
        push(Sniper.stats.looks)
        A.Browse:Send(queryFor(u.def), false, "snipe")
        return
    end
    if askedOnly then return end
    local slots = lookSlots()
    local n = #slots
    if n == 0 then return end
    local nextCursor = Sniper.cursor % n + 1
    local s = slots[nextCursor]
    if s.batch and not A.ThrottleReady(true) then
        -- The server says busy: a combined look waits for its real "ready"
        -- (pushed through, it was dropped). Too long: one of its items gets
        -- a single look this turn instead.
        Sniper.batchWaitSince = Sniper.batchWaitSince or now()
        if now() - Sniper.batchWaitSince < Sniper.BATCH_BUSY_MAX then return end
        Sniper.batchWaitSince = nil
        Sniper.cursor = nextCursor
        Sniper.batchTurn = (Sniper.batchTurn or 0) + 1
        local e = s.batch[(Sniper.batchTurn - 1) % #s.batch + 1]
        Sniper.browsing = { run = e.run, at = now(), req = noteRequest("look (busy)", Sniper.Describe(e.run.def)) }
        push(Sniper.stats.looks)
        A.Browse:Send(queryFor(e.run.def), false, "snipe")
        return
    end
    Sniper.batchWaitSince = nil
    Sniper.cursor = nextCursor
    -- (A held or looping tile: the usual looks stop meanwhile - step.)
    if s.batch then
        -- One key per item (two targets of one item share it).
        local keys, have = {}, {}
        for _, e in ipairs(s.batch) do
            local id = A.KeyId(e.key)
            if not have[id] then have[id] = true keys[#keys + 1] = e.key end
        end
        Sniper.browsing = { batch = s.batch, at = now(),
            req = noteRequest("combined look", #s.batch .. " exact items") }
        push(Sniper.stats.looks)
        local ok, why = A.Browse:SendKeys(keys, "snipe")
        if ok then
            Sniper.lastBatch = #keys
            return
        end
        Sniper.browsing = nil
        if why == "closed" then return end
        answerRequest(Sniper.reqLog[1], "refused")
        if why == "missing" then
            batchOff("this game client can't look at several items at once")
        else
            batchMiss("the game refused a look at several items, " .. Sniper.BATCH_MISSES .. " times in a row")
        end
        -- This turn goes on the old way: a single look for one of them.
        Sniper.batchTurn = (Sniper.batchTurn or 0) + 1
        local e = s.batch[(Sniper.batchTurn - 1) % #s.batch + 1]
        Sniper.browsing = { run = e.run, at = now(), req = noteRequest("look", Sniper.Describe(e.run.def)) }
        push(Sniper.stats.looks)
        A.Browse:Send(queryFor(e.run.def), false, "snipe")
        return
    end
    -- The round's watched item: the next one gets the next round.
    if s.watch then Sniper.watchTurn = (Sniper.watchTurn or 0) + 1 end
    Sniper.browsing = { run = s.run, at = now(),
        req = noteRequest("look", (s.watch and "watching " or "") .. Sniper.Describe(s.run.def)) }
    push(Sniper.stats.looks)
    A.Browse:Send(queryFor(s.run.def), false, "snipe")
end

--- Runs every frame while GO is on: the next look goes out the moment the
--- server is ready and nothing else is waiting for it.
local dropFromQueue

local function step()
    if not Sniper.running then return end
    if not A.IsOpen() then Sniper:Stop(true) return end
    -- A target can reach its limit without a purchase (its money can't
    -- cover the cheapest find): that ends the run too.
    checkDone()
    if not Sniper.running then return end
    local b = Sniper.browsing
    if b and now() - b.at > (b.batch and Sniper.BATCH_TIMEOUT or BROWSE_TIMEOUT) then
        -- No answer yet. It may still come: wait a little longer before the
        -- next look, or a late answer would be read as the NEXT target's -
        -- with that target's price limit (0.6.3).
        answerRequest(b.req, "no answer")
        -- A batch look with no answer twice in a row: back to one target
        -- a look (BATCH LOOKS, above).
        if b.batch then
            batchMiss("no answer to a look at several items, " .. Sniper.BATCH_MISSES .. " times in a row")
        end
        Sniper.staleLimit = b.batch and Sniper.BATCH_TIMEOUT or BROWSE_TIMEOUT
        Sniper.browsing, b = nil, nil
        Sniper.staleBrowse = now()
    end
    if b then return end
    if Sniper.staleBrowse then
        if now() - Sniper.staleBrowse < (Sniper.staleLimit or BROWSE_TIMEOUT) then return end
        Sniper.staleBrowse = nil
    end
    -- Nothing that can't be bought may hold up looking ("1 ready" that
    -- never goes).
    if #Sniper.queue > 0 then Sniper.DropDead() end
    -- A find the wheel hasn't taken for FIND_LIFE seconds (you're on
    -- another tab, say): let go, and its item looked at afresh - it may be
    -- gone, or cheaper. While it waited, nothing but buying went to the
    -- server (round 9); a find left there held every look and tile search
    -- until STOP (Parzival round 9).
    if #Sniper.queue > 0 and not Sniper.WatchOnly() then
        local t = now()
        dropFromQueue(function(e)
            if t - (e.foundAt or t) <= Sniper.FIND_LIFE then return false end
            if e.keyId then Sniper.seen[e.keyId] = nil end
            -- (2.8.12 also put a HELD BACK line UNDER THE HOOD; 2.8.13: the
            -- LOG's MISSED line says it all - with the unbound wheel - once.)
            Sniper.Note("missed", itemName(e.key) or (e.itemID and itemName({ itemID = e.itemID })), e.qty, e.unit,
                "waited " .. Sniper.FIND_LIFE .. " s for your wheel"
                .. (Sniper.wheelBound and "" or " (the wheel isn't bound - in combat?)") .. " - looked at again")
            A.ErrNote("Sniper: a find was dropped after " .. Sniper.FIND_LIFE .. " s without the wheel taking it",
                { item = tostring(itemName(e.key) or e.itemID or "?") })
            return true
        end)
    end
    -- Watch only: nothing is bought, so a find stays lit a while, then is
    -- looked at afresh (it may be gone, or cheaper).
    if Sniper.WatchOnly() then
        local t = now()
        dropFromQueue(function(e)
            if t - (e.foundAt or t) > Sniper.WATCH_FIND_LIFE then
                if e.keyId then Sniper.seen[e.keyId] = nil end
                return true
            end
            return false
        end)
        for i = #Sniper.sellQueue, 1, -1 do
            local e = Sniper.sellQueue[i]
            if t - (e.at or t) > Sniper.SELL_STALE then
                e.run.sellSeen = nil
                table.remove(Sniper.sellQueue, i)
            end
        end
    end
    -- A purchase on its way, or a search for buying sent and not answered
    -- (any window's): no look of any kind - a look sent on top of either
    -- slows it down by 1.5-2.3 s (Parzival's measurements, 11-14).
    if #Sniper.inflight > 0 or Sniper.commodity or Sniper.posting then return end
    if A.PurchaseChain() then return end
    -- A LOOP or a held right button (Parzival round 8): the sniper's usual
    -- looks stop while it runs - the GO run doesn't pause. One item's tile:
    -- its searches (Sniper.TilePump) are the sniper's searches for that
    -- item now (Sniper.AdoptSearch: its finds queue as usual, no search
    -- after it). A broad tile: its look, again and again, read as the
    -- sniper's own look. The usual looks come back the moment it ends.
    local tileMode = false
    local h = Sniper.ActiveTile()
    if h then
        if tileKey(h.def, h.key) then
            tileMode = true
        else
            local r = runFor(h.def)
            if r and (r.watch or not finished(r)) then
                tileMode = true
                if #Sniper.urgentList == 0 then
                    Sniper.urgentList[1] = r
                    Sniper.urgentWhy[r] = h.loop and "loop" or "asked"
                end
            end
        end
    end
    local asked = #Sniper.urgentList > 0
    -- Buying first: while anything is waiting to be bought, don't spend the
    -- server's attention on looking - a look asked for (right-click, LOOP)
    -- waits too (Parzival round 9; it went out meanwhile since 11-14, and
    -- slowed the purchase down). Each waiting find ends by itself
    -- (FIND_LIFE), so this never holds for good.
    if Sniper:Buying() then return end
    -- Searches for fresh finds next: they turn into purchases. (Only the
    -- sniper's own: a queue of undercut checks on your listings held the
    -- looking for 30 seconds after each purchase - Zulbix 11-13.)
    if A.Search:Pending("buy") > 0 and not asked then return end
    -- The Market tab is open: no looking until you leave it (above).
    if Sniper.PausedForMarket() then return end
    -- Slower on purpose, or giving way to another window (above).
    if Sniper.lookDone and now() - Sniper.lookDone < Sniper.LookRest() then return end
    if Sniper.GivingWay() then return end
    -- A tile's search is out (right-click, hold, LOOP): its answer first.
    if Sniper.TileSearchOut() or Sniper.TileSearchDue() then return end
    if not ready() then return end
    lookNext(tileMode or A.Search:Pending("buy") > 0)
end
Sniper.Step = step   -- (tests)

--- A target with search words (not EXACT): the name must contain them.
--- The server's own match is loose; this stops anything that isn't what
--- you typed from being bought under this target's price. A name not
--- loaded yet is let through, as before.
--- The words a random suffix adds ("of the eagle"), or nil when unknown.
local suffixWords
local function suffixText(suffix)
    if not suffixWords then
        suffixWords = {}
        for tail, id in pairs(A.SUFFIX_ID or {}) do suffixWords[id] = tail end
    end
    return suffixWords[suffix]
end

--- Strict word check (Wohee audit sniper P1-5, 11-25: a word target
--- "linen" let any random-suffix item through, and an unloaded name always
--- passed): true = every word is in the item's name (and its suffix's
--- words, when it has one), false = a word is missing, nil = can't tell
--- yet (no name, or a suffix whose words aren't known).
--- Is this search text a whole item name ("heavy stone")? Cached.
local wholeName = {}
local function isItemName(q)
    local v = wholeName[q]
    if v == nil then
        local IX = F.ItemIndex
        local id = IX and IX.NameToID and IX:NameToID(q)
        v = id or false
        wholeName[q] = v
    end
    return v or nil
end
Sniper.IsItemName = isItemName   -- (tests)

local function wordsCheck(def, key)
    if def.exact or not def.search or def.search == "" then return true end
    local name = itemName(key)
    -- The words ARE an item's whole name (CurseForge 11-25: "heavy stone"
    -- bought Heavy Sharpening Stone - both words are in it): that item
    -- only, in any of its random suffixes. Other word searches still find
    -- the words in any order ("linen bolt" finds Bolt of Linen Cloth).
    local q = norm(def.search):gsub("%s+", " ")
    local wholeID = isItemName(q)
    if wholeID then
        if key and key.itemID == wholeID then return true end
        if not name then return nil end
        local n = string.lower(name)
        if n == q then return true end
        if key and key.itemSuffix and key.itemSuffix ~= 0 and n:sub(1, #q + 4) == q .. " of " then return true end
        return false
    end
    if not name then return nil end
    local text = string.lower(name)
    local suffix = key and key.itemSuffix
    local unknownSuffix = false
    if suffix and suffix ~= 0 then
        local tail = suffixText(suffix)
        if tail then text = text .. " " .. tail else unknownSuffix = true end
    end
    -- Every word, in any order: "linen bolt" finds "Bolt of Linen Cloth".
    for word in string.gmatch(norm(def.search), "%S+") do
        if not string.find(text, word, 1, true) then
            -- Maybe in a suffix we can't read yet: can't tell.
            if unknownSuffix then return nil end
            return false
        end
    end
    return true
end
Sniper.WordsCheck = wordsCheck   -- (tests)

--- For looks: only a name that surely misses a word is turned away (one
--- still loading gets looked at, as before). Buying checks strictly.
local function wordsMatch(def, key)
    return wordsCheck(def, key) ~= false
end

------------------------------------------- Tile answers are finds (2.8.13)

-- Yugitoe (Discord) and a CurseForge user, 11-22: "the live board shows
-- listings clearly BELOW my max price, and the sniper never offers them -
-- more and more often lately." Both run the live board and GO together.
--   - Only an EXACT or SELL target's tile search fed the finds (AdoptSearch):
--     a word search's, a category's, "Everything", under vendor / DE / usual
--     / next tiles lit up and nothing else.
--   - An item's searches were judged by the FIRST target whose look saw it,
--     for the whole run - a cheaper target's limit, while another target's
--     tile showed it under its own (higher) max (Sniper.PickOwner).
--   - The tile said "under your price" by the target's own max while the
--     find check also applies MONEY SAFETY's lowest Exact limit, the run's
--     copy of a target saved again while GO runs, and live caps (Buy: Usual's
--     going rate, Buy: Next's next price up) - nothing said why
--     (Sniper.FindMax, Sniper.TileHeldWhy, the HELD BACK lines).

--- Does this run buy this item - would its own look have searched it? Its
--- name / words, category, rarity and level; an EXACT target only its one
--- item. Not a SELL target, a watched item, a finished target; `commodity`:
--- not Upgrades for my alts (gear only).
local function covers(r, key, commodity)
    if not (r and type(key) == "table" and key.itemID) or r.watch then return false end
    local d = r.def
    if not d or d.sell or d.watch or finished(r) then return false end
    if commodity and d.forAlts then return false end
    local id = Sniper.TargetItem(d)
    if id and id ~= key.itemID then return false end
    return (Sniper.Matches(d, key) and wordsMatch(d, key)) and true or false
end
Sniper.Covers = covers

--- Which running target judges a search's answer for an item: `cur`, the
--- target that asked for it, while its limit takes the cheapest listing up
--- (`low`, someone else's); else the first other target that buys the item
--- whose limit does (its tile shows it under its max). `adopt`: the answer
--- is a live board tile's own search - with no target asking, the first
--- one that buys the item takes it. Watch only: never adopted. (EXACT
--- targets still judge what they name and cap the price - JudgeFor.)
function Sniper.PickOwner(cur, key, low, commodity, adopt)
    if cur == nil and (not adopt or Sniper.WatchOnly()) then return nil end
    local function fits(r)
        if not low then return true end
        local ok, m = pcall(Sniper.MaxFor, r.def, key.itemID, key.itemSuffix)
        m = ok and tonumber(m) or nil
        return m ~= nil and low <= m
    end
    local first
    if cur and covers(cur, key, commodity) then
        if fits(cur) then return cur end
        first = cur
    end
    for _, r in ipairs(Sniper.run or {}) do
        if r ~= cur and covers(r, key, commodity) then
            if fits(r) then return r end
            first = first or r
        end
    end
    return first or cur
end

--- Is this answer a live board tile's own search - its right-click, held
--- button or LOOP? (Read before the board's handler marks it answered.)
local function tileAsked(itemID, suffix)
    if not itemID or Sniper.WatchOnly() then return false end
    local ts = Sniper.tileSearch
    if ts and ts.itemID == itemID and (suffix == nil or (ts.key.itemSuffix or 0) == suffix) then return true end
    local probe = { itemID = itemID, itemSuffix = suffix or 0 }
    if loopItem(probe) then return true end
    local h = Sniper.holdLook
    local hk = h and tileKey(h.def, h.key)
    return (hk ~= nil and sameItem(hk, probe)) and true or false
end
Sniper.TileAsked = tileAsked   -- (tests)

--- The most a target's purchase of an item may cost each, as the find
--- check works it out before it reads the listings - what its tile calls
--- "under": Sniper.MaxFor; while GO runs, the run's own copy of the target
--- (saved again since GO: it buys by the old one until the next GO) and
--- MONEY SAFETY's cap (Sniper.JudgeFor: the lowest limit of any Exact target
--- that names the item). Returns max, why it's lower than the target's own
--- (nil: it isn't), and MaxFor's third value (the limit before a shop's).
-- (Live caps - Buy: Usual's going rate, Buy: Next's next price up - come
-- from the listings themselves: the HELD BACK line and the tile's hover say
-- so when a search's answer is held back by them - Sniper.TileHeldWhy.)
function Sniper.FindMax(def, itemID, suffix)
    local max, _, before = Sniper.MaxFor(def, itemID, suffix)
    if not (Sniper.running and itemID and type(def) == "table") or def.sell or def.watch then return max, nil, before end
    local r = runFor(def)
    if r and r.watch then return max, nil, before end
    local note
    if r and r.def ~= def then
        local ok, m = pcall(Sniper.MaxFor, r.def, itemID, suffix)
        m = ok and tonumber(m) or nil
        if m ~= max then
            note = "saved again while GO runs - it buys at " .. (m and A.MoneyPlain(m) or "no price")
                .. " until you press GO again"
            max = m
        end
    end
    if max then
        local key = { itemID = itemID, itemLevel = 0, itemSuffix = tonumber(suffix) or 0, battlePetSpeciesID = 0 }
        local _, cap = Sniper.JudgeFor(key, r)
        if cap and cap < max then
            note = (cap < 1) and "an Exact target names it, but none of their price limits is known yet - not bought"
                or ("another Exact target for it pays at most " .. A.MoneyPlain(cap)
                    .. " - nothing is bought over the lowest limit a target names it at")
            max = cap
        end
    end
    return max, note, before
end

--- HELD BACK on the tile (2.8.13): why the sniper isn't taking what a tile
--- shows under its target's price - the last HELD BACK reason for its item
--- (Sniper.heldLast, HELD_SHOW_FOR seconds), or its target's state. nil:
--- nothing to say (nothing under, something to buy, GO off, Watch only).
Sniper.HELD_SHOW_FOR = 120
function Sniper.TileHeldWhy(tile)
    if not (type(tile) == "table" and Sniper.running) or Sniper.WatchOnly() then return nil end
    if tile.sell or tile.watch or tile.watching then return nil end
    local item = tile.item
    if not (item and item.under and item.key and item.key.itemID) then return nil end
    if (tile.under or 0) > 0 then return nil end
    local r = tile.run or runFor(tile.def)
    if not r or r.watch then return nil end
    if finished(r) then return "its target is finished - " .. Sniper.DoneText(r) end
    local h = Sniper.heldLast[item.key.itemID]
    if h and now() - h.at < Sniper.HELD_SHOW_FOR then return h.why end
    if skipped(item.key) == true then return "it's on the sniper's skip list" end
    return nil
end

------------------------------------------------------------- Live board

-- LIVE BOARD (Parzival 11-14 / Walord; UI/LiveBoard.lua): what each look
-- saw, per target - its items cheapest first (an EXACT or SELL target: its
-- one item; a word search: up to sniper.board.tiles of them), with the
-- change since that target's last look. Only what the looks bring anyway:
-- never an extra message to the server. Kept after STOP (ages just grow).
--   Sniper.board[def] = { at, items = { { keyId, key, price, qty, change, at }, ... } }
-- Round 7 (Parzival 11-15): any search of an item on the board updates its
-- readings too (boardFromSearch: reading.searched; item.approx when the
-- count came from a first page of many).
Sniper.board = setmetatable({}, { __mode = "k" })

--- Most tiles a word search gets on the board (Auction » Sniper).
function Sniper.BoardTiles()
    return math.max(1, math.min(8, math.floor(tonumber(A.Get("sniper.board.tiles", 4)) or 4)))
end

--- One look's row as a board reading, with what moved since the last.
local function boardReading(key, g, was, t)
    local qty = g.totalQuantity or 0
    local p, pq = was and was.price, was and was.qty
    -- What moved since the last look: the price, and how many are listed
    -- (Walord 11-14: a 1c stack whose count kept moving looked frozen).
    -- changedAt: when it last moved - the tile pulses.
    local change = (p and p ~= g.minPrice) and (g.minPrice - p) or nil
    local qtyChange = (pq and pq ~= qty) and (qty - pq) or nil
    local changedAt = (change or qtyChange) and t or (was and was.changedAt) or nil
    -- Each move numbered, so two in one moment still pulse twice.
    local changeSeq = was and was.changeSeq
    if change or qtyChange then
        Sniper.boardSeq = (Sniper.boardSeq or 0) + 1
        changeSeq = Sniper.boardSeq
    end
    return { keyId = A.KeyId(key), key = key, price = g.minPrice, qty = qty,
        change = change, qtyChange = qtyChange, changedAt = changedAt, changeSeq = changeSeq, at = t }
end

--- A broad target - word search, no search at all ("Everything"), any
--- price rule - shows what matters to it, not just the cheapest rows
--- (Walord 11-14: an "Everything, under vendor" target showed four 1c
--- arrows that are never under vendor price, and never the Linen Cloth it
--- was buying). EXACT, SELL and watched items are one item each.
local function broad(def)
    return not (def.exact or def.sell or def.watch)
end
Sniper.BroadTarget = broad

--- Tiles a target may take: 1 for one item; a word search the setting's
--- number; no search at all twice that.
function Sniper.TilesFor(def)
    if not broad(def) then return 1 end
    local n = Sniper.BoardTiles()
    if type(def.search) ~= "string" or def.search == "" then n = n * 2 end
    return n
end

-- What a broad target found or bought this session, newest first: kept on
-- its tiles with their last reading (ages grow when it's no longer seen).
--   Sniper.boardKept[def] = { list = { e, ... }, [keyId] = e }
--   e = { key, keyId, found, bought, at }
Sniper.boardKept = setmetatable({}, { __mode = "k" })
local KEPT_MAX = 20
local function boardKeep(def, key, how, qty)
    if not (def and key and key.itemID) or not broad(def) then return end
    local k = Sniper.boardKept[def]
    if not k then
        k = { list = {} }
        Sniper.boardKept[def] = k
    end
    -- Cloth and ore come with only an item ID: the look's own key for it.
    local b = Sniper.board[def]
    local seen
    for _, it in ipairs(b and b.items or {}) do
        if it.keyId == A.KeyId(key) or (key.itemLevel == nil and it.key.itemID == key.itemID) then seen = it break end
    end
    if seen then key = seen.key end
    local id = A.KeyId(key)
    local e = k[id]
    if e then
        for i, x in ipairs(k.list) do if x == e then table.remove(k.list, i) break end end
    else
        e = { key = key, keyId = id }
        k[id] = e
    end
    table.insert(k.list, 1, e)
    e.at = now()
    e.item = seen or e.item
    if how == "bought" then e.bought = (e.bought or 0) + (qty or 1) else e.found = true end
    while #k.list > KEPT_MAX do
        local gone = table.remove(k.list)
        k[gone.keyId] = nil
    end
end
Sniper.BoardKeep = boardKeep   -- (tests)

local function boardNote(def, results)
    local old = Sniper.board[def]
    local prev = {}
    if old then
        for _, it in ipairs(old.items) do prev[it.keyId] = it end
    end
    local kept = Sniper.boardKept[def]
    -- Items kept but not in this look: their last reading stays.
    if kept then
        for _, e in ipairs(kept.list) do if not prev[e.keyId] and e.item then prev[e.keyId] = e.item end end
    end
    local t = now()
    local items = {}
    local wide = broad(def)
    local most = wide and Sniper.TilesFor(def) or 1
    local cheap = 0
    for _, g in ipairs(results) do
        if not wide and #items >= most then break end
        local key = g.itemKey
        -- A watched item: that item (and suffix) only, by its ID.
        local match
        if def.watch then
            match = key and key.itemID == def.itemID and (key.itemSuffix or 0) == (def.suffix or 0)
        else
            match = key and Sniper.Matches(def, key) and wordsMatch(def, key)
            -- A broad target's skipped item takes no place among its tiles
            -- (2.8.12, Sniper.HideSkipped).
            if match and wide and skipHidden(def, key) then match = false end
        end
        if match and g.minPrice and g.minPrice > 0 then
            local id = A.KeyId(key)
            if not wide then
                local it = boardReading(key, g, prev[id], t)
                if not (def.sell or def.watch) then
                    -- (2.8.13: the limit the find check uses - Sniper.FindMax.)
                    local ok, m, why = pcall(Sniper.FindMax, def, key.itemID, key.itemSuffix)
                    if ok and m then it.max, it.under, it.maxWhy = m, g.minPrice <= m, why end
                end
                items[#items + 1] = it
            else
                -- Under the target's price for this item (a find in the
                -- making), kept (found or bought), or one of the cheapest.
                -- (2.8.13: the limit the find check uses - Sniper.FindMax.)
                local max, why
                local ok, m, w = pcall(Sniper.FindMax, def, key.itemID, key.itemSuffix)
                if ok then max, why = m, w end
                if not ok and not byValue(def) then max = def.maxPrice end
                local under = max ~= nil and g.minPrice <= max
                local keep = kept and kept[id]
                if under or keep or cheap < most then
                    local it = boardReading(key, g, prev[id], t)
                    it.under, it.max, it.maxWhy = under, max, why
                    items[#items + 1] = it
                    if keep then keep.item = it end
                    if not under and not keep then cheap = cheap + 1 end
                end
            end
            -- The item's own key, for the next batch look.
            if def.exact and key.itemID and (key.itemSuffix or 0) == 0 then Sniper.knownKeys[key.itemID] = key end
            -- Its name in this client's language: its item from now on.
            if (def.exact or def.sell) and not targetItemID(def) then Sniper.LearnName(def, key) end
        end
    end
    Sniper.board[def] = { at = t, items = items }
end
Sniper.BoardNote = boardNote   -- (tests)

--- How many of a target's item the wheel would take right now: its finds
--- waiting to be bought (or, for a SELL target, to be posted).
function Sniper.UnderCount(def, item)
    local n = 0
    local itemID = item and item.key and item.key.itemID
    for _, e in ipairs(Sniper.queue) do
        if e.run and (e.run.def == def or e.run.newDef == def)
            and (not item or e.keyId == item.keyId or (e.commodity and e.itemID == itemID)) then
            n = n + (e.qty or 1)
        end
    end
    for _, e in ipairs(Sniper.sellQueue) do
        if e.run and (e.run.def == def or e.run.newDef == def) then n = n + (e.qty or 1) end
    end
    return n
end

--- The price ladder the sniper's own search of an item left, or nil.
function Sniper.Ladder(key)
    if not key then return nil end
    -- An item can have a list under its key (an item search's answer) AND
    -- under its item ID (a stackable's answer): the NEWER one. The key's
    -- old list used to win for ever (Tibero 11-18: Light Leather's list
    -- froze at "5m ago" while LOOP kept reading it).
    local a = Sniper.ladders[A.KeyId(key)]
    local b = key.itemID and Sniper.ladders[key.itemID] or nil
    if a and b then return ((b.at or 0) > (a.at or 0)) and b or a end
    return a or b
end

------------------------------------------------------------- Watch list

-- WATCH LIST (Parzival 11-14 / Walord: "you select items to watch"): items
-- of your choice on the LIVE BOARD, beside your targets' - never bought,
-- never searched. Saved for all your characters (A.DB().sniperWatch, in
-- order: { itemID, suffix, name }). While GO is on the sniper looks at them
-- too: an exact item joins the batch look; otherwise one watched item a
-- round, after every target (a buy look waits one look a round at most).
Sniper.WATCH_MAX = 40
Sniper.watchDefs = {}    -- "itemID:suffix" -> the look's stand-in target (board readings hang on it)
Sniper.watchRuns = {}    -- this run's watched items: { def, watch = true }
Sniper.watchTurn = 0     -- which watched item the round's one look goes to

local function watchId(itemID, suffix)
    return tostring(itemID) .. ":" .. tostring(tonumber(suffix) or 0)
end

--- The watch list, cleaned of anything broken and of doubles.
function Sniper.WatchList()
    local db = A.DB()
    if type(db.sniperWatch) ~= "table" then db.sniperWatch = {} end
    local list, seen = db.sniperWatch, {}
    for i = #list, 1, -1 do
        local e = list[i]
        local id = type(e) == "table" and tonumber(e.itemID)
        if not id then
            table.remove(list, i)
        else
            e.itemID = id
            if e.suffix ~= nil and (tonumber(e.suffix) or 0) == 0 then e.suffix = nil end
            seen[watchId(id, e.suffix)] = (seen[watchId(id, e.suffix)] or 0) + 1
        end
    end
    for i = #list, 1, -1 do
        local k = watchId(list[i].itemID, list[i].suffix)
        if seen[k] > 1 then table.remove(list, i) seen[k] = seen[k] - 1 end
    end
    return list
end

function Sniper.IsWatched(itemID, suffix)
    local k = watchId(itemID, suffix)
    for _, e in ipairs(Sniper.WatchList()) do
        if watchId(e.itemID, e.suffix) == k then return true end
    end
    return false
end

--- A watched item's stand-in target: EXACT on its name, never bought.
function Sniper.WatchDef(e)
    local k = watchId(e.itemID, e.suffix)
    local def = Sniper.watchDefs[k]
    if not def then
        def = { watch = true, exact = true, itemID = e.itemID, suffix = e.suffix, qualities = {}, on = true }
        Sniper.watchDefs[k] = def
    end
    def.search = e.name or def.search or itemName({ itemID = e.itemID, itemSuffix = e.suffix or 0 })
    return def
end

--- This run's watched items (again after any change while GO is on).
--- The one item an EXACT or SELL target covers, or nil.
local function targetItem(def)
    if not (def and (def.exact or def.sell)) or def.forAlts or def.watch then return nil end
    return tonumber(def.itemID) or targetItemID(def)
end
Sniper.TargetItem = targetItem

--- Switched-off targets the live board shows as watching: eye on, not
--- "Upgrades for my alts", something to look for.
function Sniper.OffTargets()
    local out = {}
    for _, t in ipairs(Sniper.State().targets) do
        if t.on == false and t.board ~= false and not t.forAlts
            and (t.sell or (t.maxPrice and t.maxPrice > 0) or byValue(t)) then
            out[#out + 1] = t
        end
    end
    return out
end

function Sniper.RefreshWatchRuns(runs)
    local old = {}
    for _, w in ipairs(Sniper.watchRuns) do old[w.def] = w end
    -- Items a target of this run already looks at (Parzival 11-14: one
    -- tile, not two - and not two looks).
    local covered = {}
    for _, r in ipairs(runs or Sniper.run or {}) do
        local id = targetItem(r.def)
        if id then covered[id] = true end
    end
    local out = {}
    -- Switched-off targets with their eye on show as watching tiles
    -- (Parzival 11-15): looked at like a watched item - never bought.
    for _, t in ipairs(Sniper.OffTargets()) do
        local id = targetItem(t)
        if not (id and covered[id]) then
            out[#out + 1] = old[t] or { def = t, watch = true, off = true }
            if id then covered[id] = true end
        end
    end
    for _, e in ipairs(Sniper.WatchList()) do
        local def = Sniper.WatchDef(e)
        if type(def.search) == "string" and def.search ~= "" and not (covered[e.itemID] and not e.suffix) then
            out[#out + 1] = old[def] or { def = def, watch = true }
        end
    end
    Sniper.watchRuns = out
    return out
end

--- Watch an item (one item: exact, with its suffix when it has one).
--- Returns true, or false and why.
function Sniper.Watch(itemID, name, suffix)
    itemID = tonumber(itemID)
    if not itemID then return false, "that isn't an item." end
    suffix = tonumber(suffix)
    if suffix == 0 then suffix = nil end
    name = name or itemName({ itemID = itemID, itemSuffix = suffix or 0 })
    if not name or name == "" then return false, "the game hasn't loaded that item yet - try again in a moment." end
    if Sniper.IsWatched(itemID, suffix) then return false, name .. " is already on your live board." end
    local list = Sniper.WatchList()
    if #list >= Sniper.WATCH_MAX then return false, "that's the most items to watch (" .. Sniper.WATCH_MAX .. ") - remove one first." end
    list[#list + 1] = { itemID = itemID, suffix = suffix, name = name }
    if Sniper.running then Sniper.RefreshWatchRuns() end
    A:Fire("SNIPER_BOARD")
    return true
end

function Sniper.Unwatch(itemID, suffix)
    local k = watchId(itemID, suffix)
    local list = Sniper.WatchList()
    for i = #list, 1, -1 do
        if watchId(list[i].itemID, list[i].suffix) == k then table.remove(list, i) end
    end
    -- (Its loop or held button, if it had one, stops with it - round 9:
    -- the loop ran on unseen since round 8.)
    if Sniper.watchDefs[k] then Sniper.ForgetDef(Sniper.watchDefs[k]) end
    if Sniper.running then Sniper.RefreshWatchRuns() end
    A:Fire("SNIPER_BOARD")
end

--- The pick list under the board's + WATCH box: items whose name has
--- `text` (2+ letters) - what you carry and bank, your targets' items,
--- the items the game's index knows, then your scans' prices.
--- { { itemID, name, watching, bags }, ... }
function Sniper.WatchSuggest(text, max)
    max = max or 8
    local q = norm(text)
    local out, seen = {}, {}
    if #q < 2 then return out end
    local MT = A.MarketTab
    local function nameOf(id)
        local n = MT and MT.Name and MT.Name(id)
        if n then return n end
        return itemName({ itemID = id, itemSuffix = 0 })
    end
    local function add(id, name)
        id = tonumber(id)
        if not id or seen[id] or #out >= max then return end
        name = name or nameOf(id)
        if type(name) ~= "string" or not string.lower(name):find(q, 1, true) then return end
        seen[id] = true
        local bags = (A.Post and A.Post.InBags) and A.Post.InBags(id) or 0
        out[#out + 1] = { itemID = id, name = name, watching = Sniper.IsWatched(id), bags = bags }
    end
    if MT and MT.Bags then
        local ok, b = pcall(MT.Bags)
        for id in pairs(ok and type(b) == "table" and b or {}) do add(id) end
    end
    if MT and MT.Bank then
        local ok, b = pcall(MT.Bank)
        for id in pairs(ok and type(b) == "table" and b or {}) do add(id) end
    end
    for _, t in ipairs(Sniper.State().targets) do
        local id = targetItemID(t)
        if id then add(id) end
    end
    local IX = F.ItemIndex
    if IX and IX.Search and #out < max then
        local ok, list = pcall(IX.Search, IX, text, 60)
        for _, r in ipairs(ok and type(list) == "table" and list or {}) do add(r.id, r.name) end
    end
    -- Your scans' prices: items seen on the auction house.
    local M = A.Market
    if #out < max and M and M.Book then
        local ok, book = pcall(M.Book)
        for k in pairs(ok and type(book) == "table" and type(book.items) == "table" and book.items or {}) do
            if #out >= max then break end
            local id = tonumber(tostring(k):match("^(%d+)"))
            if id and not seen[id] then add(id) end
        end
    end
    return out
end

--- The LIVE BOARD's tiles, in your target list's order: one per target
--- and item (none read yet: one empty tile) - { def, index, item, at, run,
--- sell, under, max (buying) | min, itemID, held (SELL) } - then your
--- watched items ({ def, watch = true, entry, item, at }). A target with
--- its eye off in the list (def.board == false) gets no tile.
--- Why a target's tile has no numbers (or a word about its state), or nil.
function Sniper.BoardWhy(def, r, reading)
    if r and finished(r) then
        if def.sell then return "finished - posted HOW MANY" end
        local cap = qtyCap(r)
        if cap and (r.have or 0) + (r.bought or 0) >= cap then
            return "finished - reached HOW MANY"
        end
        return "finished - reached its spend limit"
    end
    if Sniper.running and not r then
        if def.sell and Sniper.InBags(Sniper.SellItem(def)) < 1 then return "skipped: none in your bags" end
        return "skipped at GO (see chat)"
    end
    if reading and #reading.items == 0 then return "none listed" end
    if not reading then return "waiting for its first look" end
    return nil
end

--- A broad target's tiles, best first: (1) what the wheel would buy now,
--- most profit (or cheapest) first; (2) items under its price, about to
--- be finds; (3) what it found or bought this session, newest first, with
--- their last reading; (4) only with room left, the cheapest that match.
--- { { item, kept }, ... } up to Sniper.TilesFor(def).
local function boardPick(def, reading)
    local items = reading and reading.items or {}
    if not broad(def) then
        local out = {}
        for _, it in ipairs(items) do out[#out + 1] = { item = it } end
        return out
    end
    local cap = Sniper.TilesFor(def)
    local kept = Sniper.boardKept[def]
    local out, used = {}, {}
    local function take(it, e)
        if #out >= cap or not it or used[it.keyId] then return end
        used[it.keyId] = true
        out[#out + 1] = { item = it, kept = e or (kept and kept[it.keyId]) }
    end
    local function best(a, b)
        if byValue(def) and a.max and b.max then return (a.max - a.price) > (b.max - b.price) end
        return a.price < b.price
    end
    local pool, inPool = {}, {}
    for _, it in ipairs(items) do pool[#pool + 1] = it inPool[it.keyId] = true end
    for _, e in ipairs(kept and kept.list or {}) do
        if e.item and not inPool[e.keyId] then pool[#pool + 1] = e.item inPool[e.keyId] = true end
    end
    local now1, under = {}, {}
    for _, it in ipairs(pool) do
        if Sniper.UnderCount(def, it) > 0 then now1[#now1 + 1] = it elseif it.under then under[#under + 1] = it end
    end
    table.sort(now1, best)
    table.sort(under, best)
    for _, it in ipairs(now1) do take(it) end
    for _, it in ipairs(under) do take(it) end
    for _, e in ipairs(kept and kept.list or {}) do take(e.item, e) end
    for _, it in ipairs(items) do take(it) end
    return out
end
Sniper.BoardPick = boardPick   -- (tests)

--- A tile group's key: a target (by what it buys) or a watched item -
--- what ARRANGE remembers the order by.
local function groupKey(def)
    if def.watch then return "w:" .. tostring(def.itemID) .. ":" .. tostring(def.suffix or 0) end
    local K = A.SniperUI and A.SniperUI.Key
    local ok, k = false, nil
    if K then ok, k = pcall(K, def) end
    return "t:" .. tostring(ok and k or Sniper.Describe(def, true))
end
Sniper.GroupKey = groupKey

--- A tile's own key (its group and item): what its X hides.
function Sniper.TileKey(tile)
    return (tile.groupKey or groupKey(tile.def)) .. "|" .. tostring(tile.item and tile.item.keyId or "-")
end

--- CLEAR (Parzival 11-15, round 7): every tile NOT tied to a sniper
--- target comes off the board - your watched items (the watch list is
--- emptied). Your targets' tiles stay: their eye in the Sniper list shows
--- or hides them. Returns how many watched items went.
function Sniper.ClearBoard()
    local list = Sniper.WatchList()
    local n = #list
    for i = #list, 1, -1 do
        local e = list[i]
        local def = Sniper.watchDefs[watchId(e.itemID, e.suffix)]
        if def then
            Sniper.board[def] = nil
            Sniper.ForgetDef(def)
        end
        table.remove(list, i)
    end
    if Sniper.running then Sniper.RefreshWatchRuns() end
    A:Fire("SNIPER_BOARD")
    return n
end

--- Watch many items at once (the Market tab's ADD TO LIVE BOARD): each
--- { itemID, name }. Ones already on the board - watched, or a target's
--- one item - are skipped. Returns how many were added and skipped.
function Sniper.WatchMany(items)
    local covered = {}
    for _, t in ipairs(Sniper.State().targets) do
        local id = t.board ~= false and targetItem(t)
        if id then covered[id] = true end
    end
    local added, skipped = 0, 0
    for _, it in ipairs(items or {}) do
        local id = tonumber(it.itemID)
        if not id or covered[id] or Sniper.IsWatched(id) then
            skipped = skipped + 1
        elseif #Sniper.WatchList() >= Sniper.WATCH_MAX then
            skipped = skipped + 1
        else
            local name = it.name or itemName({ itemID = id, itemSuffix = 0 })
            if name and name ~= "" then
                local list = Sniper.WatchList()
                list[#list + 1] = { itemID = id, name = name }
                added = added + 1
            else
                skipped = skipped + 1
            end
        end
    end
    if added > 0 then
        if Sniper.running then Sniper.RefreshWatchRuns() end
        A:Fire("SNIPER_BOARD")
    end
    return added, skipped
end

--- Hide a target's tile until the next GO (its X). It comes back by
--- itself when it turns into something to buy.
function Sniper.HideTile(tile)
    if not tile then return end
    Sniper.boardHidden[Sniper.TileKey(tile)] = true
    -- One item's tile hidden: its loop (or held button) ends with it - a
    -- loop you can't see would hold the usual looks (round 9).
    if tile.def and oneItem(tile.def) then Sniper.ForgetDef(tile.def) end
    A:Fire("SNIPER_BOARD")
end

--- ARRANGE (Parzival 11-14): the order you set, kept for all your
--- characters (A.DB().boardOrder = { group key, ... }); new ones go last.
function Sniper.BoardOrder()
    local db = A.DB()
    if type(db.boardOrder) ~= "table" then db.boardOrder = {} end
    return db.boardOrder
end

--- Move a group one place up (-1) or down (+1) among `shown` (the keys
--- on the board now, in order). The rest of your saved order is kept after.
function Sniper.MoveBoardGroup(key, delta, shown)
    local list = {}
    for _, k in ipairs(shown) do list[#list + 1] = k end
    local at
    for i, k in ipairs(list) do if k == key then at = i break end end
    local to = at and at + delta
    if not (at and to >= 1 and to <= #list) then return false end
    list[at], list[to] = list[to], list[at]
    local seen = {}
    for _, k in ipairs(list) do seen[k] = true end
    for _, k in ipairs(Sniper.BoardOrder()) do
        if not seen[k] then list[#list + 1] = k seen[k] = true end
    end
    A.DB().boardOrder = list
    A:Fire("SNIPER_BOARD")
    return true
end

--- The LIVE BOARD's tiles, grouped by target / watched item, in your
--- ARRANGE order (else your target list's, then your watch list's):
---   - While GO runs every target of the run (and any skipped at GO) has
---     a tile, saying why when there are no numbers. Before GO only
---     targets with readings from earlier show - no placeholders.
---   - A switched-off target (not in this run) is a "watching" tile, GO
---     or not (Parzival 11-15: tile.watching) - never bought. A target
---     with its eye off in the list (def.board == false) has none.
---   - Before GO, a tile a search has read (reading.searched) shows too.
---   - A watched item an EXACT target covers is one tile: the target's,
---     marked alsoWatched (Parzival 11-14).
---   - A tile hidden with its X stays hidden until the next GO, unless it
---     turns into something to buy.
--- A target's tile: { def, index, item, kept, at, run, why, group,
--- groupKey, key, sell, under, max | min, itemID, held, alsoWatched, watching };
--- a watched item's: { def, watch = true, entry, item, at, groupKey, key }.
function Sniper.BoardList()
    local groups = {}
    local runs = {}
    for _, r in ipairs(Sniper.run or {}) do
        runs[r.def] = r
        -- Saved again while GO runs (Sniper.ReplaceDef): the list's copy.
        if r.newDef then runs[r.newDef] = r end
    end
    local covers = {}   -- itemID -> that target's group
    for i, def in ipairs(Sniper.State().targets) do
        local reading = Sniper.board[def]
        local hasNumbers = reading and (#reading.items > 0 or reading.searched)
        -- Switched off, eye on: a "watching" tile, GO or not (Parzival 11-15).
        -- (Switched off during a run it's still part of it until STOP: a
        -- target's tile as before.)
        local off = def.on == false and not def.forAlts and not runs[def]
        if (def.on ~= false or off or runs[def]) and def.board ~= false and (Sniper.running or hasNumbers or off) then
            local r = runs[def]
            local why
            if off then
                why = (not reading and "switched off - watching") or (#reading.items == 0 and "none listed") or nil
            else
                why = Sniper.running and Sniper.BoardWhy(def, r, reading) or nil
            end
            local g = { key = groupKey(def), order = i, tiles = {} }
            -- A skipped item: no tile (2.8.12, Sniper.HideSkipped) - an
            -- EXACT target's none at all, a word search's not that item's.
            local skipGone = false
            local function add(item, kept)
                if skipHidden(def, item and item.key or nil) then
                    skipGone = true
                    return
                end
                local tile = { def = def, index = i, item = item, kept = kept, at = reading and reading.at, run = r,
                    sell = def.sell and true or false, why = why, groupKey = g.key, watching = off or nil,
                    group = broad(def) and Sniper.Describe(def) or nil }
                if def.sell then
                    tile.itemID = Sniper.SellItem(def)
                    tile.held = Sniper.InBags(tile.itemID)
                    tile.min = tonumber(def.minPrice)
                elseif item and item.max ~= nil then
                    tile.max, tile.maxWhy = item.max, item.maxWhy
                else
                    local ok, max, mwhy = pcall(Sniper.FindMax, def, item and item.key.itemID, item and item.key.itemSuffix)
                    tile.max = ok and max or nil
                    tile.maxWhy = ok and mwhy or nil
                end
                tile.under = off and 0 or Sniper.UnderCount(def, item)
                -- (2.8.13) Under its price on the tile, not taken: why (hover).
                if not off and not def.sell then tile.heldWhy = Sniper.TileHeldWhy(tile) end
                tile.key = Sniper.TileKey(tile)
                if Sniper.boardHidden[tile.key] then
                    -- Something to buy brings it back.
                    if tile.under > 0 then Sniper.boardHidden[tile.key] = nil else return end
                end
                g.tiles[#g.tiles + 1] = tile
            end
            local chosen = boardPick(def, reading)
            if #chosen == 0 then add(nil) end
            for _, c in ipairs(chosen) do add(c.item, c.kept) end
            local id = targetItem(def)
            -- (A target whose tile is hidden as skipped covers no watched
            -- item: that one keeps its own tile.)
            if id and not covers[id] and not (skipGone and #g.tiles == 0) then covers[id] = g end
            if #g.tiles > 0 then groups[#groups + 1] = g end
        end
    end
    -- Watched items: one tile each, never anything to buy.
    local n = #Sniper.State().targets
    for j, e in ipairs(Sniper.WatchList()) do
        local cg = not e.suffix and covers[e.itemID]
        if cg then
            for _, t in ipairs(cg.tiles) do t.alsoWatched = true t.watchEntry = e end
        else
            local def = Sniper.WatchDef(e)
            local reading = Sniper.board[def]
            local g = { key = groupKey(def), order = n + j, tiles = {} }
            local tile = { def = def, watch = true, entry = e, item = reading and reading.items[1] or nil,
                at = reading and reading.at, under = 0, itemID = e.itemID, groupKey = g.key,
                why = (not reading) and "looked at while GO is on" or (#reading.items == 0 and "none listed") or nil }
            tile.key = Sniper.TileKey(tile)
            g.tiles[1] = tile
            groups[#groups + 1] = g
        end
    end
    -- Your order (ARRANGE); the rest after, as they come.
    local rank = {}
    for i, k in ipairs(Sniper.BoardOrder()) do rank[k] = rank[k] or i end
    table.sort(groups, function(a, b)
        local ra, rb = rank[a.key] or math.huge, rank[b.key] or math.huge
        if ra ~= rb then return ra < rb end
        return a.order < b.order
    end)
    local out = {}
    for _, g in ipairs(groups) do
        for _, t in ipairs(g.tiles) do out[#out + 1] = t end
    end
    return out
end

------------------------------------------------------------- SELL looks

--- A SELL target's waiting finds, dropped (a new reading replaces them).
local function dropSell(r)
    for i = #Sniper.sellQueue, 1, -1 do
        if Sniper.sellQueue[i].run == r then table.remove(Sniper.sellQueue, i) end
    end
end
Sniper.DropSell = dropSell

--- A look's answer for a SELL target: the item's lowest price and how many
--- are up. At or over your minimum, with some in your bags, its listings
--- are searched - who's cheapest, you or someone else, and the price under
--- them (SELL FINDS below). Unchanged since the last search: searched again
--- only every SELL_RECHECK seconds, so a waiting find never goes stale.
local function readSell(r, results)
    local def = r.def
    local g
    for _, row in ipairs(results) do
        if row.itemKey and row.minPrice and Sniper.Matches(def, row.itemKey) then g = row break end
    end
    -- None listed: nothing to price from.
    if not g then
        r.sellLook = { at = now() }
        dropSell(r)
        return
    end
    r.sellLook = { price = g.minPrice, qty = g.totalQuantity or 0, at = now() }
    local key = g.itemKey
    r.sellKey = key
    -- Under your minimum (someone else's, or yours): nothing to post.
    if g.minPrice < (tonumber(def.minPrice) or math.huge) then
        dropSell(r)
        return
    end
    if Sniper.SellLeft(r) < 1 then return end
    -- Watch only: the reading only, no search.
    if Sniper.WatchOnly() then return end
    local was = r.sellSeen
    local qty = g.totalQuantity or 0
    if was and was.price == g.minPrice and was.qty == qty and now() - was.at < Sniper.SELL_RECHECK then return end
    Sniper.sellOwner[A.KeyId(key)] = r
    if key.itemID then Sniper.sellOwner[key.itemID] = r end
    push(Sniper.stats.searches)
    requestSearch(key, true)
    r.sellSeen = { price = g.minPrice, qty = qty, at = now() }
end

--- One target's part of a look (a look of its own, or its rows of a batch
--- look) - read the same way either way.
local function readLook(r, results)
    local def = r.def
    boardNote(def, results)
    -- A watched item - or a switched-off target shown as watching
    -- (Parzival 11-15): the board's reading only - never a find.
    if def.watch or r.watch then return end
    if def.sell then
        readSell(r, results)
        return
    end
    -- Upgrades for my alts: each item is checked against your alts once a
    -- run (a few new ones per look; the rest wait for the next look).
    local budget = def.forAlts and { n = ALT_CHECKS } or nil
    local watchOnly = Sniper.WatchOnly()
    for _, g in ipairs(results) do
        -- On the skip list (2.8.12): not priced at all - never searched or
        -- bought either way. (A name not loaded yet goes on: the search's
        -- answer and the purchase check again.)
        if not (g.itemKey and skipped(g.itemKey) == true) then
            local max, sell, preShop = Sniper.MaxFor(def, g.itemKey and g.itemKey.itemID, g.itemKey and g.itemKey.itemSuffix)
            -- Cheapest first: for a fixed price nothing after the first
            -- over-price group matters. An under-vendor (or under-DE) target's
            -- limit is each item's own, so every group is looked at.
            if not byValue(def) and (not g.minPrice or g.minPrice > max) then break end
            local qtyAll = g.totalQuantity or 0
            -- Under vendor: at most this much profit even if every one went at
            -- the lowest price - too little, and it isn't searched at all.
            local worth = max and g.minPrice and g.minPrice <= max
                and profitOK(def, sell, qtyAll, g.minPrice * qtyAll)
            -- Another item that only shares words with an EXACT target: skipped.
            -- Cloth or ore resting after failing again and again: not looked
            -- at (or remembered) until the rest is over.
            local rest = g.itemKey and Sniper.fails[g.itemKey.itemID]
            local resting = rest and rest.rest and now() < rest.rest
            -- HELD BACK (2.8.13, Yugitoe / a CurseForge user 11-22): under
            -- the price on its tile but not searched - why (the tile's hover;
            -- the LOG once an item a run).
            if not watchOnly and max and g.minPrice and g.minPrice <= max and g.itemKey and skipped(g.itemKey) ~= true
                and Sniper.Matches(r.def, g.itemKey) and wordsMatch(r.def, g.itemKey) then
                local hwhy
                if resting then
                    hwhy = "resting a few seconds after " .. FAIL_LIMIT .. " purchases of it failed"
                elseif not worth then
                    hwhy = "not enough profit in one purchase (MIN PROFIT)"
                elseif not Sniper.SellsOK(def, g.itemKey.itemID, g.itemKey.itemSuffix) then
                    hwhy = "SELLS AT LEAST: it doesn't sell enough (or its test buys are used up)"
                end
                if hwhy then Sniper.NoteHeld(g.itemKey.itemID, hwhy, g.itemKey, true) end
            end
            -- On the skip list: never searched. (A name not loaded yet is
            -- searched; the purchase checks again.)
            -- Upgrades for my alts: last, only gear one of them could still use
            -- (can't tell yet: not remembered as seen, the next look asks again).
            -- Priced right but not this target's (category, rarity, level): a
            -- LOG line once a run says why it isn't bought.
            if worth and not resting and g.itemKey and Sniper.ExactName(r.def, g.itemKey) then
                Sniper.NoteMismatch(r.def, g.itemKey, g.minPrice)
            end
            -- MONEY SAFETY (2.8.6): priced right but a shop sells it for as
            -- little or less - not searched; a LOG line once a run says so.
            if preShop and not worth and g.minPrice and not resting and g.itemKey and skipped(g.itemKey) ~= true
                and Sniper.Matches(r.def, g.itemKey) and wordsMatch(r.def, g.itemKey) then
                Sniper.NoteShopSkip(def, g.itemKey, g.minPrice, preShop)
            end
            if worth and not resting and skipped(g.itemKey) ~= true
                and Sniper.SellsOK(def, g.itemKey and g.itemKey.itemID, g.itemKey and g.itemKey.itemSuffix)
                and Sniper.Matches(r.def, g.itemKey) and wordsMatch(r.def, g.itemKey)
                and (not def.forAlts or pickAlt(altFitFor(g.itemKey, nil, budget)) ~= nil) then
                local id = A.KeyId(g.itemKey)
                -- (2.8.12: a stackable's PASS that's run out forgets its
                -- "already searched" mark - searched again now.)
                if Sniper.passed.commodities[g.itemKey.itemID] then Sniper.PassedAt(g.itemKey.itemID) end
                local was = Sniper.seen[id]
                local qty = g.totalQuantity or 0
                -- New, cheaper, or more of them: search it. Unchanged: skip, it
                -- was already searched and what it had is queued or bought.
                -- Watch only: no searches at all - the look's reading lights
                -- the tile (Parzival 11-14).
                if not watchOnly and (not was or g.minPrice < was.price or qty > was.qty) then
                    Sniper.owner[id] = Sniper.owner[id] or r
                    -- FIND INFO (Parzival 11-19): what a look found, until the
                    -- search says how many are under the limit ("qty checking").
                    Sniper.checking[id] = { key = g.itemKey, unit = g.minPrice, run = Sniper.owner[id], maxUnit = max,
                        at = now(), qtyUnknown = true }
                    push(Sniper.stats.searches)
                    requestSearch(g.itemKey, not was or g.minPrice < was.price)
                end
                if not watchOnly then Sniper.seen[id] = { price = g.minPrice, qty = qty } end
            end
        end
    end
end
Sniper.ReadLook = readLook   -- (tests)

--- A batch look's rows for one of its targets: that item's, cheapest first.
local function batchRows(e, results)
    local rows = {}
    local suffix = e.key.itemSuffix or 0
    for _, g in ipairs(results) do
        local k = g.itemKey
        if k and k.itemID == e.itemID and (k.itemSuffix or 0) == suffix then rows[#rows + 1] = g end
    end
    table.sort(rows, function(a, b) return (a.minPrice or math.huge) < (b.minPrice or math.huge) end)
    return rows
end
Sniper.BatchRows = batchRows   -- (tests)

A:On("BROWSE_UPDATED", function(results, full)
    local b = Sniper.browsing
    if not Sniper.running or A.Browse.owner ~= "snipe" then return end
    if not b then
        -- The late answer to a look we stopped waiting for: thrown away.
        Sniper.staleBrowse = nil
        return
    end
    Sniper.browsing = nil
    answerRequest(b.req)
    -- How long a look takes, for SPEED's rest (smoothed).
    local took = now() - (b.at or now())
    if took > 0 and took < (b.batch and Sniper.BATCH_TIMEOUT or BROWSE_TIMEOUT) then
        Sniper.lookTime = Sniper.lookTime and (Sniper.lookTime * 0.8 + took * 0.2) or took
    end
    Sniper.lookDone = now()
    if b.batch then
        -- Each row to its target(s), read as that target's own look.
        Sniper.batchMisses = 0
        for _, e in ipairs(b.batch) do readLook(e.run, batchRows(e, results)) end
    else
        readLook(b.run, results)
    end
    A:Fire("SNIPER_BOARD")
    step()
end)

A:On("BROWSE_FAILED", function()
    if not Sniper.running then return end
    -- A batch look refused: counts as one with no answer.
    local b = Sniper.browsing
    if b then answerRequest(b.req, "refused") end
    if b and b.batch then
        batchMiss("the game refused a look at several items, " .. Sniper.BATCH_MISSES .. " times in a row")
    end
    Sniper.browsing = nil; Sniper.lookDone = now()
end)

------------------------------------------------------------------ Finds

--- The fewest one purchase may bring (MIN STACK, Bruno 11-11): 1 unless
--- set - and never more than HOW MANY still wants, so a target can finish.
function Sniper.MinBuy(def, qtyLeft)
    local m = tonumber(def and def.minQty) or 1
    if m < 1 then m = 1 end
    -- Never over MAX STACK (a min over the max could never buy).
    local mx = Sniper.MaxBuy(def)
    if mx and m > mx then m = mx end
    if qtyLeft and qtyLeft < m then m = math.max(1, qtyLeft) end
    return m
end

--- The most one purchase may bring (MAX STACK, zen__zo 11-25), or nil for
--- no limit. Unlike HOW MANY it never stops the target: a stackable is
--- bought this many at a time (spin again for more), and a gear or bag
--- listing holding more than this is left alone.
function Sniper.MaxBuy(def)
    local m = tonumber(def and def.maxStack)
    if not m or m < 1 then return nil end
    return math.floor(m)
end

--- How good a find is: its price as a share of the most its target would
--- pay each (0.3 = 70% under the limit). nil: the limit isn't known.
function Sniper.FindShare(e)
    local max = e and tonumber(e.maxUnit)
    local unit = e and tonumber(e.unit)
    if not (max and max > 0 and unit) then return nil end
    return unit / max
end

--- Does the sniper know how many this find brings? A find always comes
--- from a search of the item (a look only says an item is worth
--- searching), so it normally does - but a find without a known count
--- (`qtyUnknown`, or no qty at all) is never ranked by a total.
function Sniper.FindQtyKnown(e)
    return type(e) == "table" and not e.qtyUnknown and tonumber(e.qty) ~= nil
end

--- WHICH FIND COMES FIRST (Parzival 11-19), Auction » Sniper:
---   "target" (default): your target list's order - the arrows on the
---       Sniper tab are each target's priority; finds of one target go
---       best deal first.
---   "deal": the best deal first - the furthest under its limit
---       (JackaMok 11-19), then the bigger saving, then the cheaper.
---   "cheap": the cheapest each first (the order before 2.8.10).
Sniper.FIND_ORDERS = { target = true, deal = true, cheap = true }
function Sniper.FindOrder()
    local m = A.Get and A.Get("sniper.findOrder", "target")
    return Sniper.FIND_ORDERS[m] and m or "target"
end

--- The order finds are offered (and bought) in - see Sniper.FindOrder.
--- Only the order changes: every money check is made again on each find
--- at the wheel (tryBuy). One item's listings (one limit for all of them)
--- stay together and go cheapest first; the item is placed by its
--- cheapest listing. A find whose limit isn't known goes after the ones
--- of the same target whose is. The saving is the whole find's (the
--- price under the limit times how many) - or, when any find's count
--- isn't known, the saving each, for all of them alike.
local function sortQueue()
    local mode = Sniper.FindOrder()
    local rank = {}
    for i, t in ipairs(Sniper.State().targets) do rank[t] = i end
    local perUnit = false
    for _, e in ipairs(Sniper.queue) do
        if not Sniper.FindQtyKnown(e) then perUnit = true break end
    end
    -- One group per item and limit (and target), placed by its cheapest.
    local groupOf, groups = {}, {}
    for _, e in ipairs(Sniper.queue) do
        local r = e.run and (rank[e.run.def] or (e.run.newDef and rank[e.run.newDef])) or math.huge
        local item = e.keyId or (e.key and A.KeyId(e.key)) or ("c" .. tostring(e.itemID))
        local id = tostring(item) .. "|" .. tostring(e.maxUnit) .. "|" .. tostring(r)
        local g = groups[id]
        if not g then
            g = { id = id, rank = r }
            groups[id] = g
        end
        groupOf[e] = g
        local u = tonumber(e.unit) or math.huge
        if not g.unit or u < g.unit then
            g.unit = u
            g.share = Sniper.FindShare(e) or math.huge
            local max = tonumber(e.maxUnit)
            local each = (max and e.unit) and (max - e.unit) or 0
            g.saving = perUnit and each or each * (tonumber(e.qty) or 1)
        end
    end
    local function deal(a, b)
        if a.share ~= b.share then return a.share < b.share end
        if a.saving ~= b.saving then return a.saving > b.saving end
        return nil
    end
    local function before(a, b)   -- groups: true / false, nil = tie
        if mode == "cheap" then
            if a.unit ~= b.unit then return a.unit < b.unit end
            if a.rank ~= b.rank then return a.rank < b.rank end
            return deal(a, b)
        elseif mode == "deal" then
            local d = deal(a, b)
            if d ~= nil then return d end
            if a.unit ~= b.unit then return a.unit < b.unit end
            if a.rank ~= b.rank then return a.rank < b.rank end
            return nil
        end
        if a.rank ~= b.rank then return a.rank < b.rank end
        local d = deal(a, b)
        if d ~= nil then return d end
        if a.unit ~= b.unit then return a.unit < b.unit end
        return nil
    end
    table.sort(Sniper.queue, function(a, b)
        local ga, gb = groupOf[a], groupOf[b]
        if ga ~= gb then
            local o = before(ga, gb)
            if o ~= nil then return o end
            return ga.id < gb.id
        end
        local ua, ub = tonumber(a.unit) or math.huge, tonumber(b.unit) or math.huge
        if ua ~= ub then return ua < ub end
        return tostring(a.auctionID or "") < tostring(b.auctionID or "")
    end)
end
Sniper.SortQueue = sortQueue
-- A new "Which find comes first": what's waiting is put in that order now.
if F.Registry and F.Registry.On then
    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        if moduleKey ~= nil and moduleKey ~= "auction" then return end
        if path ~= nil and path ~= "sniper.findOrder" then return end
        if #Sniper.queue > 1 then
            sortQueue()
            A:Fire("SNIPER_CHANGED")
        end
    end)
end

-- A find waits for your next wheel notch, so the sound goes off when
-- something is FOUND (at most every 1.5 s), not only when it's bought.
local lastAlert = 0
------------------------------------------------------------- Bought list

-- BOUGHT (user_m7uims 11-13: "a persistent 'bought this session' list
-- until manually cleared ... I have no idea what I bought in aggregate
-- today"). Sniper.last is this character's saved list - kept through
-- closing the AH and reloads, until CLEAR - newest first, the last 500.
function Sniper.Bought()
    local c = A.CharDB()
    if type(c.bought) ~= "table" then
        c.bought = {}
        -- Anything bought before the saved list existed (this session).
        for i, e in ipairs(Sniper.last or {}) do c.bought[i] = e end
    end
    Sniper.last = c.bought
    return c.bought
end

function Sniper.ClearBought()
    wipe(Sniper.Bought())
    A:Fire("SNIPER_CHANGED")
end

--- Totals per item since the last CLEAR, most spent first:
--- { { name, itemID, qty, cost, each }, ... }, and the grand total.
function Sniper.BoughtTotals()
    local by, out, total = {}, {}, 0
    for _, e in ipairs(Sniper.Bought()) do
        local k = e.itemID or e.name or "?"
        local t = by[k]
        if not t then
            t = { name = e.name, itemID = e.itemID, qty = 0, cost = 0, first = e.at, last = e.at }
            by[k] = t
            out[#out + 1] = t
        end
        t.qty = t.qty + (e.qty or 1)
        t.cost = t.cost + (e.cost or 0)
        if e.at and (not t.first or e.at < t.first) then t.first = e.at end
        total = total + (e.cost or 0)
    end
    for _, t in ipairs(out) do t.each = t.qty > 0 and math.floor(t.cost / t.qty + 0.5) or 0 end
    table.sort(out, function(a, b) return a.cost > b.cost end)
    return out, total
end

------------------------------------------------------------------ The log

-- What the sniper found, bought and missed (Sucette 11-13: "I am missing a
-- log"). Newest first, the last 200, kept per character across reloads:
-- { at, what = "found" | "bought" | "missed" | "noanswer" | "held" (2.8.13:
-- Sniper.NoteHeld) | ..., name, qty, unit (copper each), why }. LOG on the
-- Sniper tab shows it.
Sniper.LOG_MAX = 200
function Sniper.Log()
    local c = A.CharDB()
    c.sniperLog = c.sniperLog or {}
    return c.sniperLog
end
function Sniper.Note(what, name, qty, unit, why)
    local log = Sniper.Log()
    table.insert(log, 1, { at = time(), what = what, name = name or "?", qty = qty or 1,
        unit = unit and math.floor(unit + 0.5) or nil, why = why })
    for i = #log, Sniper.LOG_MAX + 1, -1 do log[i] = nil end
    A:Fire("SNIPER_LOG")
end
function Sniper.ClearLog() wipe(Sniper.Log()); A:Fire("SNIPER_LOG") end

--- "target: <its description>" for a LOG line (2.8.1: which target found
--- or bought it), or nil.
local function targetWords(def)
    if type(def) ~= "table" then return nil end
    local ok, s = pcall(Sniper.Describe, def)
    return (ok and type(s) == "string" and s ~= "") and ("target: " .. s) or nil
end
Sniper.TargetWords = targetWords

--- MONEY SAFETY (2.8.1, user_uz68hc6s0pz29n0r: 220 bought at 9s each of
--- an item named at 2s). Does this target name the item - EXACT, its full
--- name (or, while the name isn't loaded, the one item it names)?
local function namesItem(d, key)
    if not (type(d) == "table" and d.exact and key and key.itemID) or d.sell or d.watch then return false end
    if Sniper.ExactName(d, key) then return true end
    local name = itemName(key)
    -- Fail closed (Parzival 11-25): a random-suffix item's name can be
    -- the plain item's (A.KeyInfo keeps "Robe of Power" for "Robe of Power
    -- of the Eagle" when the full name didn't load), so an EXACT target
    -- naming the full name didn't count and its lower limit wasn't the cap.
    -- With the suffix's words added it counts.
    local suffix = name and tonumber(key.itemSuffix)
    local tail = suffix and suffix ~= 0 and suffixText(suffix)
    if tail and not string.find(string.lower(name), tail, 1, true)
        and norm(name .. " " .. tail) == norm(d.search) then
        return true
    end
    return name == nil and Sniper.TargetItem ~= nil and Sniper.TargetItem(d) == key.itemID
end

--- Who judges an item's results, and the most any purchase of it may cost
--- each. The first target to find an item used to judge it - a broad one
--- (a category, "Everything", or by value) could buy at its own higher
--- limit an item an EXACT target of the same run prices lower. Now a
--- running (not finished, not watching) EXACT target that names the item
--- judges it - the one with the lowest limit when several do - and no
--- purchase of it goes over the lowest limit of any target in the run
--- that names it (0 when none of their limits is known yet: not bought).
--- Returns the judging run (`r` when no exact target names it) and that
--- cap (nil: no exact target names it).
function Sniper.JudgeFor(key, r)
    if not (key and key.itemID) then return r, nil end
    local best, bestMax, cap, named
    for _, x in ipairs(Sniper.run or {}) do
        if not x.watch and namesItem(x.def, key) then
            named = true
            local ok, m = pcall(Sniper.MaxFor, x.def, key.itemID, key.itemSuffix)
            m = ok and tonumber(m) or nil
            if m and (not cap or m < cap) then cap = m end
            if not finished(x) then
                if not best or (m and (not bestMax or m < bestMax)) then best, bestMax = x, m end
            end
        end
    end
    if named and not cap then cap = 0 end
    return best or r, cap
end

local function alertFound()
    if Sniper.WatchOnly() then return end   -- watching: no ping for every find
    if GetTime() - lastAlert < 1.5 then return end
    lastAlert = GetTime()
    Sniper.PlaySound("found")
end

dropFromQueue = function(match)
    for i = #Sniper.queue, 1, -1 do
        if match(Sniper.queue[i]) then table.remove(Sniper.queue, i) end
    end
end

--- PASS (JackaMok 11-19: "the ability to skip the found item ... and go to
--- the next item that's available"): the find the wheel would offer now
--- (the first waiting - the one the live board points at) is let go,
--- with every other find of the same item waiting (2.8.11, JackaMok
--- 11-20: the next find is another item, not another listing of it). Not
--- the skip list: only those listings - an item's auctions, or a
--- stackable at those prices - and they aren't offered again this session
--- (a stackable is, once it's listed cheaper). The next find is offered
--- at once. Nothing is asked of the server.
Sniper.passed = { auctions = {}, commodities = {}, at = {} }
-- (2.8.12, Yugitoe 11-21: a stackable passed at a price stayed passed for
-- the whole session - cloth that kept being listed at that price or dearer
-- was never offered again, under the max price, until a /reload. Now a
-- stackable's pass lasts PASS_FOR seconds at most, and every GO starts with
-- nothing passed.)
Sniper.PASS_FOR = 300

--- The price a stackable was PASSed at (still in force), or nil. One whose
--- PASS_FOR is up is forgotten - with the looks' "already searched" mark,
--- so the next look searches it again.
function Sniper.PassedAt(itemID)
    local p = itemID and Sniper.passed.commodities[itemID]
    if not p then return nil end
    local at = Sniper.passed.at[itemID]
    if at and now() - at > Sniper.PASS_FOR then
        Sniper.passed.commodities[itemID], Sniper.passed.at[itemID] = nil, nil
        forgetSeen(itemID)
        return nil
    end
    return p
end

--- The find the next wheel notch offers, or nil.
function Sniper.CurrentFind()
    if not Sniper.running or (Sniper.WatchOnly and Sniper.WatchOnly()) then return nil end
    return Sniper.queue[1]
end

--- FIND INFO (Parzival 11-19): what a look found that's being searched
--- now - its count isn't known yet ("qty checking...") - the newest, or
--- nil. A search that never answers is forgotten after CHECKING_FOR.
Sniper.checking = Sniper.checking or {}
Sniper.CHECKING_FOR = 10
function Sniper.Checking()
    if not Sniper.running or (Sniper.WatchOnly and Sniper.WatchOnly()) then return nil end
    local best
    for id, c in pairs(Sniper.checking) do
        if now() - (c.at or 0) > Sniper.CHECKING_FOR then
            Sniper.checking[id] = nil
        elseif not best or (c.at or 0) > (best.at or 0) then
            best = c
        end
    end
    return best
end

--- The find, in parts for one line by the SPIN text (Parzival 11-19):
--- { name, each (copper), qty (nil: not known yet), total, target (its
--- description), checking (true: a look's, being searched) }, or nil.
--- The find the wheel offers next; nothing waiting, the look being
--- searched now.
function Sniper.FindInfo()
    local e = Sniper.CurrentFind()
    local checking = false
    if not e then
        e = Sniper.Checking()
        checking = e ~= nil
    end
    if not e then return nil end
    local key = e.key or (e.itemID and { itemID = e.itemID })
    local name = (key and itemName(key)) or (e.itemID and ("item " .. e.itemID)) or "?"
    local known = not checking and Sniper.FindQtyKnown(e)
    local qty = known and tonumber(e.qty) or nil
    local each = tonumber(e.unit)
    local def = e.run and (e.run.newDef or e.run.def)
    local ok, desc = false, nil
    if type(def) == "table" then ok, desc = pcall(Sniper.Describe, def) end
    return {
        name = name, each = each, qty = qty,
        total = qty and (tonumber(e.total) or tonumber(e.buyout) or (each and each * qty)) or nil,
        target = (ok and type(desc) == "string" and desc ~= "") and desc or nil,
        checking = checking or nil, find = e,
    }
end

--- FIND INFO as one line (Parzival 11-19), or nil:
--- "Light Leather · 18c ea · x20 · 3s 60c · target: Light Leather", and
--- "qty checking..." in place of the count and total until it's known.
function Sniper.FindInfoText(info)
    info = info or Sniper.FindInfo()
    if not info then return nil end
    local dot = "  \194\183  "
    local parts = { info.name or "?" }
    if info.each then parts[#parts + 1] = A.MoneyPlain(math.floor(info.each + 0.5)) .. " ea" end
    if info.qty then
        parts[#parts + 1] = "x" .. info.qty
        if info.total then parts[#parts + 1] = A.MoneyPlain(math.floor(info.total + 0.5)) end
    else
        parts[#parts + 1] = "qty checking..."
    end
    if info.target then parts[#parts + 1] = "target: " .. info.target end
    return table.concat(parts, dot)
end

--- Which item a find is, for PASS (a CurseForge comment 11-20, JackaMok:
--- "skip to the next item tile, not the next sale of the same item"): the
--- item, and for one that doesn't stack its suffix ("of the Tiger" and "of
--- the Monkey" are different items) - a suffix not known yet goes by the
--- listing's name.
local function passId(x)
    if type(x) ~= "table" then return nil end
    if x.commodity then return "c" .. tostring(x.itemID) end
    local key = x.key or {}
    local id = key.itemID or x.itemID
    local s = tonumber(key.itemSuffix) or 0
    if s == 0 and A.SuffixOf then
        local ok, got = pcall(A.SuffixOf, id, x.link, { itemKey = key })
        s = ok and got or 0
    end
    if s == "?" then
        local get = F.API and F.API.GetItemInfo
        local ok, n = false, nil
        if get and x.link then ok, n = pcall(get, x.link) end
        s = "?" .. tostring((ok and n) or x.link or "")
    end
    return "i" .. tostring(id) .. ":" .. tostring(s)
end
Sniper.PassId = passId   -- (tests)

--- PASS's tooltip (the Sniper tab's and the live board's button).
Sniper.PASS_TIP = "Skip this item and go to the next one. Every listing of it waiting to be bought is let go (an item with a suffix: just that suffix), "
    .. "and the next find offered is a different item. Those listings aren't offered again until you press GO again; a stackable comes back once it's listed "
    .. "cheaper than the price you passed (or after " .. math.floor(Sniper.PASS_FOR / 60) .. " minutes). Not the skip list: new listings of the item still come up."

--- Pass on the current find's item: every find of it waiting goes, so the
--- next one offered is another item. Returns the find passed, or nil.
function Sniper.PassFind()
    local e = Sniper.CurrentFind()
    if not e then return nil end
    local pid = passId(e)
    local listings, qty, cheapest = 0, 0, nil
    local function same(x) return passId(x) == pid end
    for _, x in ipairs(Sniper.queue) do
        if same(x) then
            qty = qty + (tonumber(x.qty) or 0)
            if x.commodity then
                listings = listings + math.max(1, x.tiers and #x.tiers or 1)
                local p = (x.tiers and x.tiers[1] and x.tiers[1].price) or x.unit
                if p and (not cheapest or p < cheapest) then cheapest = p end
            else
                listings = listings + 1
                if x.auctionID then Sniper.passed.auctions[x.auctionID] = true end
                local u = tonumber(x.unit)
                if u and (not cheapest or u < cheapest) then cheapest = u end
            end
        end
    end
    -- A stackable: not offered again until it's listed under the cheapest
    -- price passed.
    if e.commodity and cheapest then
        Sniper.passed.commodities[e.itemID] = cheapest
        Sniper.passed.at[e.itemID] = now()
    end
    dropFromQueue(same)
    local name = itemName(e.key) or (e.itemID and itemName({ itemID = e.itemID })) or "?"
    Sniper.Note("passed", name .. " (" .. listings .. (listings == 1 and " listing)" or " listings)"),
        qty > 0 and qty or e.qty, cheapest or e.unit,
        e.commodity and "PASS - not offered again until it's listed cheaper" or "PASS - these listings aren't offered again")
    A:Fire("SNIPER_CHANGED")
    return e
end

--- Drop what can't be bought. One that only didn't fit because money was
--- still waiting on the server is searched again later (when it may fit).
function Sniper.DropDead()
    dropFromQueue(function(e)
        if e.unbuyable or finished(e.run) then
            if e.retry and e.keyId then Sniper.seen[e.keyId] = nil end
            -- HELD BACK (2.8.12): why the wheel didn't buy it.
            local why = e.whyNot or (finished(e.run) and "its target is finished") or nil
            if why and e.retry then why = why .. " - searched again later" end
            if why then Sniper.NoteHeld(e.itemID or (e.key and e.key.itemID), why, e.key) end
            return true
        end
        return false
    end)
end

--- HELD BACK (2.8.12): a search's listings no running target took - why,
--- when a target of this run names the item (nil: it isn't ours).
local function whyNoOwner(itemID, key)
    if Sniper.WatchOnly() then return nil end
    local why
    for _, r in ipairs(Sniper.run or {}) do
        local d = r.def
        if not r.watch and not d.sell and targetItem(d) == itemID then
            if not finished(r) then
                if Sniper.Matches(d, key or { itemID = itemID }) then return nil end
                why = why or "it doesn't match its target (name, category, rarity or filters)"
            else
                why = "its target is finished - " .. Sniper.DoneText(r)
            end
        end
    end
    return why
end
Sniper.WhyNoOwner = whyNoOwner   -- (tests)

A:On("ITEM_RESULTS", function(key)
    if not Sniper.running or not key then return end
    local id = A.KeyId(key)
    Sniper.checking[id] = nil
    -- The cheapest listing someone else has up (each).
    local low
    for i = 1, AH.GetNumItemSearchResults(key) or 0 do
        local res = AH.GetItemSearchResultInfo(key, i)
        if res and res.buyoutAmount and res.buyoutAmount > 0 and not res.containsOwnerItem then
            local u = res.buyoutAmount / A.ItemResultQty(res, key.itemID)
            if not low or u < low then low = u end
        end
    end
    -- 2.8.13 (Yugitoe, a CurseForge user 11-22): a live board tile's own
    -- search is the sniper's search for EVERY target that buys the item,
    -- and the target whose limit takes the listings judges them - not just
    -- the first one whose look saw it (Sniper.PickOwner).
    local r = Sniper.PickOwner(Sniper.owner[id], key, low, false, tileAsked(key.itemID, key.itemSuffix or 0))
    if r then Sniper.owner[id] = r end
    -- HELD BACK (2.8.12, Yugitoe 11-21): a way out below without a find,
    -- while someone else's listing is up, says why in the LOG.
    local function held(why)
        if low then Sniper.NoteHeld(key.itemID, why, key) end
    end
    if not r then
        local why = whyNoOwner(key.itemID, key)
        if why then held(why) end
        return
    end
    dropFromQueue(function(e) return not e.commodity and e.keyId == id end)
    -- What the target that asked calls its limit (its tile's "under"): a
    -- lower one below - MONEY SAFETY's Exact cap, a live cap - says why when
    -- that leaves nothing (2.8.13).
    local okA, askMax = pcall(Sniper.MaxFor, r.def, key.itemID, key.itemSuffix)
    askMax = okA and tonumber(askMax) or nil
    local capWhy
    -- MONEY SAFETY (2.8.1): an EXACT target that names it judges it, and
    -- nothing goes over the lowest limit a target names it at.
    local cap
    r, cap = Sniper.JudgeFor(key, r)
    if not Sniper.Matches(r.def, key) then held("it doesn't match its target (name, category, rarity or filters)") return end
    if skipped(key) == true then held("it's on the sniper's skip list") return end
    local max, sell, preShop = Sniper.MaxFor(r.def, key.itemID, key.itemSuffix)
    -- MONEY SAFETY (2.8.6): a shop sells it for as little or less (MaxFor
    -- already holds the limit under that) - the LOG says so, once a run.
    if preShop then
        local low
        for i = 1, AH.GetNumItemSearchResults(key) or 0 do
            local res = AH.GetItemSearchResultInfo(key, i)
            if res and res.buyoutAmount and res.buyoutAmount > 0 and not res.containsOwnerItem then
                local u = res.buyoutAmount / A.ItemResultQty(res, key.itemID)
                if not low or u < low then low = u end
            end
        end
        Sniper.NoteShopSkip(r.def, key, low, (cap and cap < preShop) and cap or preShop)
    end
    if not max then
        held(preShop and "a vendor sells it for as little or less - never bought at that price"
            or "no max price for it yet - the target's price rule has nothing to go by")
        return
    end
    if cap and cap < max then max = cap end
    -- (2.8.13) Lower than the limit the asking target's tile shows.
    if cap and cap >= 1 and askMax and cap < askMax then
        capWhy = "another Exact target for it pays at most " .. A.MoneyPlain(cap)
            .. " - nothing is bought over the lowest limit a target names it at"
    end
    if max < 1 then
        held(cap == 0 and "an Exact target names it, but none of their price limits is known yet" or "its max price is under 1c")
        return
    end
    -- MONEY SAFETY (2.8.3): under usual price never pays more than its
    -- share of the cheapest listing left up, and judges profit by that -
    -- an old, higher usual price can't make today's price look like a
    -- bargain (Sniper.GearLiveCap).
    if r.def.underMarket then
        local was = max
        max, sell = Sniper.GearLiveCap(r.def, key, max, sell)
        if not max or max < 1 then
            -- (2.8.13: said - its tile showed it under the usual price's limit.)
            if low and low <= was then
                held("under usual price: no listing above your limit shows it resells for more right now - not bought")
            end
            A:Fire("SNIPER_CHANGED")
            return
        end
        if max < was then
            capWhy = "under usual price: the cheapest one left up caps it at " .. A.MoneyPlain(math.floor(max)) .. " right now"
        end
    end
    if not Sniper.SellsOK(r.def, key.itemID, key.itemSuffix) then
        held("SELLS AT LEAST: it doesn't sell enough (or its test buys are used up)")
        return
    end
    local n = AH.GetNumItemSearchResults(key)
    -- Upgrades for my alts: judged again on a real listing's link (exact
    -- stats and suffix) - once per item a run.
    local fit
    if r.def.forAlts then
        local link
        for i = 1, n do
            local res = AH.GetItemSearchResultInfo(key, i)
            if res and type(res.itemLink) == "string" then link = res.itemLink break end
        end
        local f = altFitFor(key, link)
        fit = (f and pickAlt(f)) and f or nil
        if not fit then
            -- Can't tell yet: searched again on a later look.
            if f == nil then Sniper.seen[id] = nil end
            A:Fire("SNIPER_CHANGED")
            return
        end
    end
    -- Under the next price: the cheapest listing above the limit is "the
    -- next price"; none above it - nothing to call a mistake.
    local nextRef
    if r.def.underNext then
        for i = 1, n do
            local res = AH.GetItemSearchResultInfo(key, i)
            if res and res.buyoutAmount and res.buyoutAmount > 0 and not res.containsOwnerItem then
                local u = res.buyoutAmount / A.ItemResultQty(res, key.itemID)
                if u > max and (not nextRef or u < nextRef) then nextRef = u end
            end
        end
        if not nextRef then
            -- (2.8.13: said when its tile shows one under the limit.)
            if low and low <= max then
                held("under the next price: nothing is listed above your limit to compare it with - not bought")
            end
            A:Fire("SNIPER_CHANGED")
            return
        end
        -- MONEY SAFETY (2.8.1): profit judged by reselling at the real
        -- next price up when that's lower.
        sell = Sniper.NextSell(r.def, key.itemID, sell, nextRef)
    end
    local nextPct = math.max(1, math.min(99, tonumber(r.def.nextPct) or Sniper.NEXT_PCT))
    local sellsLeft = Sniper.SellsLeft(r.def, key.itemID, key.itemSuffix)
    local waiting = {}
    for _, f in ipairs(Sniper.inflight) do waiting[f.entry.auctionID] = true end
    -- Already queued (under another look): never twice. Already yours
    -- (Equinox 11-19: the game's own copy of the results still lists an
    -- auction you've just bought - bidding on it again only got "Internal
    -- auction error."): treated as gone.
    for _, e in ipairs(Sniper.queue) do
        if e.auctionID then waiting[e.auctionID] = true end
    end
    local t = now()
    -- Leave some (SkullCandyEdit's idea): the priciest of the cheap listings,
    -- this many items' worth, stay up - so the auction house keeps showing a
    -- price under the limit, others keep listing there, and the sniper buys
    -- the extras.
    local leaveIds = {}
    local leave = r.def.leave or 0
    if leave > 0 then
        -- Your own listings under the limit are already "left up"
        -- (user_m7uims 11-12: LEAVE 1 plus your own one left 2).
        for i = 1, n do
            local res = AH.GetItemSearchResultInfo(key, i)
            if res and res.containsOwnerItem and res.buyoutAmount and res.buyoutAmount > 0 then
                local qty = A.ItemResultQty(res, key.itemID)
                if res.buyoutAmount / qty <= max then leave = leave - qty end
            end
        end
    end
    if leave > 0 then
        local cheapOnes = {}
        for i = 1, n do
            local res = AH.GetItemSearchResultInfo(key, i)
            if res and res.buyoutAmount and res.buyoutAmount > 0 and not res.containsOwnerItem
                and not waiting[res.auctionID] and not wonAuction(res.auctionID)
                and not (Sniper.dead[res.auctionID] and t - Sniper.dead[res.auctionID] <= DEAD_FOR) then
                local qty = A.ItemResultQty(res, key.itemID)
                local unit = res.buyoutAmount / qty
                if unit <= max and profitOK(r.def, sell, qty, res.buyoutAmount)
                    and not altSkip(res, key.itemID, unit) then
                    cheapOnes[#cheapOnes + 1] = { id = res.auctionID, unit = unit, qty = qty }
                end
            end
        end
        table.sort(cheapOnes, function(a, b) return a.unit > b.unit end)
        local kept = 0
        for _, c in ipairs(cheapOnes) do
            if kept >= leave then break end
            leaveIds[c.id] = true
            kept = kept + c.qty
        end
    end
    local queuedNow, whyNone = false, nil
    for i = 1, n do
        local res = AH.GetItemSearchResultInfo(key, i)
        if res and res.buyoutAmount and res.buyoutAmount > 0 and not res.containsOwnerItem then
            local qty = A.ItemResultQty(res, key.itemID)
            local unit = res.buyoutAmount / qty
            local gone = Sniper.dead[res.auctionID]
            if gone and t - gone > DEAD_FOR then Sniper.dead[res.auctionID], gone = nil, nil end
            if not gone and wonAuction(res.auctionID) then gone = t end
            -- PASSed (JackaMok 11-19): not offered again.
            if not gone and Sniper.passed.auctions[res.auctionID] then gone = t end
            -- One of your other characters' listings: never bought.
            local alt = unit <= max and altSkip(res, key.itemID, unit)
            -- Doesn't fit what this target may still spend (money still
            -- waiting on the server): not queued - searched again when the
            -- money comes free (reseek), instead of round and round.
            local money, qtyLeft = room(r)
            local fits = res.buyoutAmount <= money and qty <= qtyLeft
            -- Under its price (and, under vendor, worth enough as one buy).
            local pre = unit <= max and profitOK(r.def, sell, qty, res.buyoutAmount)
                and not leaveIds[res.auctionID] and not alt
                and qty >= Sniper.MinBuy(r.def, qtyLeft)   -- MIN STACK
                and not (Sniper.MaxBuy(r.def) and qty > Sniper.MaxBuy(r.def))   -- MAX STACK
                and Sniper.DESafeOK(r.def, key.itemID, qty)
            local vendorOK = pre and qty <= Sniper.VendorSafeLeft(r.def, key.itemID)   -- vendor safety
            -- Held back by vendor safety: the LOG says why, once (Lulweeb 11-19).
            if pre and not vendorOK and not waiting[res.auctionID] and not gone then
                Sniper.NoteVendorHold(r.def, key, unit)
            end
            local cheap = vendorOK
                and (not nextRef or unit * 100 <= nextRef * nextPct)  -- under the next price
                and qty <= sellsLeft                                   -- SELLS: 2 days of sales
                and Sniper.FilterQty(r.def, key, qty, unit) >= qty     -- other addons' filters
            if cheap and not waiting[res.auctionID] and not gone and not fits then
                skipForRoom(r, id, res.buyoutAmount, unit)
            end
            if cheap and not waiting[res.auctionID] and not gone and fits then
                -- SELLS (2.8.8): what this look queues counts against it at once.
                sellsLeft = sellsLeft - qty
                waiting[res.auctionID] = true
                Sniper.queue[#Sniper.queue + 1] = {
                    auctionID = res.auctionID, buyout = res.buyoutAmount, unit = unit, qty = qty,
                    key = key, keyId = id, link = res.itemLink, run = r, fit = fit, foundAt = now(),
                    maxUnit = max,
                }
                Sniper.Note("found", itemName(key), qty, unit, targetWords(r.def) .. Sniper.BandWords(r.def, key.itemID))
                boardKeep(r.def, key, "found")
                A.RememberLink(key, res.itemLink)
                alertFound()
                queuedNow = true
            elseif unit <= max and not waiting[res.auctionID] and not whyNone then
                -- HELD BACK (2.8.12): the first one under the price not
                -- queued, and why.
                if gone then
                    whyNone = (Sniper.passed.auctions[res.auctionID] and "you PASSed that listing (offered again at the next GO)")
                        or (wonAuction(res.auctionID) and "you bought that listing already")
                        or "a purchase of that listing failed a moment ago - it's skipped for " .. DEAD_FOR .. " s"
                elseif alt then whyNone = "it's one of your other characters' listings"
                elseif leaveIds[res.auctionID] then whyNone = "LEAVE keeps it up"
                elseif not profitOK(r.def, sell, qty, res.buyoutAmount) then whyNone = "not enough profit in one purchase (MIN PROFIT)"
                elseif qtyLeft < 1 then whyNone = string.format("HOW MANY reached: %d bought", r.bought or 0)
                elseif qty < Sniper.MinBuy(r.def, qtyLeft) then whyNone = "MIN STACK: that listing holds too few"
                elseif Sniper.MaxBuy(r.def) and qty > Sniper.MaxBuy(r.def) then whyNone = "MAX STACK: that listing holds more than one buy may"
                elseif not Sniper.DESafeOK(r.def, key.itemID, qty) then whyNone = "DE SAFETY: its disenchant isn't verified"
                elseif not vendorOK then
                    local vh = Sniper.VendorHold(r.def, key.itemID)
                    whyNone = "vendor safety: " .. tostring(vh and Sniper.VENDOR_HOLD_WHY[vh] or "its vendor price isn't verified")
                elseif nextRef and unit * 100 > nextRef * nextPct then whyNone = "under the next price: not far enough under the next price up"
                elseif qty > sellsLeft then whyNone = "SELLS AT LEAST: you already hold (or are buying) about 2 days of its sales"
                elseif qty > qtyLeft then
                    whyNone = string.format("HOW MANY: only %d more wanted, that listing holds %d", qtyLeft, qty)
                elseif not fits then
                    whyNone = string.format("SPEND UP TO: %s left", A.MoneyPlain(math.max(0, math.floor(money))))
                else
                    local _, fwhy = Sniper.FilterQty(r.def, key, qty, unit)
                    whyNone = "another addon's filter: " .. tostring(fwhy or "?")
                end
            end
        end
    end
    if whyNone and not queuedNow then
        held(whyNone)
    elseif not queuedNow and low and low > max and askMax and low <= askMax then
        -- (2.8.13) Nothing under the limit that counts, yet under the one
        -- the asking target's tile shows: why.
        held(capWhy or ("its limit right now is " .. A.MoneyPlain(math.floor(max)) .. " each"))
    end
    if queuedNow then Sniper.heldLast[key.itemID] = nil end
    sortQueue()
    A:Fire("SNIPER_CHANGED")
end)

A:On("COMMODITY_RESULTS", function(itemID)
    if not Sniper.running or not itemID then return end
    for id in pairs(Sniper.checking) do
        if tonumber(id:match("^(%d+)")) == itemID then Sniper.checking[id] = nil end
    end
    local r, key
    for id, owner in pairs(Sniper.owner) do
        if tonumber(id:match("^(%d+)")) == itemID then r, key = owner, { itemID = itemID } break end
    end
    -- The cheapest one someone else has up (each).
    local low
    for i = 1, AH.GetNumCommoditySearchResults(itemID) or 0 do
        local res = AH.GetCommoditySearchResultInfo(itemID, i)
        if not res then break end
        if (res.quantity or 0) > (res.numOwnerItems or 0) and res.unitPrice then low = res.unitPrice break end
    end
    -- 2.8.13 (Yugitoe, a CurseForge user 11-22): a live board tile's own
    -- search is the sniper's search for EVERY target that buys the item,
    -- and the target whose limit takes the listings judges them - not just
    -- the first one whose look saw it (Sniper.PickOwner).
    local pick = Sniper.PickOwner(r, { itemID = itemID }, low, true, tileAsked(itemID, 0))
    if pick then
        r, key = pick, key or { itemID = itemID }
        if not Sniper.owner[A.KeyId(key)] or Sniper.owner[A.KeyId(key)] ~= pick then
            -- (Every key of the item to the same target: the purchase's
            -- answers find it whichever key they read.)
            for id in pairs(Sniper.owner) do
                if tonumber(id:match("^(%d+)")) == itemID then Sniper.owner[id] = pick end
            end
            Sniper.owner[A.KeyId(key)] = pick
        end
    end
    -- HELD BACK (2.8.12, Yugitoe 11-21): every way out below without a
    -- find, while someone else's listing is up, says why in the LOG.
    local function held(why)
        if low then Sniper.NoteHeld(itemID, why, key) end
    end
    if not r then
        local why = whyNoOwner(itemID)
        if why then held(why) end
        return
    end
    dropFromQueue(function(e) return e.commodity and e.itemID == itemID end)
    -- What the target that asked calls its limit (its tile's "under"): a
    -- lower one below - MONEY SAFETY's Exact cap, the going rate - says why
    -- when that leaves nothing (2.8.13).
    local okA, askMax = pcall(Sniper.MaxFor, r.def, itemID)
    askMax = okA and tonumber(askMax) or nil
    local capWhy
    -- MONEY SAFETY (2.8.1): an EXACT target that names it judges it, and
    -- nothing goes over the lowest limit a target names it at.
    local cap
    r, cap = Sniper.JudgeFor(key, r)
    if not Sniper.Matches(r.def, key) then held("it doesn't match its target (name, category, rarity or filters)") return end
    if skipped(key) == true then held("it's on the sniper's skip list") return end
    -- Upgrades for my alts is gear only, never cloth or ore.
    if r.def.forAlts then return end
    -- Kept failing (someone keeps beating us to it, or the price keeps
    -- jumping): rest it a while instead of trying for ever. (2.8.12: and
    -- the looks' "already searched" mark goes, so the first look after the
    -- rest searches it again - it stayed, and the same listings were never
    -- searched again that run.)
    local f = Sniper.fails[itemID]
    if f and f.rest and now() < f.rest then
        forgetSeen(itemID)
        held("resting a few seconds after " .. FAIL_LIMIT .. " purchases of it failed")
        return
    end
    local max, sell, preShop = Sniper.MaxFor(r.def, itemID)
    -- MONEY SAFETY (2.8.2): under usual price never pays more than its
    -- share of what it goes for RIGHT NOW (the listings just read), and
    -- judges profit by reselling at that - an old, higher usual price
    -- can't make the going rate look like a bargain.
    local lmax, lnet, lr, lwhy
    if r.def.underMarket and (max or preShop) then
        lr = Sniper.LiveRate(itemID)
        lmax, lnet, lwhy = usualCap(r.def, itemID, lr)
    end
    -- MONEY SAFETY (2.8.6): a shop sells it for as little or less (MaxFor
    -- already holds the limit under that) - the LOG says so, once a run.
    if preShop and not (lr and not lmax) then
        local limit = preShop
        if lmax and lmax < limit then limit = lmax end
        if cap and cap < limit then limit = cap end
        local low
        for i = 1, AH.GetNumCommoditySearchResults(itemID) do
            local res = AH.GetCommoditySearchResultInfo(itemID, i)
            if not res then break end
            if (res.quantity or 0) > (res.numOwnerItems or 0) then low = res.unitPrice break end
        end
        Sniper.NoteShopSkip(r.def, key, low, limit)
    end
    if not max then
        held(preShop and "a vendor sells it for as little or less - never bought at that price"
            or "no max price for it yet - the target's price rule has nothing to go by")
        return
    end
    if r.def.underMarket then
        if lr and not lmax then
            held(lwhy and ("under usual price: " .. lwhy) or "under usual price: its going rate right now isn't under the usual price")
            return
        end
        if lmax and lmax < max then
            max = lmax
            capWhy = "under usual price: its going rate right now (" .. A.MoneyPlain(lr) .. ") caps it at " .. A.MoneyPlain(lmax)
        end
        if lnet and sell and lnet < sell then sell = lnet end
    end
    if cap and cap < max then max = cap end
    -- (2.8.13) Lower than the limit the asking target's tile shows.
    if cap and cap >= 1 and askMax and cap < askMax then
        capWhy = "another Exact target for it pays at most " .. A.MoneyPlain(cap)
            .. " - nothing is bought over the lowest limit a target names it at"
    end
    if max < 1 then
        held(cap == 0 and "an Exact target names it, but none of their price limits is known yet" or "its max price is under 1c")
        return
    end
    if not Sniper.SellsOK(r.def, itemID) then held("SELLS AT LEAST: it doesn't sell enough (or its test buys are used up)") return end
    local qty, total, tiers, own = 0, 0, {}, 0
    local nextRef, altAt
    for i = 1, AH.GetNumCommoditySearchResults(itemID) do
        local res = AH.GetCommoditySearchResultInfo(itemID, i)
        if not res then break end
        if res.unitPrice > max then nextRef = res.unitPrice break end
        own = own + (res.numOwnerItems or 0)
        -- One of your other characters lists at this price: a purchase
        -- always takes the cheapest first, so nothing from here up can be
        -- bought without buying theirs (a tier they share with others
        -- included).
        if altSkip(res, itemID, res.unitPrice, "c" .. itemID .. ":" .. res.unitPrice) then altAt = res.unitPrice break end
        local take = res.quantity - (res.numOwnerItems or 0)
        if take > 0 then
            qty = qty + take
            total = total + take * res.unitPrice
            tiers[#tiers + 1] = { price = res.unitPrice, qty = take }
        end
    end
    -- HELD BACK: nothing under the max price - unless one of your alts'
    -- listings is in the way, or the target was saved again with a higher
    -- price while GO runs (that counts from the next GO).
    if qty == 0 then
        local said = false
        if altAt then
            held("one of your other characters lists it at " .. A.MoneyPlain(altAt) .. " - nothing at or over that is bought")
            said = true
        elseif r.newDef and nextRef then
            local ok, newMax = pcall(Sniper.MaxFor, r.newDef, itemID)
            if ok and tonumber(newMax) and nextRef <= newMax then
                held("its target was saved again with a higher price while GO runs - press GO again to buy by it")
                said = true
            end
        end
        -- (2.8.13) Nothing under the limit that counts, yet under the one
        -- the asking target's tile shows: why.
        if not said and low and low > max and askMax and low <= askMax then
            held(capWhy or ("its limit right now is " .. A.MoneyPlain(math.floor(max)) .. " each"))
        end
    end
    -- Each step below that takes the last of them says so (HELD BACK).
    local whyNone
    local function gone(why) if qty <= 0 and not whyNone then whyNone = why end end
    local had = qty
    -- All the cheap ones as listed, before any are left up or cut: what a
    -- partial purchase would resell against (Sniper.NextSettle).
    local fullTiers = {}
    for i, t in ipairs(tiers) do fullTiers[i] = { price = t.price, qty = t.qty } end
    -- Leave some: the dearest of the cheap ones stay up (see ITEM_RESULTS) -
    -- yours under the limit count as left up already.
    local leave = math.min(math.max(0, (r.def.leave or 0) - own), qty)
    for i = #tiers, 1, -1 do
        if leave <= 0 then break end
        local tier = tiers[i]
        local d = math.min(leave, tier.qty)
        tier.qty, qty, total, leave = tier.qty - d, qty - d, total - d * tier.price, leave - d
        if tier.qty <= 0 then table.remove(tiers, i) end
    end
    if had > 0 then gone("LEAVE keeps the last " .. (r.def.leave or 0) .. " under your price up") end
    -- Under the next price: only tiers at or under the share of the next
    -- price up (none above the limit: nothing to call a mistake).
    if r.def.underNext then
        local pct = math.max(1, math.min(99, tonumber(r.def.nextPct) or Sniper.NEXT_PCT))
        -- MONEY SAFETY (2.8.1): profit judged by reselling at the real
        -- next price up when that's lower.
        sell = Sniper.NextSell(r.def, itemID, sell, nextRef)
        for i = #tiers, 1, -1 do
            local tier = tiers[i]
            if not nextRef or tier.price * 100 > nextRef * pct then
                qty, total = qty - tier.qty, total - tier.qty * tier.price
                table.remove(tiers, i)
            end
        end
        if had > 0 then gone("under the next price: none is far enough under the next price up") end
    end
    -- SELLS (2 days of sales, or a test of 2) and other addons' filters:
    -- the cheapest ones, the rest stay up.
    local sellsLeft = Sniper.SellsLeft(r.def, itemID)
    local filterLeft, filterWhy = qty, nil
    if qty > 0 then filterLeft, filterWhy = Sniper.FilterQty(r.def, key, qty, total / qty) end
    local capLeft = math.min(sellsLeft, filterLeft)
    if qty > 0 and capLeft < 1 and not whyNone then
        whyNone = (sellsLeft < 1) and "SELLS AT LEAST: you already hold (or are buying) about 2 days of its sales"
            or ("another addon's filter: " .. tostring(filterWhy or "?"))
    end
    if qty > capLeft then
        local cut = qty - capLeft
        for i = #tiers, 1, -1 do
            if cut <= 0 then break end
            local tier = tiers[i]
            local d = math.min(cut, tier.qty)
            tier.qty, qty, total, cut = tier.qty - d, qty - d, total - d * tier.price, cut - d
            if tier.qty <= 0 then table.remove(tiers, i) end
        end
    end
    -- Vendor safety: an unverified price buys 2 at most in all (the
    -- cheapest ones; the rest stay up).
    local vleft = Sniper.VendorSafeLeft(r.def, itemID)
    -- Held back by vendor safety: the LOG says why, once (Lulweeb 11-19).
    if qty > 0 and vleft < 1 then
        Sniper.NoteVendorHold(r.def, key, tiers[1] and tiers[1].price)
        local vh = Sniper.VendorHold(r.def, itemID)
        whyNone = whyNone or ("vendor safety: " .. tostring(vh and Sniper.VENDOR_HOLD_WHY[vh] or "its vendor price isn't verified"))
    end
    if qty > vleft then
        local cut = qty - vleft
        for i = #tiers, 1, -1 do
            if cut <= 0 then break end
            local tier = tiers[i]
            local d = math.min(cut, tier.qty)
            tier.qty, qty, total, cut = tier.qty - d, qty - d, total - d * tier.price, cut - d
            if tier.qty <= 0 then table.remove(tiers, i) end
        end
    end
    -- Under the next price: the first one left up sets the next price
    -- (Sniper.NextSettle) - trim to what's still a deal against it.
    if qty > 0 and r.def.underNext then
        local q2, s2 = Sniper.NextSettle(r.def, itemID, fullTiers, nextRef, qty, sell)
        sell = s2
        local cut = qty - q2
        for i = #tiers, 1, -1 do
            if cut <= 0 then break end
            local tier = tiers[i]
            local d = math.min(cut, tier.qty)
            tier.qty, qty, total, cut = tier.qty - d, qty - d, total - d * tier.price, cut - d
            if tier.qty <= 0 then table.remove(tiers, i) end
        end
        if had > 0 then gone("under the next price: what's left wouldn't be a deal against the next price up") end
    end
    -- Under vendor: all of it together must make the minimum profit (the
    -- purchase may come out smaller - tryBuy checks again).
    if qty > 0 and not profitOK(r.def, sell, qty, total) then
        qty = 0
        gone("not enough profit in one purchase (MIN PROFIT)")
    end
    -- PASSed at this price (JackaMok 11-19): not offered again until it
    -- starts cheaper. (2.8.12: for PASS_FOR seconds at most - Sniper.PassedAt.)
    local passedAt = Sniper.PassedAt(itemID)
    if qty > 0 and passedAt then
        if tiers[1].price < passedAt then
            Sniper.passed.commodities[itemID], Sniper.passed.at[itemID] = nil, nil
        else
            qty = 0
            local left = math.max(0, Sniper.PASS_FOR - (now() - (Sniper.passed.at[itemID] or now())))
            gone(string.format("you PASSed it at %s - offered again once it's listed under that, in %d min, or at the next GO",
                A.MoneyPlain(math.floor(passedAt + 0.5)), math.ceil(left / 60)))
        end
    end
    local money, qtyLeft = room(r)
    -- MIN STACK: not enough of it under the price for one buy yet.
    if qty > 0 and math.min(qty, qtyLeft) < Sniper.MinBuy(r.def, qtyLeft) then
        qty = 0
        if qtyLeft < 1 then
            gone(string.format("HOW MANY reached: %d bought%s", r.bought or 0,
                ((r.waitQty or 0) + (r.heldQty or 0)) > 0 and string.format(", %d waiting on the server", (r.waitQty or 0) + (r.heldQty or 0)) or ""))
        else
            gone("MIN STACK: not enough under your price for one purchase yet")
        end
    end
    if qty > 0 and tiers[1].price > money then
        skipForRoom(r, A.KeyId(key), tiers[1].price, tiers[1].price)
        local waiting = (r.waitCost or 0) + (r.held or 0)
        whyNone = whyNone or string.format("SPEND UP TO: %s left%s", A.MoneyPlain(math.max(0, math.floor(money))),
            waiting > 0 and (" (" .. A.MoneyPlain(waiting) .. " waiting on the server)") or "")
    end
    if whyNone and not (qty > 0 and tiers[1].price <= money) then held(whyNone) end
    if qty > 0 and tiers[1].price <= money then
        Sniper.queue[#Sniper.queue + 1] = {
            commodity = true, itemID = itemID, qty = qty, total = total, unit = total / qty,
            key = key, keyId = A.KeyId(key), tiers = tiers, run = r, maxUnit = max, sell = sell, foundAt = now(),
            fullTiers = fullTiers, nextRef = nextRef,
        }
        Sniper.Note("found", itemName(key), qty, total / qty, targetWords(r.def) .. Sniper.BandWords(r.def, key.itemID))
        boardKeep(r.def, key, "found")
        Sniper.heldLast[itemID] = nil
        sortQueue()
        alertFound()
    end
    A:Fire("SNIPER_CHANGED")
end)

------------------------------------------------------------- SELL finds

--- A listing is yours: the server says so, or (with "Don't undercut your
--- own alts" on) it's one of your other characters'.
local function ownAlt(res, itemID, unit)
    local P = A.Post
    if not (P and P.TreatAltsAsMine and P.TreatAltsAsMine()) then return false end
    return Sniper.FromAlt(res, itemID, unit) and true or false
end

--- A SELL target's listings, read ({ unit, own } each). A find when the
--- cheapest is someone else's at or over your minimum and you carry some:
--- posted at your undercut under it, never under your minimum. The
--- cheapest already yours: nothing to do.
local function sellFind(r, key, itemID, rows, commodity)
    dropSell(r)
    local def = r.def
    table.sort(rows, function(a, b) return a.unit < b.unit end)
    local first = rows[1]
    r.sellLow, r.sellMine, r.sellAt = first and first.unit or nil, first and first.own or false, now()
    if not first or first.own then return end
    -- Paused (unticked) while this look was out: its reading shows, but
    -- nothing is queued to post (Wohee audit P1-1, 11-26).
    if Sniper.TargetOff(r) then return end
    local lowest = first.unit
    if lowest < (tonumber(def.minPrice) or math.huge) then return end
    local left = Sniper.SellLeft(r)
    if left < 1 then return end
    local price = Sniper.SellPrice(def, lowest)
    -- Never under the minimum (SellPrice already holds it; checked again
    -- at the post).
    if price < (tonumber(def.minPrice) or math.huge) then return end
    local qty = commodity and left or 1
    local name = itemName(key) or def.search
    Sniper.sellQueue[#Sniper.sellQueue + 1] = { sell = true, run = r, itemID = itemID, key = key,
        keyId = A.KeyId(key), price = price, lowest = lowest, qty = qty, commodity = commodity,
        name = name, at = now() }
    -- Your list's order (the arrows on the Sniper tab).
    local rank = {}
    for i, t in ipairs(Sniper.State().targets) do rank[t] = i end
    table.sort(Sniper.sellQueue, function(a, b)
        local ra = rank[a.run.def] or (a.run.newDef and rank[a.run.newDef]) or math.huge
        local rb = rank[b.run.def] or (b.run.newDef and rank[b.run.newDef]) or math.huge
        return ra < rb
    end)
    -- Logged (and the sound played) once per price, not at every recheck.
    if r.sellNoted ~= price then
        r.sellNoted = price
        Sniper.Note("found", name, qty, price, "to post")
        alertFound()
    end
end
Sniper.SellFind = sellFind   -- (tests)

-- LIVE BOARD hover: the price ladder of an item the sniper searched (its
-- own searches only - nothing extra is asked). Up to LADDER_ROWS prices.
-- Shown: LADDER_ROWS prices (an open price list grows to more on hover -
-- Parzival round 8); kept: up to LADDER_KEEP.
local LADDER_ROWS = 8
local LADDER_KEEP = 40
Sniper.LADDER_ROWS, Sniper.LADDER_KEEP = LADDER_ROWS, LADDER_KEEP
Sniper.LADDER_HOLD = 10   -- seconds an empty answer leaves the last listings up
local function noteLadder(id, rows)
    -- A refresh empties the game's results before the new ones come
    -- (Parzival 11-14: the list flashed "Lowest price only"): keep the last
    -- listings until real ones arrive - for LADDER_HOLD seconds.
    local old = Sniper.ladders[id]
    if #rows == 0 and old and #old.rows > 0 and now() - old.at < Sniper.LADDER_HOLD then return false end
    table.sort(rows, function(a, b) return a.price < b.price end)
    local out = {}
    for _, x in ipairs(rows) do
        local last = out[#out]
        if last and last.price == x.price then
            last.qty, last.own = last.qty + x.qty, last.own or x.own
        elseif #out < LADDER_KEEP then
            out[#out + 1] = { price = x.price, qty = x.qty, own = x.own }
        else
            break
        end
    end
    Sniper.ladders[id] = { at = now(), rows = out }
    -- Open price lists redraw at once (Parzival 11-17: they lagged behind,
    -- waiting for the board's next whole redraw).
    A:Fire("SNIPER_LADDER", id)
    return true
end

--- Is this item on the live board - a target's one item, a watched item,
--- or in a tile's reading? Then its searches, whoever sent them (a tile,
--- the sniper, the Market tab, Posting), update its tiles (Parzival 11-15).
local function onBoard(itemID)
    if not itemID then return false end
    for _, e in ipairs(Sniper.WatchList()) do
        if e.itemID == itemID then return true end
    end
    for _, reading in pairs(Sniper.board) do
        for _, it in ipairs(reading.items) do
            if it.key and it.key.itemID == itemID then return true end
        end
    end
    for _, t in ipairs(Sniper.State().targets) do
        if t.board ~= false and targetItem(t) == itemID then return true end
    end
    return false
end
Sniper.OnBoard = onBoard

--- Did the game send all of an item's listings (not just the first page)?
local function fullResults(itemID, key)
    local fn = key and AH.HasFullItemSearchResults or AH.HasFullCommoditySearchResults
    if type(fn) ~= "function" then return true end
    local ok, full = pcall(fn, key or itemID)
    if not ok then return true end
    return full and true or false
end

--- An item's search answer on its live board tiles (Parzival 11-15): the
--- lowest price and how many are listed, not only the price list. A whole
--- answer: exactly that count - none listed clears the price. A capped one
--- (the first page of many): at least what the tile said, marked "~"
--- (approx) until the next look. `key` nil: a commodity (the item).
local function boardFromSearch(itemID, key, lowest, count, capped)
    local t = now()
    local suffix = key and (key.itemSuffix or 0) or 0
    local function matches(k)
        if not (k and k.itemID == itemID) then return false end
        if not key then return true end
        if (k.itemSuffix or 0) ~= suffix then return false end
        local a, b = k.itemLevel or 0, key.itemLevel or 0
        return a == 0 or b == 0 or a == b
    end
    local function reread(it, k, def)
        local qty = count
        if capped then qty = math.max(it and it.qty or 0, count) end
        local new = boardReading(k, { minPrice = lowest, totalQuantity = qty }, it, t)
        new.approx = capped or nil
        if it and it.max ~= nil then
            -- (2.8.13: the limit the find check uses now - Sniper.FindMax -
            -- so the tile never calls "under" what the sniper won't take.)
            local max, why = it.max, it.maxWhy
            if def and not (def.sell or def.watch) then
                local ok, m, w = pcall(Sniper.FindMax, def, k.itemID, k.itemSuffix)
                if ok and m then max, why = m, w end
            end
            new.max, new.maxWhy = max, why
            new.under = lowest <= max
        end
        return new
    end
    local touched = false
    for def, reading in pairs(Sniper.board) do
        for i = #reading.items, 1, -1 do
            local it = reading.items[i]
            if matches(it.key) then
                touched = true
                reading.at, reading.searched = t, true
                if lowest then
                    local new = reread(it, it.key, def)
                    reading.items[i] = new
                    local kept = Sniper.boardKept[def]
                    local e = kept and kept[it.keyId]
                    if e and e.item == it then e.item = new end
                else
                    table.remove(reading.items, i)
                end
            end
        end
    end
    -- One item's tile with no reading of it yet (never looked at, or the
    -- look found none): this answer is its reading.
    local function fresh(def)
        local reading = Sniper.board[def]
        if reading then
            for _, it in ipairs(reading.items) do if matches(it.key) then return end end
            if #reading.items > 0 then return end
        end
        touched = true
        if not lowest then
            Sniper.board[def] = { at = t, items = {}, searched = true }
            return
        end
        local k = key or Sniper.knownKeys[itemID] or { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
        local new = reread(nil, k)
        if not (def.sell or def.watch) then
            local ok, m, why = pcall(Sniper.FindMax, def, itemID, suffix)
            if ok and m then new.max, new.under, new.maxWhy = m, lowest <= m, why end
        end
        Sniper.board[def] = { at = t, items = { new }, searched = true }
    end
    if suffix == 0 then
        for _, d in ipairs(Sniper.State().targets) do
            if targetItem(d) == itemID then fresh(d) end
        end
    end
    for _, e in ipairs(Sniper.WatchList()) do
        if e.itemID == itemID and (tonumber(e.suffix) or 0) == suffix then fresh(Sniper.WatchDef(e)) end
    end
    if touched then A:Fire("SNIPER_BOARD") end
    return touched
end
Sniper.BoardFromSearch = boardFromSearch   -- (tests)

A:On("ITEM_RESULTS", function(key)
    if not key then return end
    tileAnswered(key.itemID, key.itemSuffix or 0)
    local id = A.KeyId(key)
    local sellR = Sniper.sellOwner[id]
    if not (Sniper.owner[id] or sellR or Sniper.ladderWant[id] or Sniper.ladderWant[key.itemID] or onBoard(key.itemID)) then return end
    answerSearch(key.itemID)
    local rows, ladder = {}, {}
    local lowest, count = nil, 0
    for i = 1, (AH.GetNumItemSearchResults(key) or 0) do
        local res = AH.GetItemSearchResultInfo(key, i)
        if res and res.buyoutAmount and res.buyoutAmount > 0 then
            local qty = A.ItemResultQty(res, key.itemID)
            local unit = res.buyoutAmount / qty
            local own = res.containsOwnerItem and true or false
            local avail = A.ItemResultAvail(res, key.itemID)
            ladder[#ladder + 1] = { price = unit, qty = avail, own = own }
            if sellR then rows[#rows + 1] = { unit = unit, own = own or ownAlt(res, key.itemID, unit) } end
            if not lowest or unit < lowest then lowest = unit end
            count = count + avail
        end
    end
    local full = fullResults(key.itemID, key)
    -- (An empty first page that isn't the whole answer, or one the last
    -- listings are kept over: not a reading.)
    if noteLadder(id, ladder) and (lowest or full) then
        boardFromSearch(key.itemID, key, lowest and math.floor(lowest + 0.5), count, lowest ~= nil and not full)
    end
    if sellR and Sniper.running then
        sellFind(sellR, key, key.itemID, rows, false)
        A:Fire("SNIPER_CHANGED")
    end
end)

A:On("COMMODITY_RESULTS", function(itemID)
    if not itemID then return end
    tileAnswered(itemID, 0)
    local sellR = Sniper.sellOwner[itemID]
    local mine = sellR ~= nil or Sniper.ladderWant[itemID] == true or onBoard(itemID)
    if not mine then
        for id in pairs(Sniper.owner) do
            if tonumber(id:match("^(%d+)")) == itemID then mine = true break end
        end
    end
    if not mine then return end
    answerSearch(itemID)
    local rows, ladder = {}, {}
    local lowest, count = nil, 0
    for i = 1, (AH.GetNumCommoditySearchResults(itemID) or 0) do
        local res = AH.GetCommoditySearchResultInfo(itemID, i)
        if not res then break end
        local own = (res.numOwnerItems or 0) > 0
        ladder[#ladder + 1] = { price = res.unitPrice, qty = res.quantity or 0, own = own }
        if sellR then rows[#rows + 1] = { unit = res.unitPrice, own = own or ownAlt(res, itemID, res.unitPrice) } end
        if res.unitPrice and res.unitPrice > 0 then
            if not lowest or res.unitPrice < lowest then lowest = res.unitPrice end
            count = count + (res.quantity or 0)
        end
    end
    local full = fullResults(itemID, nil)
    if noteLadder(itemID, ladder) and (lowest or full) then
        boardFromSearch(itemID, nil, lowest, count, lowest ~= nil and not full)
    end
    if sellR and Sniper.running then
        sellFind(sellR, sellR.sellKey or { itemID = itemID }, itemID, rows, true)
        A:Fire("SNIPER_CHANGED")
    end
end)

-- A broad tile's own look (GO off - Sniper.LookTile): on the board only.
A:On("BROWSE_UPDATED", function(results)
    if A.Browse.owner ~= "boardlook" then return end
    local bl = Sniper.boardLook
    if not bl then return end
    Sniper.boardLook = nil
    Sniper.tileDone = now()
    answerRequest(bl.req)
    boardNote(bl.def, results or {})
    A:Fire("SNIPER_BOARD")
end)

A:On("BROWSE_FAILED", function()
    local bl = Sniper.boardLook
    if not bl or A.Browse.owner ~= "boardlook" then return end
    Sniper.boardLook = nil
    Sniper.tileDone = now()
    answerRequest(bl.req, "refused")
end)

-- The tiles' clock: runs whenever the auction house is open, GO or not.
local tileDriver = CreateFrame("Frame")
local tileTick, sweepTick = 0, 0
tileDriver:SetScript("OnUpdate", function(_, elapsed)
    tileTick = tileTick + (elapsed or 0)
    if tileTick < 0.1 then return end
    sweepTick = sweepTick + tileTick
    tileTick = 0
    if not A.IsOpen() then return end
    Sniper.TilePump()
    if sweepTick >= 0.5 then
        sweepTick = 0
        sweepSearchLog()
    end
end)

-- The auction house closed: no held or looping tile, nothing waited on;
-- searches still logged as waiting say so.
A:On("CLOSED", function()
    Sniper.holdLook, Sniper.loopLook = nil, nil
    wipe(Sniper.loops)
    Sniper.loopTurn = 1
    wipe(Sniper.tileAsk)
    Sniper.tileSearch = nil
    if Sniper.boardLook then answerRequest(Sniper.boardLook.req, "closed") end
    Sniper.boardLook = nil
    for _, e in ipairs(Sniper.reqLog) do
        if not e.took and (isSearch(e) or e.wait) then answerRequest(e, "closed") end
    end
    Sniper.hoodPending = nil
end)

------------------------------------------------------------------ Buying

--- Cheapest-first cost of `qty` from a commodity's price tiers.
local function tierCost(entry, qty)
    local left, cost = qty, 0
    for _, t in ipairs(entry.tiers) do
        local take = math.min(left, t.qty)
        cost = cost + take * t.price
        left = left - take
        if left <= 0 then break end
    end
    return cost
end

local function waitingCost()
    local c = 0
    for _, f in ipairs(Sniper.inflight) do c = c + f.entry.buyout end
    if Sniper.commodity then c = c + Sniper.commodity.cost end
    return c
end

--- Gold the sniper never spends (copper; 0: none).
function Sniper.KeepGold()
    return math.max(0, math.floor(tonumber(A.Get("sniper.keepGold", 0)) or 0))
end

--- Try to buy one entry. Returns true when a purchase went out.
local function tryBuy(entry)
    local r = entry.run
    if finished(r) then return false end
    -- Wohee audit (sniper P1-1, 11-25): a target unticked while GO runs
    -- stopped looking, but finds it had queued could still be bought.
    -- Kept waiting (not dropped): tick it again and they can go. (11-26:
    -- the tick on its row now, also after it was saved again mid-run.)
    if Sniper.TargetOff(r) then
        entry.unbuyable, entry.retry, entry.whyNot = true, true, "its target is paused (unticked)"
        return false
    end
    -- HELD (Equinox 11-24): a HOLD in Posting's WON'T POST stops buying
    -- it too, until the hold ends. (A permanent Won't doesn't: you may be
    -- collecting what you never sell.)
    local heldID = entry.itemID or (entry.key and entry.key.itemID)
    if A.Hold and A.Hold:Has(heldID) then
        entry.unbuyable, entry.whyNot = true, "held in WON'T POST (HOLD) for " .. A.Hold.Text(A.Hold:Left(heldID)) .. " more"
        return false
    end
    -- Already yours (Equinox 11-19): the game's copy of the results still
    -- listed it, and a second bid only gets "Internal auction error."
    if not entry.commodity and wonAuction(entry.auctionID) then entry.unbuyable, entry.whyNot = true, "you bought that listing already" return false end
    -- Last check before any gold moves: still the exact item asked for.
    if not Sniper.Matches(r.def, entry.key) then entry.unbuyable, entry.whyNot = true, "it doesn't match its target any more" return false end
    -- Search words (Wohee audit sniper P1-5): every word in its name, or a
    -- name still loading waits - never bought blind.
    local words = wordsCheck(r.def, entry.key)
    if words == false then entry.unbuyable, entry.whyNot = true, "its name doesn't have the target's search words" return false end
    if words == nil then entry.unbuyable, entry.retry, entry.whyNot = true, true, "its name is still loading" return false end
    -- And not on the skip list. A name still loading: dropped for now and
    -- looked at again later, never bought blind.
    local skip = skipped(entry.key)
    if skip ~= false then
        entry.unbuyable = true
        if skip == nil then entry.retry = true else entry.whyNot = "it's on the sniper's skip list" end
        return false
    end
    -- MONEY SAFETY (2.8.1): never over the lowest limit an EXACT target of
    -- this run names the item at (checked again here, before any gold
    -- moves).
    local _, exactCap = Sniper.JudgeFor(entry.key, r)
    if exactCap and not entry.commodity and (entry.unit or math.huge) > exactCap then
        entry.unbuyable, entry.whyNot = true, "over the lowest price an Exact target names it at"
        return false
    end
    -- MONEY SAFETY (2.8.6): never as much as a shop sells it for (checked
    -- again here: the shop book may have learned a shop since the find).
    local shopCap = Sniper.ShopCap(r.def, entry.itemID or (entry.key and entry.key.itemID))
    if shopCap and (shopCap < 1 or (entry.unit or math.huge) > shopCap
        or (entry.commodity and entry.tiers and entry.tiers[1] and entry.tiers[1].price > shopCap)) then
        entry.unbuyable, entry.whyNot = true, "a vendor sells it for as little or less"
        return false
    end
    if shopCap and (not exactCap or shopCap < exactCap) then exactCap = shopCap end
    -- MONEY SAFETY (2.8.8): SELLS checked again before any gold moves,
    -- with what's being bought, waiting on the server or bought already.
    local sellsLeft = Sniper.SellsLeft(r.def, entry.itemID or (entry.key and entry.key.itemID),
        entry.key and entry.key.itemSuffix, true)
    if sellsLeft < 1 or (not entry.commodity and (entry.qty or 1) > sellsLeft) then
        entry.unbuyable, entry.whyNot = true, "SELLS AT LEAST: you already hold (or are buying) about 2 days of its sales"
        return false
    end
    local capMoney, qtyLeft = room(r)
    -- Gold you keep (sniper.keepGold, Cosanova 11-14: "trade until you are
    -- down to 30 silver" - money left for deposits): never spent.
    local keep = Sniper.KeepGold()
    local free = GetMoney() - waitingCost()
    local money = math.min(capMoney, free - keep)
    if keep > 0 and money < capMoney and not Sniper.keepNoted then
        -- Said once a run, when the reserve is what's in the way.
        local cheapest = entry.commodity and entry.unit or entry.buyout
        if cheapest and cheapest > money and cheapest <= free then
            Sniper.keepNoted = true
            A.Say("the sniper is keeping " .. A.MoneyPlain(keep) .. " (Auction settings \194\187 Sniper: Keep this much gold) - it won't spend below that.")
        end
    end
    -- The cheapest thing waiting doesn't fit what this target has left to
    -- spend (and nothing is still being confirmed): it has spent its money
    -- - only when what it really bought is what's in the way (outOfMoney:
    -- a find dearer than SPEND UP TO itself is just left, Equinox 11-19).
    -- `unit`: the price of one.
    local function capped(cost, unit)
        if cost > capMoney then
            if r.waitCost == 0 and (r.held or 0) == 0 then
                outOfMoney(r, unit or cost)
            else
                -- Only money still waiting on the server is in the way.
                entry.retry = true
            end
        end
        return false
    end

    if entry.commodity then
        if Sniper.commodity or A.Buy.pending then return false end
        -- One we let go of a moment ago may still answer: don't let its
        -- late answer be taken for this one's.
        local lh = Sniper.lateHold
        if lh and now() < lh.gateUntil then return false end
        local qty = math.min(entry.qty, qtyLeft, sellsLeft)
        -- MAX STACK: this many a purchase at most (the rest waits for the
        -- next notch - the target keeps going).
        local maxStack = Sniper.MaxBuy(r.def)
        if maxStack and qty > maxStack then qty = maxStack end
        -- MONEY SAFETY (2.8.1): its cheapest tier over that limit: not bought.
        if exactCap and entry.tiers and entry.tiers[1] and entry.tiers[1].price > exactCap then
            entry.unbuyable, entry.whyNot = true, "over the lowest price an Exact target names it at"
            return false
        end
        while qty > 0 and tierCost(entry, qty) > money do qty = qty - 1 end
        -- Cut down by the money left: still at least MIN STACK?
        if qty > 0 and qty < Sniper.MinBuy(r.def, qtyLeft) then
            entry.unbuyable, entry.whyNot = true, "MIN STACK: what the money left buys is too few"
            return false
        end
        if qty < 1 then
            entry.unbuyable = true
            entry.whyNot = (qtyLeft < 1 and "HOW MANY reached") or (sellsLeft < 1 and "SELLS AT LEAST reached")
                or (money < capMoney and "not enough gold (Keep this much gold, or money waiting on the server)") or "SPEND UP TO reached"
            if r.waitQty + (r.heldQty or 0) > 0 then entry.retry = true end
            return capped(entry.tiers[1].price)
        end
        -- Under the next price: cut down by HOW MANY or money, the ones left
        -- up set the next price (Sniper.NextSettle) - none bought at the
        -- going rate.
        local sellNow = entry.sell
        if r.def.underNext and entry.fullTiers then
            local q2
            q2, sellNow = Sniper.NextSettle(r.def, entry.itemID, entry.fullTiers, entry.nextRef, qty, entry.sell)
            if q2 < 1 or q2 < Sniper.MinBuy(r.def, qtyLeft) then
                entry.unbuyable, entry.whyNot = true, "under the next price: what fits wouldn't be a deal"
                return false
            end
            qty = q2
        end
        -- Cut down to what fits, it may no longer make the minimum profit.
        if not profitOK(r.def, sellNow, qty, tierCost(entry, qty)) then
            entry.unbuyable, entry.whyNot = true, "not enough profit in what fits (MIN PROFIT)"
            return false
        end
        -- Fail closed (Parzival 11-25): the most each may cost, for the
        -- server's quote. None known (a find without its limit, a target
        -- with no max price): Buy.lua had nothing to hold the quote to.
        local ceiling = tonumber(entry.maxUnit) or tonumber(r.def.maxPrice)
        if exactCap and (not ceiling or exactCap < ceiling) then ceiling = exactCap end
        if not (ceiling and ceiling >= 1) then
            entry.unbuyable, entry.whyNot = true, "no price limit known for it - not bought"
            return false
        end
        -- Last: is the server taking messages? (A purchase sent while it
        -- isn't is thrown away.) Not marked unbuyable - the next notch
        -- tries again.
        if not readyToBuy() then Sniper.notReady = true return false end
        -- AH-03: the server still owes an answer about a purchase let go of
        -- - one started now could be given that answer. The next notch tries.
        if A.Buy.AnswerOwed and A.Buy.AnswerOwed() then Sniper.notReady = true return false end
        local cost = tierCost(entry, qty)
        local info = A.KeyInfo(entry.key)
        Sniper.commodity = { itemID = entry.itemID, qty = qty, cost = cost, waitCost = cost, run = r,
            name = info and info.name, at = now() }
        r.waitCost, r.waitQty = r.waitCost + cost, r.waitQty + qty
        local was = A.From("Sniper")
        -- Wohee audit (AH-01, 11-25): the quote may come in up to a copper
        -- a piece over the listings we saw. maxTotal holds the quote to
        -- what this target may still spend and the gold you keep.
        -- Wohee audit (P1-1 / P1-2, 11-26): the quote comes back a moment
        -- later and is confirmed then - asked again at that moment: GO
        -- still on, not Watch only, its target still ticked. If not,
        -- nothing is confirmed (no gold moved).
        local started = A.Buy:Commodity(entry.itemID, qty, cost, info and info.name, false, ceiling,
            { maxTotal = money, stillWanted = function()
                return Sniper.running and not Sniper.WatchOnly() and not Sniper.TargetOff(r)
            end })
        A.From(was)
        -- (2.8.12: Buy.lua refused to start it - nothing went to the server,
        -- so no answer will come: let go at once instead of holding the
        -- wheel and every search for COMMODITY_BACKSTOP seconds.)
        if started == false then
            Sniper.commodity = nil
            r.waitCost, r.waitQty = math.max(0, r.waitCost - cost), math.max(0, r.waitQty - qty)
            entry.unbuyable, entry.retry = true, true
            entry.whyNot = "the purchase couldn't start (not enough gold?)"
            return false
        end
        return true
    end

    -- MAX STACK: a gear or bag listing can't be bought in part.
    local maxStackItem = Sniper.MaxBuy(r.def)
    if maxStackItem and (entry.qty or 1) > maxStackItem then
        entry.unbuyable, entry.whyNot = true, "MAX STACK: that listing holds more than one buy may"
        return false
    end
    if entry.qty > qtyLeft then
        entry.unbuyable, entry.whyNot = true, "HOW MANY: that listing holds more than is still wanted"
        if r.waitQty + (r.heldQty or 0) > 0 then entry.retry = true end
        return false
    end
    if entry.buyout > money then
        entry.unbuyable = true
        entry.whyNot = (money < capMoney) and "not enough gold (Keep this much gold, or money waiting on the server)" or "SPEND UP TO reached"
        return capped(entry.buyout, entry.unit or (entry.buyout / math.max(1, entry.qty or 1)))
    end
    -- Upgrades for my alts: who it's for, decided now - an alt already
    -- bought one of its kind this run gives way to the next best.
    if r.def.forAlts then
        local b = pickAlt(entry.fit)
        if not b then entry.unbuyable, entry.whyNot = true, "no alt needs it any more" return false end
        entry.alt, entry.altResult = b.key, b.result
        entry.altLoc, entry.altSize = entry.fit.equipLoc or "", entry.fit.size or 1
    end
    if not readyToBuy() then Sniper.notReady = true return false end
    table.insert(Sniper.inflight, { entry = entry, at = now() })
    r.waitCost, r.waitQty = r.waitCost + entry.buyout, r.waitQty + entry.qty
    Sniper.stats.bids = Sniper.stats.bids + 1
    local was = A.From("Sniper")
    AH.PlaceBid(entry.auctionID, entry.buyout)
    A.From(was)
    return true
end

--- Try to post one SELL find (from the wheel's notch - posting needs it,
--- like buying). Returns posted, and whether the find is done with
--- (posted, gone, or no good any more).
local function tryPost(e)
    local r = e.run
    local def = r.def
    if finished(r) then return false, true end
    -- Wohee audit (sniper P1-1, 11-26): unticked (paused) while its find
    -- waited - a wheel notch still posted it. Dropped, not kept: its price
    -- would be stale by the time you tick it again; its looks start afresh.
    if Sniper.TargetOff(r) then
        r.sellSeen = nil
        return false, true
    end
    -- HELD (Equinox 11-24): not posted while its hold runs.
    if A.Hold and A.Hold:Has(e.itemID) then return false, true end
    -- Never from an old reading: dropped, and its listings are searched
    -- again on the next look.
    if now() - (e.at or 0) > Sniper.SELL_STALE then
        r.sellSeen = nil
        return false, true
    end
    -- Never under your minimum.
    local min = tonumber(def.minPrice)
    if not (min and min > 0 and e.price and e.price >= min) then return false, true end
    local left = Sniper.SellLeft(r)
    if left < 1 then return false, true end
    local P = A.Post
    if not (P and P.PostSniper) then return false, true end
    -- Another post is still out (yours, in the Posting tab), or waiting
    -- on its confirm box: next notch.
    if (P.busy and GetTime() - (P.busy.at or 0) < 5) or P.pendingPost then return false, false end
    if not readyToBuy() then Sniper.notReady = true return false, false end
    local want = e.commodity and left or 1
    local was = A.From("Sniper")
    local ok, why, qty = P:PostSniper(e.itemID, e.price, e.name, want, e.key)
    A.From(was)
    if not ok then
        Sniper.Note("missed", e.name, want, e.price, why or "couldn't post")
        r.sellSeen = nil
        return false, true
    end
    Sniper.posting = { run = r, itemID = e.itemID, qty = qty or want, price = e.price, name = e.name, at = now() }
    return true, true
end
Sniper.TryPost = tryPost   -- (tests)

Sniper.TryBuy = tryBuy   -- (tests)

--- One wheel notch (or key press): buy the cheapest thing that fits. With
--- nothing waiting it does nothing - keep spinning. Nothing to buy: post
--- the first SELL find instead (buys always first).
function Sniper:Next()
    if not self.running then return end
    -- Watch only: never buys or posts, whatever is pressed.
    if Sniper.WatchOnly() then return end
    -- One purchase (or post) out at a time; the notch after its answer
    -- goes on with the next.
    if #self.inflight > 0 or self.commodity or A.Buy.pending or self.posting then
        self.stats.waitSpins = self.stats.waitSpins + 1
        return
    end
    self.notReady = false
    for i = 1, #self.queue do
        local entry = self.queue[i]
        if tryBuy(entry) then
            table.remove(self.queue, i)
            -- Ones skipped on the way can't be bought: drop them now, or
            -- they'd hold up looking after this purchase.
            Sniper.DropDead()
            A:Fire("SNIPER_CHANGED")
            return
        end
    end
    -- SELL finds, in your list's order: one post a notch.
    if not self.notReady then
        local i = 1
        while i <= #self.sellQueue do
            local e = self.sellQueue[i]
            local posted, done = tryPost(e)
            if done then table.remove(self.sellQueue, i) else i = i + 1 end
            if posted then
                Sniper.DropDead()
                A:Fire("SNIPER_CHANGED")
                return
            end
            if self.notReady then break end
        end
    end
    -- The server wasn't taking messages: keep spinning.
    if self.notReady then self.stats.waitSpins = self.stats.waitSpins + 1 end
    -- Drop what can't be bought any more, so it isn't retried forever and
    -- looking can start again once the list is empty.
    Sniper.DropDead()
    checkDone()
end

--- How long the server took to answer a purchase (shown, and saved).
local function answered(f)
    local st = Sniper.stats
    st.answer = st.answer + (now() - f.at)
    st.answers = st.answers + 1
end

--- COUNT DOWN (Wohee 11-23: "I stop a loop with 3/60 bought, next GO it
--- wants 60 again"): a purchase the server CONFIRMED takes its real
--- quantity off the target's saved HOW MANY - never below 0, and a blank
--- HOW MANY (no limit) is left alone. Called wherever r.bought goes up.
--- r.cd keeps this run's own limit where it was (qtyCap). Not for a
--- target counting your alts: its HOW MANY is what you want to hold, and
--- what it bought is counted at the next GO already. A target saved again
--- mid-run (r.newDef: the copy in your list) counts down too.
local function countDown(r, qty)
    local d = r and r.def
    qty = tonumber(qty) or 0
    if not (d and d.countDown and not d.sell and qty > 0) or countsAlts(d) then return end
    local n = tonumber(d.maxQty)
    if not n or n <= 0 then return end
    local take = math.min(n, qty)
    d.maxQty = n - take
    r.cd = (r.cd or 0) + take
    local nd = r.newDef
    if nd and nd ~= d and nd.countDown and not nd.sell then
        local m = tonumber(nd.maxQty)
        if m and m > 0 then nd.maxQty = math.max(0, m - qty) end
    end
end
Sniper.CountDown = countDown   -- (tests)

local function settle(r, cost, qty, ok, actual)
    r.waitCost = math.max(0, r.waitCost - cost)
    r.waitQty = math.max(0, r.waitQty - qty)

    if ok then
        -- What the server really charged when we know it (a stackable's
        -- quote), else what we worked out (Wohee audit AH-01, 11-25).
        cost = tonumber(actual) or cost
        r.spent, r.bought = r.spent + cost, r.bought + qty
        countDown(r, qty)
        Sniper.stats.spent = Sniper.stats.spent + cost
        Sniper.stats.bought = Sniper.stats.bought + qty
    end
end

-- itemID lets BOUGHT THIS RUN put an item on the skip list (right-click);
-- alt / altResult: bought for that alt (its cell's tooltip says so).
--- "Bought this run": the total, and the price each when more than one
--- (Bruno 11-11). Rounded to the copper.
function Sniper.BoughtMoneyText(b)
    local text = A.Money(b.cost or 0)
    local qty = b.qty or 1
    if qty > 1 and b.cost and b.cost > 0 then
        text = text .. A.ccRole("textDim") .. "  (" .. A.MoneyPlain(math.floor(b.cost / qty + 0.5)) .. " ea)|r"
    end
    return text
end

local function remember(name, qty, cost, itemID, alt, altResult, def)
    -- An unverified disenchantable item bought: counts toward the 2 that
    -- DE SAFETY "Up to 2 unverified" allows of it.
    if itemID and A.Market.DisenchantResults and A.Market.DisenchantResults(itemID)
        and not (A.Market.DEVerifiedForBuy and A.Market.DEVerifiedForBuy(itemID)) then
        local db = A.DB()
        db.deUnverBought = db.deUnverBought or {}
        db.deUnverBought[itemID] = (db.deUnverBought[itemID] or 0) + (qty or 1)
    end
    -- Bought with its vendor price never seen paid: counts toward the 2 an
    -- under-vendor target may try (vendor safety).
    if itemID and not Sniper.VendorVerified(itemID) then
        local db = A.DB()
        db.vendorUnverBought = db.vendorUnverBought or {}
        db.vendorUnverBought[itemID] = (db.vendorUnverBought[itemID] or 0) + (qty or 1)
    end
    if itemID then
        Sniper.runBought[itemID] = (Sniper.runBought[itemID] or 0) + (qty or 1)
        -- On its way by mail until the mailbox is next read (Count alts).
        local c = A.CharDB()
        c.incoming = c.incoming or {}
        c.incoming[itemID] = (c.incoming[itemID] or 0) + (qty or 1)
        -- A test buy: its sales weren't known when it was bought.
        if A.Market.SellRate and A.Market:SellRate(tostring(itemID), Sniper.SELLS_CHECKS) == nil then
            local db = A.DB()
            db.sellsTest = db.sellsTest or {}
            db.sellsTest[itemID] = (db.sellsTest[itemID] or 0) + (qty or 1)
        end
    end
    Sniper.Bought()   -- the saved list (kept until CLEAR)
    table.insert(Sniper.last, 1, { name = name or "?", qty = qty, cost = cost, itemID = itemID,
        alt = alt, altResult = altResult, at = time() })
    -- Which target bought it (2.8.1), and for which alt.
    local why = alt and ("for " .. tostring(alt)) or nil
    local tw = targetWords(def)
    if tw then why = why and (why .. " \194\183 " .. tw) or tw end
    Sniper.Note("bought", name, qty, (cost and qty and qty > 0) and cost / qty or nil, why)
    if #Sniper.last > 500 then table.remove(Sniper.last) end
    Sniper.PlaySound("bought")
end

A:On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auctionID)
    local matched = false
    for i, f in ipairs(Sniper.inflight) do
        if f.entry.auctionID == auctionID then
            table.remove(Sniper.inflight, i)
            answered(f)
            Sniper.stats.confirmed = Sniper.stats.confirmed + 1
            settle(f.entry.run, f.entry.buyout, f.entry.qty, true)
            claimAlt(f.entry)
            local info = A.KeyInfo(f.entry.key)
            remember(info and info.name, f.entry.qty, f.entry.buyout, f.entry.key and f.entry.key.itemID,
                f.entry.alt, f.entry.altResult, f.entry.run and f.entry.run.def)
            boardKeep(f.entry.run and f.entry.run.def, f.entry.key, "bought", f.entry.qty)
            matched = true
            break
        end
    end
    -- One we'd counted as missed (an error meant for something else, or no
    -- answer in time) went through after all: count what it cost, so the
    -- spending limit holds.
    local m = not matched and auctionID and Sniper.missed[auctionID]
    if m then
        Sniper.missed[auctionID] = nil
        if m.countedMissed then Sniper.stats.missed = math.max(0, Sniper.stats.missed - 1) end
        local r = m.run
        if m.held then hold(r, m.buyout, m.qty, false) m.held = false end
        r.spent, r.bought = r.spent + m.buyout, r.bought + m.qty
        countDown(r, m.qty)
        Sniper.stats.spent = Sniper.stats.spent + m.buyout
        Sniper.stats.bought = Sniper.stats.bought + m.qty
        claimAlt(m)
        local info = A.KeyInfo(m.key)
        remember(info and info.name, m.qty, m.buyout, m.key and m.key.itemID, m.alt, m.altResult, r and r.def)
        boardKeep(r and r.def, m.key, "bought", m.qty)
    end
    checkDone()
    A:Fire("SNIPER_CHANGED")
end)

-- Errors don't say which auction they're about; they answer in order, so
-- it's the oldest one still waiting. "Busy" goes back to try again;
-- anything else (nearly always "someone bought it first") is a miss, and
-- that item is searched again - the rest of its cheap listings may be gone.
A:On("AUCTION_HOUSE_SHOW_ERROR", function(err)
    local f = table.remove(Sniper.inflight, 1)
    if not f then return end
    answered(f)
    local errs = Sniper.stats.errors
    errs[tostring(err)] = (errs[tostring(err)] or 0) + 1
    settle(f.entry.run, f.entry.buyout, f.entry.qty, false)
    if err == ERR_BUSY then
        -- (After STOP - a bid kept for its answer, P1-2 - it isn't tried
        -- again: it just wasn't bought.)
        if Sniper.running then table.insert(Sniper.queue, 1, f.entry) end
    else
        Sniper.stats.missed = Sniper.stats.missed + 1
        Sniper.Note("missed", itemName(f.entry.key), f.entry.qty, f.entry.unit, "someone else bought it first")
        A.ErrNote("Sniper: a purchase was refused by the auction house: "
            .. ((A.Buy and A.Buy.ErrorText) and A.Buy.ErrorText(err) or tostring(err)),
            { item = tostring(itemName(f.entry.key) or "?") })
        Sniper.seen[f.entry.keyId] = nil
        -- That listing is gone: never queued again (a search can still show
        -- it for a moment, and it went round and round - "1 ready" for good).
        Sniper.dead[f.entry.auctionID] = now()
        -- Errors don't say which purchase they're about: hold its cost a
        -- few seconds in case it went through after all.
        f.entry.countedMissed = true
        f.entry.held, f.entry.holdUntil, f.entry.missedAt = true, now() + HOLD_ERROR, now()
        Sniper.SetMissed(f.entry)
        if Sniper.running and f.entry.key then A.Search:Request(f.entry.key, "buy", true, nil, "Sniper") end
    end
    A:Fire("SNIPER_CHANGED")
end)

--- Note a purchase we didn't hear back about, holding its cost. One auction
--- can only be bought once, so an older note for the same auction (tried
--- again after a timeout) gives its hold up to the new one - never two
--- holds for one auction, and none left behind.
function Sniper.SetMissed(entry)
    local old = Sniper.missed[entry.auctionID]
    if old and old ~= entry and old.held then
        old.held = false
        hold(old.run, old.buyout, old.qty, false)
    end
    hold(entry.run, entry.buyout, entry.qty, true)
    Sniper.missed[entry.auctionID] = entry
end

--- A cloth/ore purchase was let go after it was confirmed (Buy.gaveUp):
--- hold its cost until its late answer (or HOLD_TIMEOUT), and start no new
--- cloth/ore purchase for LATE_HOLD seconds. True when it held.
function Sniper.HoldLate(c, countedMissed)
    local g = A.Buy.gaveUp
    if not (g and g.itemID == c.itemID and now() - g.at < 2) then return false end
    local old = Sniper.lateHold
    if old then hold(old.run, old.cost, old.qty, false) end
    hold(c.run, g.cost, g.quantity, true)
    Sniper.lateHold = { run = c.run, itemID = c.itemID, cost = g.cost, qty = g.quantity,
        untilT = now() + HOLD_TIMEOUT, gateUntil = now() + LATE_HOLD, countedMissed = countedMissed }
    return true
end

--- RE-CHECK after "the price went up" (Walord 11-15): a stackable purchase
--- refused because the quote came back over the max (someone bought the
--- cheapest first) looks at THAT item again at once - a priority search
--- for buying (the queue's own: BUYING FIRST and the sniper's hold apply).
--- Its answer goes through the usual results handler (all its checks), so
--- whatever is still under the max is queued at the right count for the
--- next wheel notch. `fresh`: the client's cached listings (the very ones
--- just refused) are never taken for its answer (Query.lua). Only while
--- GO runs (not Watch only), for an item a running target still wants, not
--- while it rests after FAIL_LIMIT failures, at most once per item per
--- RECHECK_GAP seconds. True when it asked.
Sniper.RECHECK_GAP = 2
Sniper.recheckAt = {}
function Sniper.Recheck(itemID)
    itemID = tonumber(itemID)
    if not (itemID and Sniper.running and A.IsOpen()) or Sniper.WatchOnly() then return false end
    local f = Sniper.fails[itemID]
    if f and f.rest and now() < f.rest then return false end
    local r
    for id, owner in pairs(Sniper.owner) do
        if tonumber(id:match("^(%d+)")) == itemID then r = owner break end
    end
    if not r or finished(r) then return false end
    local t = now()
    local last = Sniper.recheckAt[itemID]
    if last and t - last < Sniper.RECHECK_GAP then return false end
    Sniper.recheckAt[itemID] = t
    local key = Sniper.knownKeys[itemID] or { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
    A.Search:Request(key, "buy", true, nil, "Sniper", { fresh = true })
    return true
end

A:On("PURCHASE_DONE", function(ok, itemID, _, _, _, total)
    local c = Sniper.commodity
    if not c then return end
    -- Only the answer about THIS purchase (an item purchase's "done" has no
    -- item ID, and must not end a stackable one).
    if ok and itemID ~= c.itemID then return end
    if not ok and itemID and itemID ~= c.itemID then return end
    Sniper.commodity = nil
    if ok and tonumber(total) then c.cost = total end   -- (what it really cost)
    settle(c.run, c.waitCost or c.cost, c.qty, ok, total)
    -- Given up on but confirmed: it may still go through - hold its cost.
    -- Otherwise that money is free again.
    if not ok and not Sniper.HoldLate(c, true) then reseek(c.run) end
    if ok then
        Sniper.fails[c.itemID] = nil
        remember(c.name, c.qty, c.cost, c.itemID, nil, nil, c.run and c.run.def)
        boardKeep(c.run and c.run.def, { itemID = c.itemID }, "bought", c.qty)
    else
        Sniper.stats.missed = Sniper.stats.missed + 1
        Sniper.Note("missed", c.name or itemName({ itemID = c.itemID }), c.qty, (c.cost and c.qty and c.qty > 0) and c.cost / c.qty or nil,
            (A.Buy and A.Buy.lastRefusal and GetTime() - A.Buy.lastRefusal.at < 5 and A.Buy.lastRefusal.text) or "someone else was faster, or the price changed")
        forgetSeen(c.itemID)
        local f = Sniper.fails[c.itemID] or { n = 0 }
        f.n = f.n + 1
        if f.n >= FAIL_LIMIT then f.n, f.rest = 0, now() + FAIL_REST end
        Sniper.fails[c.itemID] = f
    end
    checkDone()
    -- Refused because the price went up (Buy.lua says so for this item,
    -- never for an error): look at it again now, not at the next look.
    if not ok and A.Buy and A.Buy.priceRose == c.itemID then Sniper.Recheck(c.itemID) end
    A:Fire("SNIPER_CHANGED")
end)

-- A stackable purchase we'd given up waiting on went through after all
-- (Buy.lua): count it against its target's limit.
--- Let go of the held cost of a stackable purchase we'd given up on.
local function releaseLate(itemID)
    local h = Sniper.lateHold
    if h and (not itemID or h.itemID == itemID) then
        Sniper.lateHold = nil
        hold(h.run, h.cost, h.qty, false)
        return h
    end
end

A:On("PURCHASE_LATE_FAILED", function(itemID)
    releaseLate(itemID)
    A:Fire("SNIPER_CHANGED")
end)

A:On("PURCHASE_LATE", function(itemID, qty, cost, name)
    local held = releaseLate(itemID)
    if not itemID then return end
    -- Wohee audit (P1-2, 11-26): one the sniper let go of (held) is its
    -- own, so it's counted after STOP too. Without that hold, only while
    -- GO runs (it may be another window's purchase).
    if not (held or Sniper.running) then return end
    local r = held and held.run
    if not r then
        for id, owner in pairs(Sniper.owner) do
            if tonumber(id:match("^(%d+)")) == itemID then r = owner break end
        end
    end
    cost, qty = cost or 0, qty or 0
    if r then
        r.spent, r.bought = r.spent + cost, r.bought + qty
        countDown(r, qty)
    end
    Sniper.stats.spent = Sniper.stats.spent + cost
    Sniper.stats.bought = Sniper.stats.bought + qty
    if held and held.countedMissed then Sniper.stats.missed = math.max(0, Sniper.stats.missed - 1) end
    remember(name, qty, cost, itemID, nil, nil, r and r.def)
    if r then boardKeep(r.def, { itemID = itemID }, "bought", qty) end
    checkDone()
    A:Fire("SNIPER_CHANGED")
end)

-- A SELL post went up (Post.lua, AUCTION_HOUSE_AUCTION_CREATED): counted
-- against its target's HOW MANY, in the LOG and on the status line.
local function sellRunFor(itemID)
    for _, r in ipairs(Sniper.run or {}) do
        if r.def.sell and r.sellItem == itemID then return r end
    end
end

A:On("SNIPER_POSTED", function(itemID, qty, price, name)
    local p = Sniper.posting
    local r = (p and p.itemID == itemID and p.run) or sellRunFor(itemID)
    Sniper.posting = nil
    qty = tonumber(qty) or 0
    if r then
        r.posted = (r.posted or 0) + qty
        r.sellSeen, r.sellNoted = nil, nil
        dropSell(r)
    end
    Sniper.stats.posted = (Sniper.stats.posted or 0) + qty
    Sniper.Note("posted", name or (p and p.name), qty, price)
    Sniper.ForgetBags()
    checkDone()
    A:Fire("SNIPER_CHANGED")
end)

-- The post was turned down (Post.lua let go of it without one going up).
-- A post the server wants confirmed is still on: Blizzard's confirm box.
A:On("POST_CHANGED", function()
    local p = Sniper.posting
    local P = A.Post
    if not p or not P or P.busy or P.pendingPost then return end
    Sniper.posting = nil
    if p.run then p.run.sellSeen = nil end
    Sniper.Note("missed", p.name, p.qty, p.price, "the auction house didn't take the post")
    A:Fire("SNIPER_CHANGED")
end)

--- Where it's at, for "/ffah sniper": what (if anything) is holding it up.
function Sniper:Status()
    local t = now()
    local parts = {
        self.running and "running" or "stopped",
        "ready to buy " .. #self.queue,
        "buying " .. (#self.inflight + (self.commodity and 1 or 0)),
        "searches waiting " .. A.Search:Pending(),
    }
    if self.browsing then parts[#parts + 1] = string.format("looking %.1fs", t - self.browsing.at) end
    if self.staleBrowse then parts[#parts + 1] = "waiting out a late look" end
    if self.commodity then parts[#parts + 1] = string.format("stackable purchase %.0fs old", t - (self.commodity.at or t)) end
    if A.Buy.pending then parts[#parts + 1] = "server quote " .. (A.Buy.pending.quoted and "received" or "awaited") end
    local w = A.ThrottleWait()
    -- A moment of "busy" happens on every search; only a real wait is news.
    if w >= 1 then parts[#parts + 1] = string.format("server busy %.0fs", w) end
    if (A.throttleForced or 0) > 0 then parts[#parts + 1] = "busy overrides " .. A.throttleForced end
    local st = self.stats
    if st.answers and st.answers > 0 then
        parts[#parts + 1] = string.format("purchases answered in %.2fs on average", st.answer / st.answers)
    end
    if (st.timeouts or 0) > 0 then parts[#parts + 1] = "no answer " .. st.timeouts end
    if (st.altSkipped or 0) > 0 then parts[#parts + 1] = "skipped from your alts " .. st.altSkipped end
    local ss = A.Search.stats
    if ss and (ss.sent + ss.refreshed) > 0 then
        parts[#parts + 1] = string.format("searches: %d new, %d refreshed (%d read at once), %d answered%s, %d no answer",
            ss.sent, ss.refreshed, ss.cached, ss.answered,
            ss.answered > 0 and string.format(" in %.2fs avg", ss.answerTime / ss.answered) or "", ss.timedOut)
    end
    if self.running and Sniper.WatchOnly() then
        parts[#parts + 1] = "watching only - nothing is bought"
    elseif self.running and not self.wheelBound then
        parts[#parts + 1] = "WHEEL NOT BOUND"
    end
    if self.running and Sniper.GivingWay() then parts[#parts + 1] = "giving way to another window" end
    if self.running and Sniper.PausedForMarket() then parts[#parts + 1] = "not looking while the Market tab is open" end
    if self.running and Sniper.ActiveTile() then parts[#parts + 1] = "usual looks wait: a live board tile is looping or held" end
    if Sniper.Speed() < 100 then parts[#parts + 1] = "speed " .. Sniper.Speed() .. "%" end
    -- SELL targets (Parzival 11-14 / Walord).
    if #self.sellQueue > 0 then parts[#parts + 1] = "ready to post " .. #self.sellQueue end
    if self.posting then parts[#parts + 1] = string.format("posting %.0fs", t - (self.posting.at or t)) end
    if (st.posted or 0) > 0 then parts[#parts + 1] = "posted " .. st.posted end
    parts[#parts + 1] = Sniper.RoundText()
    -- BATCH LOOKS: on (how many items per look) or off (why).
    local on, why = Sniper.BatchOn()
    if on then
        local n = 0
        for _, r in ipairs(self.running and self.run or {}) do
            if not finished(r) and batchKey(r.def) then n = n + 1 end
        end
        for _, w in ipairs(self.running and self.watchRuns or {}) do
            if batchKey(w.def) then n = n + 1 end
        end
        parts[#parts + 1] = n >= Sniper.BATCH_MIN and string.format("batch looks: on (%d items per look)", n)
            or "batch looks: on (needs 2+ exact targets)"
    else
        parts[#parts + 1] = "batch looks: off (" .. tostring(why) .. ")"
    end
    return table.concat(parts, ", ")
end

------------------------------------------------------------------ Driver

local driver = CreateFrame("Frame")
local slow, ui = 0, 0
driver:SetScript("OnUpdate", function(_, elapsed)
    if not Sniper.running then return end
    step()
    -- Give-ups are checked ten times a second (a timer is only as quick as
    -- the check); the panel's clock still ticks twice a second.
    slow = slow + elapsed
    if slow < 0.1 then return end
    slow = 0
    ui = ui + 0.1
    -- A purchase with no answer after a while is counted as missed.
    local t, changed = now(), false
    for i = #Sniper.inflight, 1, -1 do
        local f = Sniper.inflight[i]
        if t - f.at > INFLIGHT_TIMEOUT then
            table.remove(Sniper.inflight, i)
            Sniper.stats.timeouts = Sniper.stats.timeouts + 1
            Sniper.Note("noanswer", itemName(f.entry.key), f.entry.qty, f.entry.unit, "no answer from the server (it may still go through)")
            settle(f.entry.run, f.entry.buyout, f.entry.qty, false)
            -- No answer: hold its cost, and count it if it went through.
            -- Not marked gone - a lost message leaves the listing for sale,
            -- and buying it again can't buy it twice (one auction, one
            -- buyer: a second try just gets an error).
            f.entry.held, f.entry.holdUntil, f.entry.missedAt = true, t + HOLD_TIMEOUT, t
            Sniper.SetMissed(f.entry)
            changed = true
        end
    end
    -- Held costs whose time is up: released (it most likely failed).
    for id, m in pairs(Sniper.missed) do
        if m.held and t > (m.holdUntil or 0) then
            m.held = false
            hold(m.run, m.buyout, m.qty, false)
            changed = true
        end
        if not m.held and t - (m.missedAt or t) > DEAD_FOR then Sniper.missed[id] = nil end
    end
    local h = Sniper.lateHold
    if h and t > h.untilT then releaseLate(h.itemID) changed = true end
    -- A stackable purchase that never finished (Buy.lua gives up on its
    -- side first; this is the backstop): let go, so looking and the wheel
    -- work again.
    local c = Sniper.commodity
    if c and t - (c.at or t) > COMMODITY_BACKSTOP then
        Sniper.commodity = nil
        Sniper.stats.timeouts = Sniper.stats.timeouts + 1
        settle(c.run, c.cost, c.qty, false)
        forgetSeen(c.itemID)
        local held = false
        if A.Buy.pending and A.Buy.pending.itemID == c.itemID then
            A.Buy:Cancel()
            held = Sniper.HoldLate(c, false)
        end
        if not held then reseek(c.run) end
        changed = true
    end
    -- A SELL post with no answer (or a confirm box left open): let go, so
    -- the wheel works again. A late answer still counts (SNIPER_POSTED).
    local p = Sniper.posting
    if p and t - (p.at or t) > Sniper.POST_TIMEOUT then
        Sniper.posting = nil
        if p.run then p.run.sellSeen = nil end
        Sniper.Note("noanswer", p.name, p.qty, p.price, "no answer to the post (it may still go up)")
        changed = true
    end
    if ui >= 0.5 then
        ui = 0
        A:Fire("SNIPER_TICK")
    end
    if changed then A:Fire("SNIPER_CHANGED") end
end)

-- Leaving combat with GO on: the wheel couldn't be bound during it.
local combat = CreateFrame("Frame")
combat:RegisterEvent("PLAYER_REGEN_ENABLED")
combat:SetScript("OnEvent", function()
    if Sniper.running and not Sniper.wheelBound and not Sniper.WatchOnly() then
        Sniper:BindWheel(true)
    elseif Sniper.wheelBound and (not Sniper.running or Sniper.WatchOnly()) then
        -- Stopped (or Watch only ticked) during the fight: the wheel
        -- couldn't be handed back then.
        Sniper:BindWheel(false)
    end
end)

-- Searches wait while there's anything to buy, not only while a purchase
-- is out: the server takes one message at a time, so a search sent now
-- would slow the purchase down.
A.Search.hold = function()
    return Sniper.running and Sniper:Buying()
end

-- Your listings' undercut checks wait while GO is on: the server allows
-- 100 searches a minute, and those are the sniper's. They go out when it
-- stops.
A.Search.defer = function(entry)
    -- (And Browse's stat-range look-ups - "range", SkullCandyEdit 11-14.)
    return Sniper.running and (entry.kind == "own" or entry.kind == "range")
end

-- A find whose search never got an answer: searched again next look.
A:On("SEARCH_TIMEOUT", function(key, kind)
    if Sniper.running and kind == "buy" and key then
        Sniper.seen[A.KeyId(key)] = nil
        local r = Sniper.sellOwner[A.KeyId(key)]
        if r then r.sellSeen = nil end
    end
end)

------------------------------------------------------------------ Error log

-- Short reads of the sniper and the auction house, kept with each error
-- report in core's error log (ForeverForge 2.8.0, settings » Errors &
-- reports; CHECK MY SETUP runs them too). Read-only; no names, no gold.
-- Each line is read on its own: one that fails just says so.
local function checkLine(out, fn, ...)
    local ok, text = pcall(fn, ...)
    if ok then
        if text then out[#out + 1] = tostring(text) end
    else
        out[#out + 1] = "(couldn't read: " .. tostring(text) .. ")"
    end
end

local function yn(v) return v and "yes" or "no" end

local function pathText(p)
    if p == nil then return "none" end
    if type(p) == "table" then
        local bits = {}
        for _, v in ipairs(p) do bits[#bits + 1] = tostring(v) end
        return table.concat(bits, ".")
    end
    return tostring(p)
end

--- One line per target (and per target whose item is known, how the skip
--- list and the category / rarity / level checks see it), then GO's state.
function Sniper.CheckLines()
    local out = {}
    local targets = {}
    checkLine(out, function() targets = Sniper.State().targets or {} return nil end)
    for i, t in ipairs(targets) do
        checkLine(out, function()
            return string.format("target %d: search \"%s\", on %s, max %s, exact %s, cat %s, lvl %s-%s, count alts %s, "
                .. "max qty %s, count down %s, for alts %s, sell %s",
                i, tostring(t.search or ""), yn(t.on ~= false), tostring(t.maxPrice or "none"), yn(t.exact),
                pathText(t.catPath), tostring(t.minLevel or "any"), tostring(t.maxLevel or "any"), yn(t.countAlts),
                tostring(t.maxQty or "none"), yn(t.countDown), yn(t.forAlts), yn(t.sell))
        end)
        checkLine(out, function()
            local id = Sniper.TargetItem(t)
            if not id then return nil end
            local key = { itemID = id, itemLevel = 0, itemSuffix = tonumber(t.suffix) or 0, battlePetSpeciesID = 0 }
            local skip = A.Skip and A.Skip:Catches(id, itemName(key))
            return string.format("  item %d: skip list catches it %s, in category %s, in rarity/level %s, matches %s",
                id, skip == nil and "unknown (name not loaded)" or yn(skip),
                yn(Sniper.InCategory(t, key)), yn(Sniper.InFilters(t, key)), yn(Sniper.Matches(t, key)))
        end)
    end
    if #targets == 0 then out[#out + 1] = "no sniper targets" end
    checkLine(out, function()
        return string.format("GO running %s, watch only %s, live board open %s",
            yn(Sniper.running), yn(Sniper.WatchOnly()), yn(A.LiveBoard and A.LiveBoard.IsShown and A.LiveBoard:IsShown()))
    end)
    return out
end

function Sniper.AuctionHouseLines()
    local out = {}
    checkLine(out, function() return "auction house open: " .. yn(A.IsOpen and A.IsOpen()) end)
    checkLine(out, function()
        return "Auctionator loaded: " .. yn(A.Auctionator and A.Auctionator.Available and A.Auctionator.Available())
    end)
    checkLine(out, function()
        local S = A.Search
        local bits = {}
        for _, kind in ipairs({ "buy", "board", "sell", "own", "market", "range" }) do
            local n = S:Pending(kind)
            if n > 0 then bits[#bits + 1] = kind .. " " .. n end
        end
        return "searches waiting: " .. (#bits > 0 and table.concat(bits, ", ") or "none")
    end)
    return out
end

if F.Errors and F.Errors.RegisterCheck then
    F.Errors.RegisterCheck("ForeverForge_Auction", "Sniper targets", Sniper.CheckLines)
    F.Errors.RegisterCheck("ForeverForge_Auction", "Auction house", Sniper.AuctionHouseLines)
end
