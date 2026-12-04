--[[---------------------------------------------------------------------------
    ForeverForge Auction - Market.lua

    What things are worth on YOUR auction house, for the item tooltips.

    Where the numbers come from (measured on Forever, 2026-09-28):
      - Full scan: C_AuctionHouse.ReplicateItems copies every auction (about
        72,000, all with a buyout) in about 11 s. The server allows one per
        15 minutes per Blizzard ACCOUNT, so it runs by itself when you open
        the auction house and it's due - nothing to click.
      - Browsing (our window, the Sniper) keeps the lowest price and count of
        whatever you look at current in between.

    Per item we keep:
      low    lowest buyout per item right now
      rate   the going rate: the average of the cheapest ~15% of what's
             listed. One silly cheap or dear listing can't move it, and it's
             what you'd actually have to beat to sell - listing averages
             (TSM's) drift far above what things sell for.
      qty    how many are listed
      t      when it was seen
    plus the going rate's low and high for each of the last 14 days.

    The recommendation (Vendor / Disenchant / Post on AH): the sale price
    less the 5% AH cut and the deposits of the postings that expire before
    one sells (the one that sells gets its deposit back). How many expire
    is the "Advice style" setting (Parzival 11-17, Market.LostDeposits):
    Cautious 2, Balanced from how well it sells, Optimistic and Raw
    numbers none. If that is below the vendor price, vendor it.

    Your alts (ForeverForge 2.0, Auction » Your alts): when you can't
    disenchant but an enchanter alt can (Market.AltDisenchanter), and the
    dust beats the vendor price by a margin, the recommendation is
    "Disenchant on Brandy Mae". Market.OtherFaction reads the other
    faction's book (your characters' scans there). Market:CraftValue also
    says what a craft costs out of pocket, with what your alts could mail
    you (Market.CostText).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local AH = C_AuctionHouse

local Market = {}
A.Market = Market

local SCAN_COOLDOWN = 15 * 60 + 5   -- the server's, per account, plus slack
-- How long a full scan waits for the server's first answer. 30 s was
-- plenty in the beta (the whole house came in ~11 s); since launch the
-- house is far bigger and the answer can start later - the scan gave up
-- and said "no answer from the server" (CurseForge 11-06).
local SCAN_ANSWER_WAIT = 120
local RATE_SHARE = 0.15             -- the cheapest share of listings the going rate uses
local KEEP_DAYS = 14
local AH_CUT = 0.05
local MAX_LOST_DEPOSITS = 2         -- Cautious: "sells on the third posting"
local ROWS_PER_FRAME = 500          -- measured: about 5 ms a frame
-- 2.8.15 (devzor, CurseForge 11-24: a 15-20 s freeze during an Auctionator
-- scan, gone with Auction off): the rows a frame also stop at this many
-- milliseconds. A row whose item isn't loaded yet costs far more than the
-- 5 ms measured - and more again while another addon loads the same items.
local FRAME_BUDGET_MS = 4

--- Milliseconds, for the frame budget (nil when the client has no clock).
local clockMs = type(debugprofilestop) == "function" and debugprofilestop or nil

local function now() return time() end
local function today() return math.floor(time() / 86400) end

------------------------------------------------------------------ Storage

------------------------------------------------------- Neutral auction houses

-- Booty Bay, Gadgetzan and Everlook have their own auction house, shared by
-- both factions and apart from yours - its prices are its own (Walord
-- 11-12: "we don't want to cross contaminate data"). While one of those is
-- open, every price read and written goes to a third book, "-Neutral".
-- Told by where you are when the auction house opens: no faction auction
-- house is in those zones.
local NEUTRAL_MAPS = {
    [1446] = true, [1434] = true, [1452] = true,   -- Tanaris, Stranglethorn, Winterspring (classic maps)
    [71] = true, [50] = true, [210] = true, [224] = true, [83] = true,   -- the same, modern maps
}
local NEUTRAL_PLACES = { ["gadgetzan"] = true, ["booty bay"] = true, ["everlook"] = true }
local NEUTRAL_ZONES = { ["tanaris"] = true, ["winterspring"] = true,
    ["stranglethorn vale"] = true, ["the cape of stranglethorn"] = true }

local function lower(f)
    local ok, v = pcall(f)
    if not ok or type(v) ~= "string" then return "" end
    if issecretvalue and issecretvalue(v) then return "" end
    return string.lower(v)
end

--- Are you at (or next to) a neutral auction house?
function Market.NeutralHere()
    if NEUTRAL_PLACES[lower(GetSubZoneText or function() end)]
        or NEUTRAL_PLACES[lower(GetMinimapZoneText or function() end)]
        or NEUTRAL_ZONES[lower(GetZoneText or function() end)] then
        return true
    end
    local M = C_Map
    if M and M.GetBestMapForUnit then
        local ok, id = pcall(M.GetBestMapForUnit, "player")
        local hops = 0
        while ok and id and hops < 6 do
            if NEUTRAL_MAPS[id] then return true end
            local info = M.GetMapInfo and M.GetMapInfo(id)
            id = info and info.parentMapID
            hops = hops + 1
        end
    end
    return false
end

-- Set when the auction house opens; kept a moment after it closes so the
-- last results still land in the right book.
Market.neutral = false
local closedAt = 0
function Market.Opened()
    closedAt = 0
    Market.neutral = A.Get("market.neutralBook", true) ~= false and Market.NeutralHere() or false
end
function Market.Closed()
    if not Market.neutral then return end
    local mine = GetTime()
    closedAt = mine
    C_Timer.After(3, function()
        if closedAt == mine and not A.open then Market.neutral = false end
    end)
end

--- Is the open auction house a neutral one?
function Market.IsNeutral() return Market.neutral and true or false end

------------------------------------------------------------ Realm group

-- One book per realm GROUP and faction (2.8.11, Buzzje 11-20). On Forever
-- a "realm" (CAMWOWEU5Realm3PvE) is one shard of a big world: the game
-- moves you between shards, and a book per shard started over with no
-- history each time. Every shard of a ruleset trades in one market
-- (F.RealmGroup, core - Share.lua already keyed by it), so the prices are
-- kept together: "PvE-Horde". Walord: realm + faction only, never shards.
-- Forever has also started answering GetRealmName with nothing: then the
-- group this character last used, or the one all your books are on -
-- never a book with no realm ("-Horde"). Until one is known: "Unknown",
-- folded into the real one once it is (Market.FoldBooks).
local UNKNOWN = "Unknown"
local FACTIONS = { Alliance = true, Horde = true, Neutral = true, ["?"] = true }

-- A surname taken for the realm (a core 2.9.8 test build read the realm
-- from UnitFullName, whose second value on Forever is the surname: a book
-- "Evermorn-Alliance", and Evermorn kept as this character's group) is no
-- group: such books fold into the real one. Core's F.IsSurnameRealm knows
-- every saved character's surname; an older core: this character's.
local surnameSeen = {}   -- group -> true / false, this session
local function isSurname(g)
    if type(g) ~= "string" or g == "" or g:find("^CAMWOW") then return false end
    if surnameSeen[g] ~= nil then return surnameSeen[g] end
    local yes
    if F.IsSurnameRealm then
        local ok, v = pcall(F.IsSurnameRealm, g)
        if ok then yes = v == true end
    end
    if yes == nil then
        local ok, _, surname = pcall(function() return (UnitNameUnmodified or UnitName)("player") end)
        yes = (ok and type(surname) == "string" and surname:gsub("%s+", "") == g) and true or false
    end
    surnameSeen[g] = yes
    return yes
end
Market.IsSurnameGroup = isSurname

local function usableGroup(g)
    return type(g) == "string" and g ~= "" and g ~= UNKNOWN and not g:find("^%-") and true or false
end

--- A group a book can be kept under: usable and not a surname.
local function keepGroup(g) return usableGroup(g) and not isSurname(g) end

--- A book's key split: realm part, faction. nil for a key that isn't one.
local function splitKey(k)
    if type(k) ~= "string" then return nil end
    local realm, faction = k:match("^(.*)%-([^%-]*)$")
    if realm and FACTIONS[faction] then return realm, faction end
    return nil
end
Market.SplitKey = splitKey

--- The group an older book's realm part belongs to; nil when its realm
--- wasn't known ("" or "Unknown").
local function groupOf(realm)
    if not keepGroup(realm) then return nil end
    local ok, g = pcall(function() return F.RealmGroup and F.RealmGroup(realm) or realm end)
    return (ok and usableGroup(g)) and g or realm
end
Market.GroupOf = groupOf

local cachedGroup, groupFrom   -- this session's group, and where it came from

--- Your realm group ("PvE"), then where it came from: "game", "saved" /
--- "guess" (core 2.9.8 works it out when the game won't say: F.RealmSource),
--- "character" (this character's last one), "books" (the only group your
--- books are on) or "unknown" (then "Unknown").
local function realmGroup()
    if cachedGroup then return cachedGroup, groupFrom end
    local ok, g = pcall(function() return F.RealmGroup and F.RealmGroup() or F.RealmKey() end)
    local cdb = A.CharDB()
    if ok and usableGroup(g) and not isSurname(g) then
        local okS, src = pcall(function() return F.RealmSource and F.RealmSource() end)
        src = okS and type(src) == "string" and src or "game"
        -- (A guess isn't kept: the real one may turn up this session.)
        if src == "guess" then return g, src end
        cachedGroup, groupFrom = g, src
        cdb.realmGroup = g
        return g, groupFrom
    end
    -- (Not cached: the game may still say later this session.)
    if cdb.realmGroup ~= nil and isSurname(cdb.realmGroup) then cdb.realmGroup = nil end
    if usableGroup(cdb.realmGroup) then return cdb.realmGroup, "character" end
    local db = A.DB()
    local only
    for k in pairs(type(db.market) == "table" and db.market or {}) do
        local realm = not tostring(k):find("^Backup ") and splitKey(k)
        local kg = realm and groupOf(realm)
        if kg then
            if only == nil then only = kg
            elseif only ~= kg then only = false break end
        end
    end
    if usableGroup(only) then return only, "books" end
    return UNKNOWN, "unknown"
end
Market.RealmGroup = realmGroup
Market.UNKNOWN_GROUP = UNKNOWN

--- Forget this session's group (tests; a realm the game names later).
function Market.ForgetRealm()
    cachedGroup, groupFrom = nil, nil
    surnameSeen = {}
    if F.ResetRealmCache then pcall(F.ResetRealmCache) end
end

--- One book per realm group and faction: each faction has its own auction
--- house - and one for the neutral auction houses.
local function bookKey()
    local g = realmGroup()
    if Market.neutral then return g .. "-Neutral" end
    local faction = UnitFactionGroup and UnitFactionGroup("player") or "?"
    return g .. "-" .. tostring(faction or "?")
end
Market.BookKey = bookKey

-- Which items have prices kept per suffix ("9823:14337"), per book: built
-- once from the book, then kept up as suffix prices come in.
local suffixIndex = setmetatable({}, { __mode = "k" })

local function suffixSet(book)
    local set = suffixIndex[book]
    if set then return set end
    set = {}
    for key in pairs(book.items) do
        local id = tostring(key):match("^(%d+):%-?%d+$")
        if id then set[tonumber(id)] = true end
    end
    suffixIndex[book] = set
    return set
end

--- Note a price kept under a suffix key.
local function noteSuffixKey(book, key)
    local id = tostring(key):match("^(%d+):%-?%d+$")
    if id then suffixSet(book)[tonumber(id)] = true end
end
Market.NoteSuffixKey = noteSuffixKey

-- Until 0.11.3 the full scan filed every suffix of an item under the plain
-- item (Core.lua, "Random suffixes", says why), so for an item that also
-- has prices per suffix the plain price is all of them mixed: the cheapest
-- 15% across every suffix. Once per book, those mixed prices go.
local function dropMixed(book)
    if book.suffixFix then return end
    book.days = book.days or {}
    for id in pairs(suffixSet(book)) do
        local plain = tostring(id)
        book.items[plain] = nil
        book.days[plain] = nil
    end
    book.suffixFix = 1
end

-- MONEY SAFETY (2.8.7, sageris 11-19): what other players share (AH
-- Share) may only ever make the sniper MORE careful, never pay more. Your
-- own numbers are kept apart from shared ones (Market:BuyLow and the rest,
-- below). Books saved before 2.8.7 didn't say which numbers were shared,
-- so once per book: a going rate with no full scan of yours behind it
-- (cheapAt - only your own full scans write it) is marked not yours, and
-- so are the price days of items no full scan of yours has seen.
local function trustFix(book)
    if book.trust then return end
    book.days = book.days or {}
    for _, e in pairs(book.items) do
        if type(e) == "table" and e.rate and not e.cheapAt then e.rsrc = e.rsrc or "?" end
    end
    for key, days in pairs(book.days) do
        local e = book.items[key]
        if type(days) == "table" and not (type(e) == "table" and e.cheapAt) then
            for _, v in pairs(days) do
                if type(v) == "table" and not v[7] then v[8] = 1 end
            end
        end
    end
    book.trust = 1
end

function Market.Book()
    local db = A.DB()
    db.market = db.market or {}
    if Market.EnsureFolded then Market.EnsureFolded() end
    local k = bookKey()
    db.market[k] = db.market[k] or { items = {}, days = {}, trust = 1 }
    local book = db.market[k]
    if Market.neutral then book.neutral = true end
    if not book.suffixFix then dropMixed(book) end
    if not book.trust then trustFix(book) end
    return book
end

--- The other faction's price for an item, from a scan one of your
--- characters there made (plan AH-24): entry ({ low, rate, qty, t }),
--- that faction's name ("Horde"), and who shared it (AH Share's e.src) when
--- it came from another player, not your alts' own scan. nil when none of
--- your characters on the other side ever scanned it - the book is never
--- made here.
function Market.OtherFaction(key)
    local mine = UnitFactionGroup and UnitFactionGroup("player")
    local other = (mine == "Alliance" and "Horde") or (mine == "Horde" and "Alliance") or nil
    if not other then return nil end
    local db = A.DB()
    if Market.EnsureFolded then Market.EnsureFolded() end
    local book = type(db.market) == "table" and db.market[(realmGroup()) .. "-" .. other]
    local e = type(book) == "table" and type(book.items) == "table" and book.items[key]
    if type(e) ~= "table" or not (e.low or e.rate) then return nil end
    return e, other, e.src
end

--- The price on the market you're not at: the neutral auction houses'
--- while you're at (or away from) your faction's, your faction's while at
--- a neutral one. entry, its label ("Neutral" / "Horde"). nil when that
--- book has no price for it.
function Market.OtherMarket(key)
    local db = A.DB()
    if type(db.market) ~= "table" then return nil end
    if Market.EnsureFolded then Market.EnsureFolded() end
    local label, k
    local g = realmGroup()
    if Market.neutral then
        label = UnitFactionGroup and UnitFactionGroup("player")
        if not label then return nil end
        k = g .. "-" .. label
    else
        label, k = "Neutral", g .. "-Neutral"
    end
    local book = db.market[k]
    local e = type(book) == "table" and type(book.items) == "table" and book.items[key]
    if type(e) ~= "table" or not (e.low or e.rate) then return nil end
    return e, label
end

--- Does this item have prices kept per suffix?
function Market.HasSuffixes(itemID)
    itemID = tonumber(itemID)
    return itemID and suffixSet(Market.Book())[itemID] or false
end

--- The price key: the item, plus its random suffix when it has one
--- ("item:?" when it has one that isn't known - never priced). `ctx` as
--- for A.SuffixOf. Then the suffix.
function Market.KeyFor(itemID, link, ctx)
    local suffix = A.SuffixOf(itemID, link, ctx)
    return A.SuffixKey(itemID, suffix), suffix
end

function Market:Get(key)
    local book = self.Book()
    local e = book.items[key]
    -- Auctionator's price when it's newer than ours (Auctionator.lua).
    -- (Auctionator keeps one price per faction: never mixed into the
    -- neutral book.)
    local AT = A.Auctionator
    if AT and AT.Fill and not book.neutral then
        local ok, filled = pcall(AT.Fill, book, key, e)
        if ok then e = filled end
    end
    return e
end

--- The going rate's lowest and highest over the last 14 days, or nil.
--- MONEY SAFETY (2.8.8, audit 11-19): only what your own full scans saw
--- (noteDay's [9] / [10]) - the range that judges whether a shared price
--- is believable (Share.lua) can't be walked up by shared prices.
--- `withShared`: every day, shared ones too (the tooltip's display).
function Market:Range(key, withShared)
    local days = self.Book().days[key]
    if type(days) ~= "table" then return nil end
    local cutoff, lo, hi = today() - KEEP_DAYS, nil, nil
    for d, v in pairs(days) do
        if d > cutoff and type(v) == "table" and v[1] then
            local a, b
            if withShared then
                a, b = v[1], v[2]
            elseif v[9] then
                a, b = v[9], v[10] or v[9]
            elseif v[7] then
                -- (A day noted before 2.8.8: its own lowest and highest.)
                a, b = v[1], v[2]
            end
            if a then
                lo = (not lo or a < lo) and a or lo
                hi = (not hi or (b or a) > hi) and (b or a) or hi
            end
        end
    end
    return lo, hi
end

--- An item's usual price: the middle of its going rates over the last two
--- weeks (each day's own middle, so one odd day can't pull it), or nil
--- with fewer than `minDays` days of full scans - then also how many days
--- there are. For the sniper's "Under usual price" (Wrest 10-20).
---
--- One odd listing can't pull it up (MrWissenschaft 11-12: one posting at
--- 2g among 2s ones made 2s items look cheap at 25s): each day counts its
--- LOWEST going rate, the middle is the lower one when there's an even
--- count (with two days: the lower day), and it's never above the item's
--- going rate from your latest full scan.
function Market:Usual(key, minDays)
    local book = self.Book()
    local days = book.days[key]
    if type(days) ~= "table" then return nil, 0 end
    local cutoff, lows = today() - KEEP_DAYS, {}
    for d, v in pairs(days) do
        if d > cutoff and type(v) == "table" and v[1] then lows[#lows + 1] = v[1] end
    end
    local n = #lows
    if n < (minDays or 2) then return nil, n end
    table.sort(lows)
    local m = lows[math.floor((n + 1) / 2)]
    local e = book.items[key]
    if type(e) == "table" and e.rate and e.rate > 0 and e.full and time() - e.full < 2 * 86400 and e.rate < m then
        m = e.rate
    end
    return math.floor(m + 0.5), n
end

------------------------------------------- What the sniper may pay (2.8.7)

-- MONEY SAFETY (2.8.7, sageris 11-19): prices other players share (AH
-- Share) only ever make the sniper MORE careful. Every price a purchase
-- is judged by comes from your own scans (full scans, browsing, your own
-- Auctionator); a shared number is used only when it is LOWER than yours.
-- With only shared numbers for an item, there's nothing to buy by.
local AT_SRC = "Auctionator"   -- (Auctionator.lua's AT.SRC: your own scans)

--- Your own lowest price for an entry and when you saw it, or nil.
--- A shared price that replaced yours keeps yours in oLow / oT (Share.lua).
local function ownLow(e)
    if type(e) ~= "table" then return nil end
    if e.low and (e.src == nil or e.src == AT_SRC) then return e.low, e.t end
    if e.oLow then return e.oLow, e.oT end
    return nil
end
Market.OwnLow = ownLow

--- Your own going rate for an entry and when your full scan saw it, or
--- nil. cheapRate / cheapAt are only ever written by your full scans;
--- an older entry without them counts when nothing shared touched it.
local function ownRate(e)
    if type(e) ~= "table" then return nil end
    if tonumber(e.cheapRate) and e.cheapRate > 0 then return e.cheapRate, e.cheapAt end
    if tonumber(e.rate) and e.rate > 0 and e.src == nil and e.rsrc == nil then return e.rate, e.full end
    return nil
end
Market.OwnRate = ownRate

--------------------------------------- Folding shard books into one (2.8.11)

-- Books kept per shard ("CAMWOWEU5Realm3PvE-Horde") and books made while
-- the game named no realm ("-Horde", "Unknown-Horde", or a surname taken
-- for the realm: "Evermorn-Horde", see isSurname) are folded into the
-- realm group's book ("PvE-Horde"; see realmGroup, above). Checked once a
-- session per group - cheap, a handful of keys - so a book made while the
-- realm was unknown still finds its way home later.
-- MONEY SAFETY: nothing shared ever becomes "own" in a merge. Each part of
-- an entry comes whole from the book that saw it last; your own lowest is
-- kept apart (oLow / oT) whenever the current lowest is shared; a day is
-- yours ([7]) or shared ([8]) when it was so in either book.

local function num(v) return tonumber(v) or 0 end
local function isOwnLow(e) return e.low ~= nil and (e.src == nil or e.src == AT_SRC) end

-- Fields mergeEntry works out itself; any other field comes from the
-- entry seen last.
local ENTRY_PARTS = { low = true, qty = true, t = true, src = true, oLow = true, oT = true,
    rate = true, full = true, rsrc = true, cheap = true, cheapRate = true, cheapAt = true }

local function lastSeen(e) return math.max(num(e.t), num(e.full), num(e.cheapAt)) end

--- Merge entry b into entry a (both one item's, from two books).
local function mergeEntry(a, b)
    local bLater = lastSeen(b) > lastSeen(a)
    for k, v in pairs(b) do
        if not ENTRY_PARTS[k] and (bLater or a[k] == nil) then
            a[k] = type(v) == "table" and F.CopyTable(v) or v
        end
    end
    -- Your own lowest from either book: the newest.
    local oa, ta = ownLow(a)
    local ob, tb = ownLow(b)
    local own, ownT = oa, ta
    if ob and (not own or num(tb) > num(ownT)) then own, ownT = ob, tb end
    -- The lowest now: whichever was seen last (a tie: yours).
    if b.low and (not a.low or num(b.t) > num(a.t)
        or (num(b.t) == num(a.t) and isOwnLow(b) and not isOwnLow(a))) then
        a.low, a.qty, a.t, a.src = b.low, b.qty, b.t, b.src
    end
    if isOwnLow(a) then a.oLow, a.oT = nil, nil else a.oLow, a.oT = own, ownT end
    -- The going rate: the newest full scan's, with its shared mark (a tie:
    -- yours).
    if b.rate and (not a.rate or num(b.full) > num(a.full)
        or (num(b.full) == num(a.full) and b.rsrc == nil and a.rsrc ~= nil)) then
        a.rate, a.full, a.rsrc = b.rate, b.full, b.rsrc
    end
    -- Your own full scans' cheap end and going rate: the newest.
    if b.cheapRate and (not a.cheapRate or num(b.cheapAt) > num(a.cheapAt)) then
        a.cheap, a.cheapRate, a.cheapAt = b.cheap, b.cheapRate, b.cheapAt
    end
    return a
end
Market.MergeEntry = mergeEntry

--- A day's own lowest and highest going rate: [9] / [10], or for a day
--- noted before 2.8.8 its [1] / [2] when your scan noted it (what
--- Market:Range reads for such a day). nil when only shared prices did.
local function ownSpan(v)
    if v[9] then return v[9], v[10] or v[9] end
    if v[7] then return v[1], v[2] or v[1] end
    return nil
end

local function minOf(x, y) if x == nil then return y end if y == nil then return x end return math.min(x, y) end
local function maxOf(x, y) if x == nil then return y end if y == nil then return x end return math.max(x, y) end
local function add(x, y) if x == nil and y == nil then return nil end return (x or 0) + (y or 0) end

--- Merge day b into day a (one item, one day, two books).
local function mergeDay(a, b)
    local la, ha = ownSpan(a)
    local lb, hb = ownSpan(b)
    a[1], a[2] = minOf(a[1], b[1]), maxOf(a[2] or a[1], b[2] or b[1])
    a[3], a[4], a[5], a[6] = add(a[3], b[3]), add(a[4], b[4]), add(a[5], b[5]), add(a[6], b[6])
    a[7] = (a[7] or b[7]) and 1 or nil
    a[8] = (a[8] or b[8]) and 1 or nil
    if la or lb then a[9], a[10] = minOf(la, lb), maxOf(ha, hb) else a[9], a[10] = nil, nil end
    return a
end
Market.MergeDay = mergeDay

--- Merge book `src` into book `dst`. Both must be trust- and suffix-fixed.
local function mergeBook(dst, src)
    dst.items, dst.days = dst.items or {}, dst.days or {}
    for key, e in pairs(src.items or {}) do
        if type(e) == "table" then
            local a = dst.items[key]
            if type(a) == "table" then mergeEntry(a, e) else dst.items[key] = F.CopyTable(e) end
        end
    end
    for key, days in pairs(src.days or {}) do
        if type(days) == "table" then
            local mine = dst.days[key]
            if type(mine) ~= "table" then mine = {}; dst.days[key] = mine end
            for d, v in pairs(days) do
                if type(v) == "table" then
                    if type(mine[d]) == "table" then mergeDay(mine[d], v) else mine[d] = F.CopyTable(v) end
                end
            end
        end
    end
    -- Price by time of day: the sums and counts add up (capped as noteHour does).
    for key, h in pairs(src.hod or {}) do
        if type(h) == "table" then
            dst.hod = dst.hod or {}
            local mine = dst.hod[key]
            if type(mine) ~= "table" then
                dst.hod[key] = F.CopyTable(h)
            else
                for hr = 0, 23 do
                    local v = h[hr]
                    if type(v) == "table" then
                        local m = type(mine[hr]) == "table" and mine[hr] or { 0, 0 }
                        m[1], m[2] = (m[1] or 0) + (v[1] or 0), (m[2] or 0) + (v[2] or 0)
                        if m[2] > 14 then m[1], m[2] = m[1] * 14 / m[2], 14 end   -- (HOD_KEEP, below)
                        mine[hr] = m
                    end
                end
                mine.at = maxOf(mine.at, h.at)
            end
        end
    end
    -- What sells: each day's comparisons add up.
    for key, f in pairs(src.flow or {}) do
        if type(f) == "table" then
            dst.flow = dst.flow or {}
            local mine = dst.flow[key]
            if type(mine) ~= "table" then mine = {}; dst.flow[key] = mine end
            for d, v in pairs(f) do
                if type(v) == "table" then
                    local m = type(mine[d]) == "table" and mine[d] or { 0, 0, 0 }
                    m[1], m[2], m[3] = (m[1] or 0) + (v[1] or 0), (m[2] or 0) + (v[2] or 0), (m[3] or 0) + (v[3] or 0)
                    mine[d] = m
                end
            end
        end
    end
    dst.latestFull = maxOf(dst.latestFull, src.latestFull)
    if num(src.ownFull) > num(dst.ownFull) then
        dst.ownFull, dst.lastScanItems = src.ownFull, src.lastScanItems
    end
    if src.neutral then dst.neutral = true end
    dst.trust, dst.suffixFix = 1, 1
    suffixIndex[dst] = nil   -- (built again with the merged keys)
end
Market.MergeBook = mergeBook

--- Did every item, day and own-day mark of `src` make it into `dst`?
local function mergedAll(dst, src)
    for key, e in pairs(src.items or {}) do
        if type(e) == "table" and type(dst.items[key]) ~= "table" then return false end
    end
    for key, days in pairs(src.days or {}) do
        if type(days) == "table" then
            for d, v in pairs(days) do
                local m = type(dst.days[key]) == "table" and dst.days[key][d]
                if type(v) == "table" and (type(m) ~= "table" or (v[7] and not m[7]) or (v[8] and not m[8])) then
                    return false
                end
            end
        end
    end
    return true
end

local function fixBook(b)
    b.items, b.days = b.items or {}, b.days or {}
    if not b.suffixFix then dropMixed(b) end
    if not b.trust then trustFix(b) end
end

--- Where a stored key (realm part) belongs now: the group's key, or nil
--- when it already is one. `cur`: your realm group.
local function homeOf(realm, cur)
    local g = groupOf(realm)
    if g == nil then return usableGroup(cur) and cur or UNKNOWN end
    if g ~= realm then return g end
    return nil
end

--- Fold every shard / no-realm book into its group's book, and the same
--- for the posting price memory (A.Prices, Core.lua). Returns how many
--- books were folded.
function Market.FoldBooks()
    local db = A.DB()
    local cur = realmGroup()
    local folded = {}
    -- Price books ("realm-faction").
    if type(db.market) == "table" then
        local plan = {}
        for k, b in pairs(db.market) do
            local realm, faction = splitKey(k)
            local home = realm and type(b) == "table" and homeOf(realm, cur)
            if home and home .. "-" .. faction ~= k then plan[#plan + 1] = { k, home .. "-" .. faction } end
        end
        table.sort(plan, function(x, y) return x[1] < y[1] end)
        for _, p in ipairs(plan) do
            local src = db.market[p[1]]
            local dst = db.market[p[2]]
            if type(dst) ~= "table" then dst = { items = {}, days = {}, trust = 1, suffixFix = 1 }; db.market[p[2]] = dst end
            fixBook(src)
            fixBook(dst)
            mergeBook(dst, src)
            if mergedAll(dst, src) then
                db.market[p[1]] = nil
            else
                -- (Never seen: kept apart, out of the way, not merged again.)
                db.market["Backup " .. p[1]] = src
                db.market[p[1]] = nil
            end
            folded[#folded + 1] = p[1] .. " > " .. p[2]
        end
    end
    -- Posting price memory ("realm" -> item -> day -> lowest).
    if type(db.prices) == "table" then
        local plan = {}
        for realm, t in pairs(db.prices) do
            local home = type(realm) == "string" and type(t) == "table" and homeOf(realm, cur)
            if home and home ~= realm then plan[#plan + 1] = { realm, home } end
        end
        table.sort(plan, function(x, y) return x[1] < y[1] end)
        for _, p in ipairs(plan) do
            local src = db.prices[p[1]]
            local dst = db.prices[p[2]]
            if type(dst) ~= "table" then dst = {}; db.prices[p[2]] = dst end
            for key, days in pairs(src) do
                if type(days) == "table" then
                    local mine = type(dst[key]) == "table" and dst[key] or {}
                    dst[key] = mine
                    for d, price in pairs(days) do
                        if tonumber(price) and (not mine[d] or price < mine[d]) then mine[d] = price end
                    end
                end
            end
            db.prices[p[1]] = nil
            folded[#folded + 1] = "prices " .. p[1] .. " > " .. p[2]
        end
    end
    if #folded > 0 then
        local log = type(db.bookFold) == "table" and db.bookFold or {}
        db.bookFold = log
        log.at = time()
        log.list = log.list or {}
        for _, s in ipairs(folded) do
            log.list[#log.list + 1] = s
            if #log.list > 20 then table.remove(log.list, 1) end
        end
    end
    db.bookFoldDone = 1
    return #folded, folded
end

local foldedFor   -- the group this session's fold ran for
--- Fold once a session per realm group (Market.Book and the other readers).
function Market.EnsureFolded()
    local g = realmGroup()
    if foldedFor == g then return end
    foldedFor = g
    Market.FoldBooks()
end
--- (Tests: fold again on the next read.)
function Market.ForgetFold() foldedFor = nil end

--- What /ffah status says about the price book.
function Market.BookStatus()
    local db = A.DB()
    Market.EnsureFolded()
    local k = bookKey()
    local _, from = realmGroup()
    local book = type(db.market) == "table" and db.market[k]
    local items, hist = 0, 0
    if type(book) == "table" then
        for _ in pairs(book.items or {}) do items = items + 1 end
        for _ in pairs(book.days or {}) do hist = hist + 1 end
    end
    local why = ({ game = "your realm group", saved = "your realm group (saved - the game didn't say)",
        guess = "your account's last realm group (a guess - the game didn't say)",
        character = "this character's last realm group (the game didn't say)",
        books = "the only realm group your prices are on (the game didn't say)",
        unknown = "the game didn't say your realm: these move to your realm's book once it does" })[from] or from
    local lines = { string.format("price book in use: %s - %d item%s, %d with price history (%s).",
        k, items, items == 1 and "" or "s", hist, why) }
    local log = db.bookFold
    if type(log) == "table" and type(log.list) == "table" and #log.list > 0 then
        local when = (date and log.at) and date("%Y-%m-%d %H:%M", log.at) or "earlier"
        lines[#lines + 1] = "older shard books merged in (" .. when .. "): " .. table.concat(log.list, ", ") .. "."
    end
    return lines
end

--- The lowest price to buy by: yours (seen at or after `since`, when
--- given), or a shared one when it is lower. Then when you saw yours.
--- nil without a price of your own.
function Market:BuyLow(key, since)
    local e = self:Get(key)
    local low, t = ownLow(e)
    if not (low and low > 0) then return nil end
    if since and (tonumber(t) or 0) < since then return nil end
    if e.low and e.low > 0 and e.low < low and (not since or (tonumber(e.t) or 0) >= since) then low = e.low end
    return low, t
end

--- MONEY SAFETY (2.8.8, audit 11-19: a 30-day-old going rate of 10s made
--- a 1s market look like a bargain): a going rate of yours older than this
--- is never bought by.
local OWN_RATE_DAYS = 2
Market.OWN_RATE_DAYS = OWN_RATE_DAYS

--- The going rate to buy by: your full scans' from the last OWN_RATE_DAYS,
--- or a shared one when it is lower. nil without a recent one of yours.
function Market:BuyRate(key)
    local e = self:Get(key)
    local r, at = ownRate(e)
    if not r then return nil end
    if not (tonumber(at) and time() - at <= OWN_RATE_DAYS * 86400) then return nil end
    if tonumber(e.rate) and e.rate > 0 and e.rate < r then r = e.rate end
    return r
end

--- What to say beside a going rate SHOWN to you (2.8.11, a CurseForge
--- comment 11-20: the Market tab showed no going rate): "" for your own
--- recent one, else " (shared)", " (3 days old)" or " (shared, 3 days
--- old)". Then whether it's shared, and how many days old (only past
--- OWN_RATE_DAYS). For DISPLAY only - nothing here is ever bought by.
function Market.RateNote(e)
    if type(e) ~= "table" then return "", false, nil end
    local shared = e.rsrc ~= nil
    local at = tonumber(e.full)
    local old
    if at and time() - at > OWN_RATE_DAYS * 86400 then old = math.floor((time() - at) / 86400) end
    local bits = {}
    if shared then bits[#bits + 1] = "shared" end
    if old then bits[#bits + 1] = old .. (old == 1 and " day old" or " days old") end
    return #bits > 0 and (" (" .. table.concat(bits, ", ") .. ")") or "", shared, old
end

--- The going rate to SHOW (2.8.11): the latest one from all your data -
--- shared and older ones too, never held back like Market:BuyRate - then
--- Market.RateNote's note, shared, days old. nil when no going rate was
--- ever seen. The sniper and every other money decision keep to
--- Market:BuyRate / Market:BuyUsual.
function Market:ShowRate(key)
    local e = self:Get(key)
    if type(e) ~= "table" then return nil end
    local r = tonumber(e.rate)
    if r and r > 0 then
        local note, shared, old = Market.RateNote(e)
        return math.floor(r + 0.5), note, shared, old
    end
    -- (No going rate on the entry - your own last full scan's, if kept.)
    r = tonumber(e.cheapRate)
    if not (r and r > 0) then return nil end
    local note, _, old = Market.RateNote({ full = e.cheapAt })
    return math.floor(r + 0.5), note, false, old
end

--- The usual price to buy by: like Market:Usual, but only days your own
--- full scans saw count toward `minDays` and the middle (a shared price on
--- such a day can only have lowered it), never above your latest full
--- scan's going rate, and never above Market:Usual. nil (and the count of
--- your days) when there aren't enough days of yours.
--- `recentDays` (2.8.9): also nil unless one of those days is today or
--- within the last `recentDays` days (2: today or yesterday).
function Market:BuyUsual(key, minDays, recentDays)
    local book = self.Book()
    local days = book.days[key]
    if type(days) ~= "table" then return nil, 0 end
    local cutoff, lows = today() - KEEP_DAYS, {}
    local recentAfter = tonumber(recentDays) and (today() - recentDays) or nil
    local recent = recentAfter == nil
    for d, v in pairs(days) do
        if d > cutoff and type(v) == "table" and v[1] and (v[7] or not v[8]) then
            lows[#lows + 1] = v[1]
            if recentAfter and d > recentAfter then recent = true end
        end
    end
    local n = #lows
    if n < (minDays or 2) or not recent then return nil, n end
    table.sort(lows)
    local m = lows[math.floor((n + 1) / 2)]
    local e = book.items[key]
    if type(e) == "table" then
        local r, at = ownRate(e)
        if r and at and time() - at < 2 * 86400 and r < m then m = r end
        if tonumber(e.cheapRate) and e.cheapRate > 0 and e.cheapRate < m then m = e.cheapRate end
    end
    local mixed = self:Usual(key, minDays)
    if mixed and mixed < m then m = mixed end
    return math.floor(m + 0.5), n
end

--- A going rate for today: the day's lowest [1] and highest [2], and for
--- the price graph (UI/History.lua) the sum [3] and count [4] of rates
--- (its average) and of quantities listed [5] / [6].
--- [7] = 1: one of your own full scans noted that day; [8] = 1: a price
--- another player shared did (`shared`, Share.lua). A day only shared
--- prices made never counts for what the sniper pays (Market:BuyUsual).
--- [9] / [10] (2.8.8): the lowest and highest of your OWN going rates
--- that day - what Market:Range judges shared prices by.
local function noteDay(book, key, rate, qty, shared)
    if not rate or rate <= 0 then return end
    local days = book.days[key]
    if type(days) ~= "table" then days = {}; book.days[key] = days end
    local d = today()
    local v = days[d]
    if not v then
        v = { rate, rate }
        days[d] = v
    else
        -- A day noted before 2.8.8 with only your own rates so far: those
        -- are its own lowest and highest.
        if not v[9] and v[7] and not v[8] then v[9], v[10] = v[1], v[2] end
        if rate < v[1] then v[1] = rate end
        if rate > v[2] then v[2] = rate end
    end
    v[3], v[4] = (v[3] or 0) + rate, (v[4] or 0) + 1
    if qty and qty > 0 then v[5], v[6] = (v[5] or 0) + qty, (v[6] or 0) + 1 end
    if shared then
        v[8] = 1
    else
        v[7] = 1
        if not v[9] or rate < v[9] then v[9] = rate end
        if not v[10] or rate > v[10] then v[10] = rate end
    end
end

------------------------------------------------- Price by time of day

-- For cloth, ore and other stackables, prices swing within the day
-- (user_m7uims 11-12: Medium Leather ~1s 9c on weekday mornings, ~80c late
-- at night when everyone dumps their loot). Each item keeps its typical
-- lowest price per hour of the day (local time), over about two weeks:
-- book.hod[key] = { [hour 0-23] = { sum, count }, at = last hour noted }.
-- At most once an hour per item; older hours fade (count capped at 14).
local HOD_KEEP = 14

local function hourNow()
    local ok, h = pcall(date, "%H")
    return (ok and tonumber(h)) or math.floor((time() % 86400) / 3600)
end

local function noteHour(book, key, low)
    if not low or low <= 0 then return end
    book.hod = book.hod or {}
    local h = book.hod[key]
    if type(h) ~= "table" then h = {}; book.hod[key] = h end
    local stamp = math.floor(now() / 3600)
    if h.at == stamp then return end
    h.at = stamp
    local hr = hourNow()
    local v = h[hr]
    if type(v) ~= "table" then v = { 0, 0 }; h[hr] = v end
    if v[2] >= HOD_KEEP then
        v[1] = v[1] * (HOD_KEEP - 1) / v[2]
        v[2] = HOD_KEEP - 1
    end
    v[1], v[2] = v[1] + low, v[2] + 1
end
Market.NoteHour = noteHour

--- An item's typical lowest price by hour of day: { [0..23] = copper or
--- nil }, and how many hours have any. nil when nothing was noted.
function Market:HourProfile(key)
    local hod = self.Book().hod
    local h = type(hod) == "table" and hod[key]
    if type(h) ~= "table" then return nil, 0 end
    local out, n = {}, 0
    for hr = 0, 23 do
        local v = h[hr]
        if type(v) == "table" and (v[2] or 0) > 0 then
            out[hr] = math.floor(v[1] / v[2] + 0.5)
            n = n + 1
        end
    end
    if n == 0 then return nil, 0 end
    return out, n
end

--- Two weeks of an item's prices, oldest first: { { day, lo, hi, avg,
--- qty }, ... } (qty nil when not known). For the price graph.
function Market:History(key)
    local days = self.Book().days[key]
    if type(days) ~= "table" then return {} end
    local cutoff, out = today() - KEEP_DAYS, {}
    for d, v in pairs(days) do
        if d > cutoff and type(v) == "table" and v[1] then
            out[#out + 1] = { day = d, lo = v[1], hi = v[2] or v[1],
                avg = (v[4] and v[4] > 0) and math.floor(v[3] / v[4] + 0.5) or math.floor((v[1] + (v[2] or v[1])) / 2),
                qty = (v[6] and v[6] > 0) and math.floor(v[5] / v[6] + 0.5) or nil }
        end
    end
    table.sort(out, function(a, b) return a.day < b.day end)
    return out
end
Market.Today = today

Market.NoteDay = noteDay

------------------------------------------------------------- What sells

-- How we tell what sells (Walord 11-12, thezeke74's way): between two full
-- scans, how much of an item's cheap end - what was listed at or under its
-- going rate - is gone. Gone between scans a few hours apart is mostly
-- bought (auctions last 12 to 48 hours). Each comparison is turned into
-- "the share of the cheap ones that sell in a day", so a 20-minute gap and
-- a 10-hour gap count alike, and kept per day for two weeks
-- (book.flow[key][day] = { weight, weighted daily share, comparisons }).
local FLOW_MIN_GAP, FLOW_MAX_GAP = 10 * 60, 36 * 3600

local function noteFlow(book, key, had, gone, gap)
    if not (had and had > 0 and gap and gap >= FLOW_MIN_GAP and gap <= FLOW_MAX_GAP) then return end
    gone = math.max(0, math.min(had, gone or 0))
    local frac = gone / had
    local daily = (frac >= 1) and 1 or (1 - (1 - frac) ^ (86400 / gap))
    book.flow = book.flow or {}
    local f = book.flow[key]
    if type(f) ~= "table" then f = {}; book.flow[key] = f end
    local d = today()
    local v = f[d]
    if type(v) ~= "table" then v = { 0, 0, 0 }; f[d] = v end
    -- Weighted by how many there were: 1 of 1 gone says less than 40 of 40.
    local w = math.min(had, 50)
    v[1] = v[1] + w
    v[2] = v[2] + w * daily
    v[3] = v[3] + 1
end
Market.NoteFlow = noteFlow

--- How well an item sells: the share (0..1) of its cheap listings that
--- sell in a day, over the last two weeks of full scans - and how many
--- scan-to-scan comparisons that's from. nil (and that count) with fewer
--- than `minChecks` (2).
function Market:SellRate(key, minChecks)
    local f = self.Book().flow
    f = type(f) == "table" and f[key]
    if type(f) ~= "table" then return nil, 0 end
    local cutoff, w, sum, n = today() - KEEP_DAYS, 0, 0, 0
    for d, v in pairs(f) do
        if d > cutoff and type(v) == "table" then
            w, sum, n = w + (v[1] or 0), sum + (v[2] or 0), n + (v[3] or 0)
        end
    end
    if n < (minChecks or 2) or w <= 0 then return nil, n end
    return math.max(0, math.min(1, sum / w)), n
end

--- Drop history older than two weeks. Once per login.
function Market:Prune()
    local cutoff = today() - KEEP_DAYS
    for _, book in pairs(A.DB().market or {}) do
        for key, days in pairs(book.days or {}) do
            for d in pairs(days) do if d <= cutoff then days[d] = nil end end
            if next(days) == nil then book.days[key] = nil end
        end
        for key, h in pairs(book.hod or {}) do
            if type(h) ~= "table" or (h.at and now() / 3600 - h.at > KEEP_DAYS * 24) then book.hod[key] = nil end
        end
        for key, f in pairs(book.flow or {}) do
            if type(f) == "table" then
                for d in pairs(f) do if d <= cutoff then f[d] = nil end end
            end
            if type(f) ~= "table" or next(f) == nil then book.flow[key] = nil end
        end
    end
end

------------------------------------------------------------------ Browse

-- A browse gives each item's lowest price and count: keep "lowest now"
-- current between full scans. (The going rate needs every listing, so it
-- only comes from a full scan.)
local function recordBrowse(results, first, last)
    local book, t = Market.Book(), now()
    results = results or {}
    for i = first or 1, last or #results do
        local r = results[i]
        local k = r and r.itemKey
        if k and k.itemID and r.minPrice and r.minPrice > 0 then
            local key = A.PriceKey(k.itemID, k.itemSuffix)
            local e = book.items[key] or {}
            e.low, e.qty, e.t, e.src = r.minPrice, r.totalQuantity or e.qty, t, nil
            e.oLow, e.oT = nil, nil   -- (yours again: Market.OwnLow)
            book.items[key] = e
            if (k.itemSuffix or 0) == 0 and Market.IsGear and not Market.IsGear(k.itemID) then noteHour(book, key, r.minPrice) end
            if k.itemSuffix and k.itemSuffix ~= 0 then
                noteSuffixKey(book, key)
                -- The key knows the suffix: learn its name, for the
                -- tooltips and full scans that only have names.
                local ok, info = pcall(A.KeyInfo, k)
                if ok and info then A.LearnSuffix(k.itemID, info.name, k.itemSuffix) end
            end
        end
    end
end
A:On("BROWSE_UPDATED", function(results) recordBrowse(results) end)
-- Another addon's search (Query.lua): only the rows not read yet.
A:On("BROWSE_SEEN", function(results, first, last) recordBrowse(results, first, last) end)

--------------------------------------------------------------- Full scan

local scan   -- the scan in progress, or nil

local function isGear(itemID)
    -- (hannessy1337, CurseForge 11-25: "x and y and f()" keeps only f's
    -- FIRST value, so the class was always nil here and - without the old
    -- global - no gear was ever gear: full scans priced every weapon and
    -- armor row as the plain item, and tooltips, which look gear up by its
    -- suffix, never saw a fresh full-scan price.)
    local classID
    if C_Item and C_Item.GetItemInfoInstant then
        local ok, _, _, _, _, _, c = pcall(C_Item.GetItemInfoInstant, itemID)
        if ok then classID = c end
    end
    if not classID and GetItemInfoInstant then
        local ok, _, _, _, _, _, c = pcall(GetItemInfoInstant, itemID)
        if ok then classID = c end
    end
    return classID == 2 or classID == 4
end

-- While reading, each item keeps one table of unit price -> how many are
-- listed at it (not a table per listing: a full scan is tens of thousands
-- of listings, all garbage at once afterwards). Working out the prices is
-- then spread over frames too - doing every item at once froze the game
-- when the bar reached 100%.
Market.IsGear = isGear   -- (recordBrowse, above, uses it)
local KEYS_PER_FRAME = 300
local units = {}   -- one item's distinct prices, reused for every item
local nUnits = 0

local function summarize(book, key, counts, t)
    local n, total = 0, 0
    for unit, count in pairs(counts) do
        n = n + 1
        units[n] = unit
        total = total + count
    end
    for i = n + 1, nUnits do units[i] = nil end
    nUnits = n
    table.sort(units)
    -- Going rate: cheapest listings until 15% of the quantity, weighted -
    -- but stopping at the first big jump (over 1.5 times the average so
    -- far), so with only a few listed, the overpriced ones that never
    -- sell can't pull it up. (Listings at the same price never trip the
    -- jump once the first of them got in, so taking them together gives
    -- the same answer as one at a time.)
    local want, got, sum = math.max(1, total * RATE_SHARE), 0, 0
    for i = 1, n do
        local unit = units[i]
        if got > 0 and unit > 1.5 * (sum / got) then break end
        local take = math.min(counts[unit], want - got)
        sum = sum + unit * take
        got = got + take
        if got >= want then break end
    end
    local low = units[1]
    local rate = got > 0 and math.floor(sum / got + 0.5) or low
    -- The entry is reused but fully rewritten: nothing left over from a
    -- browse or a shared price (its "src") may stick to the scan's numbers.
    local e = book.items[key]
    -- What sells: how much of the last scan's cheap end is gone now.
    -- (cheap / cheapRate / cheapAt are only ever written by your own full
    -- scans - shared prices don't touch them.)
    if type(e) == "table" and e.cheap and e.cheap > 0 and e.cheapRate and e.cheapAt and e.cheapAt < t then
        local still = 0
        for i = 1, n do
            if units[i] > e.cheapRate then break end
            still = still + counts[units[i]]
        end
        noteFlow(book, key, e.cheap, e.cheap - still, t - e.cheapAt)
    end
    if type(e) == "table" then wipe(e) else e = {}; book.items[key] = e end
    e.low, e.rate, e.qty, e.t, e.full = low, rate, total, t, t
    -- This scan's cheap end, for the next one.
    local cheap = 0
    for i = 1, n do
        if units[i] > rate then break end
        cheap = cheap + counts[units[i]]
    end
    e.cheap, e.cheapRate, e.cheapAt = cheap, rate, t
    noteDay(book, key, rate, total)
    local API = A.API
    if API and API.scanItem and #API.scanItem > 0 then API.Run(API.scanItem, key, e, counts) end
    if not tostring(key):find(":", 1, true) and not isGear(tonumber(key)) then noteHour(book, key, low) end
    noteSuffixKey(book, key)
end

--- Work out the next batch of items; true once every item is done.
local function finishStep(s)
    -- The frame budget (FRAME_BUDGET_MS) holds here too: stop early, carry on next frame.
    local t0 = clockMs and clockMs()
    local function overBudget(n) return t0 and n % 25 == 0 and clockMs() - t0 > FRAME_BUDGET_MS end
    if s.soldOut then
        -- Items the last scan saw that are gone altogether: their cheap end
        -- all sold. Only when this scan is about as big as the last one - a
        -- short answer from the server would look like everything sold.
        local items, key = s.book.items, s.cursor
        for n = 1, KEYS_PER_FRAME do
            if overBudget(n) then return false end
            local e
            key, e = next(items, key)
            if key == nil then return true end
            if not s.rows[key] and type(e) == "table" and e.cheap and e.cheap > 0
                and e.cheapAt and e.cheapAt == s.prevFull then
                noteFlow(s.book, key, e.cheap, e.cheap, s.t - e.cheapAt)
                e.cheap = 0
            end
            s.cursor = key
        end
        return false
    end
    local rows, key = s.rows, s.cursor
    for n = 1, KEYS_PER_FRAME do
        if overBudget(n) then return false end
        local counts
        key, counts = next(rows, key)
        if key == nil then
            local prevN = s.book.lastScanItems
            if s.prevFull and prevN and prevN > 0 and s.seen >= prevN * 0.8 then
                s.soldOut, s.cursor = true, nil
                return false
            end
            return true
        end
        summarize(s.book, key, counts, s.t)
        s.seen = s.seen + 1
        s.cursor = key
    end
    return false
end

local function finishScan(s)
    scan = nil
    for i = 1, nUnits do units[i] = nil end
    nUnits = 0
    A.DB().lastFullScan = s.t
    s.book.latestFull = s.t
    s.book.lastScanItems, s.book.ownFull = s.seen, s.t
    Market.lastScanSecs = GetTime() - (s.started or GetTime())
    Market.lastScanItems = s.seen
    A:Fire("MARKET_UPDATED")
end

-- Gear whose suffix can't be told yet - its listing's name, or the item's
-- own name, isn't loaded - is set aside and read again once the game has
-- loaded those names (hannessy1337, CurseForge 11-25: full scans updated
-- trade goods but almost never gear; nearly every gear row was left out,
-- so its "Lowest now" kept an old reading for days).
local NAMES_WAIT = 8      -- seconds at most for the names to load

local function itemLoaded(itemID)
    local CI = C_Item
    if CI and CI.IsItemDataCachedByID then
        local ok, yes = pcall(CI.IsItemDataCachedByID, itemID)
        if ok then return yes and true or false end
    end
    local get = (CI and CI.GetItemInfo) or GetItemInfo
    return get and get(itemID) ~= nil or false
end

--- One row of the full scan into s.rows. again: the second look at a row
--- set aside (s.later) once names had time to load.
local function readRow(s, idx, again)
    local name, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID =
        AH.GetReplicateItemInfo(idx)
    if not (itemID and buyout and buyout > 0 and count and count > 0) then return end
    local key
    if isGear(itemID) then
        -- Each suffix is its own price. On Forever the link has no suffix,
        -- so the name tells (A.SuffixOf); a row whose suffix isn't known is
        -- never priced as the plain item.
        local suffix = A.LinkSuffix(AH.GetReplicateItemLink(idx))
        if suffix == 0 then
            -- Cached per item and name: two items can share a name, and what
            -- a name means depends on the item. A "can't tell yet" is asked
            -- again on the second look.
            local ck = type(name) == "string" and (itemID .. "\0" .. name) or nil
            local byName = ck and s.names[ck] or nil
            if byName == nil or (again and byName == "?") then
                byName = A.NameSuffix(itemID, name)
                if ck then s.names[ck] = byName end
            end
            suffix = byName
        end
        if suffix == 0 then
            s.plainGear[itemID] = true
            key = tostring(itemID)
        elseif suffix ~= "?" then
            s.suffixed[itemID] = true
            key = A.PriceKey(itemID, suffix)
        elseif not again then
            -- Not known yet: read again once its name has loaded.
            s.later[#s.later + 1] = idx
            if not s.asked[itemID] then
                s.asked[itemID] = true
                local CI = C_Item
                if CI and CI.RequestLoadItemDataByID then pcall(CI.RequestLoadItemDataByID, itemID) end
            end
        else
            s.unknown = (s.unknown or 0) + 1
        end
    else
        key = tostring(itemID)
    end
    if key then
        local counts = s.rows[key]
        if not counts then counts = {}; s.rows[key] = counts end
        local unit = math.floor(buyout / count)
        counts[unit] = (counts[unit] or 0) + count
    end
end
Market.ReadRow = readRow   -- (tests)

--- Every row read: prices are worked out over the next frames (finishStep).
local function startFinishing(s)
    s.phase, s.book, s.t, s.seen, s.cursor = "finishing", Market.Book(), now(), 0, nil
    s.prevFull = s.book.ownFull
    -- An item that comes in suffixes has no plain price: rows read as plain
    -- (no name yet) would mix its suffixes again, and an old mixed price
    -- goes too.
    local known = suffixSet(s.book)
    for id in pairs(s.plainGear) do
        if s.suffixed[id] or known[id] then s.rows[tostring(id)] = nil end
    end
    for id in pairs(s.suffixed) do
        local plain = tostring(id)
        s.book.items[plain] = nil
        if s.book.days then s.book.days[plain] = nil end
    end
end

local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self)
    local s = scan
    if not s then self:Hide() return end
    if s.phase == "finishing" then
        -- Everything is read: this part no longer needs the auction house
        -- open, so closing it now doesn't throw the scan away.
        if finishStep(s) then
            self:Hide()
            finishScan(s)
        end
        return
    end
    if (s.phase == "names" or s.phase == "rereading") and not A.IsOpen() then
        startFinishing(s)
        return
    end
    if not A.IsOpen() then scan = nil; self:Hide() return end
    if s.phase == "waiting" then
        local n = AH.GetNumReplicateItems and AH.GetNumReplicateItems() or 0
        if n ~= s.lastN then s.lastN, s.stableAt = n, GetTime() end
        if s.events > 0 and n > 0 and GetTime() - s.stableAt > 2 then
            s.phase, s.n, s.i, s.rows = "reading", n, 0, {}
            s.names, s.plainGear, s.suffixed = {}, {}, {}
            s.later, s.asked = {}, {}
        elseif GetTime() - s.started > SCAN_ANSWER_WAIT then
            -- Nothing came: the account's 15 minutes weren't up after all
            -- (another auction addon may have used them).
            scan = nil
            self:Hide()
            Market.lateAnswerUntil = GetTime() + 15 * 60
            A:Fire("MARKET_SCAN_FAILED")
        end
    elseif s.phase == "reading" then
        local stop = math.min(s.i + ROWS_PER_FRAME, s.n)
        local t0 = clockMs and clockMs()
        for idx = s.i, stop - 1 do
            -- Over the frame's budget: the rest waits for the next frame.
            if t0 and idx > s.i and (idx - s.i) % 25 == 0 and clockMs() - t0 > FRAME_BUDGET_MS then
                stop = idx
                break
            end
            readRow(s, idx)
        end
        s.i = stop
        if s.i >= s.n then
            if #s.later > 0 then
                -- Gear set aside: give its names a moment to load.
                s.phase, s.namesAt, s.j = "names", GetTime(), 1
            else
                startFinishing(s)
            end
        end
    elseif s.phase == "names" then
        -- Every name asked for is in, or NAMES_WAIT is up (checked twice a
        -- second): read the set-aside rows again.
        local waited = GetTime() - s.namesAt
        if waited < NAMES_WAIT then
            if GetTime() - (s.checkAt or 0) < 0.5 then return end
            s.checkAt = GetTime()
            for id in pairs(s.asked) do
                if not itemLoaded(id) then return end
            end
        end
        s.phase, s.j = "rereading", 1
    elseif s.phase == "rereading" then
        local last = #s.later
        local stop = math.min(s.j + ROWS_PER_FRAME, last + 1)
        local t0 = clockMs and clockMs()
        for k = s.j, stop - 1 do
            if t0 and k > s.j and (k - s.j) % 25 == 0 and clockMs() - t0 > FRAME_BUDGET_MS then
                stop = k
                break
            end
            readRow(s, s.later[k], true)
        end
        s.j = stop
        if s.j > last then startFinishing(s) end
    end
end)

--- Another addon's full scan (Auctionator, ...) is never read by us
--- (2.8.15, devzor 11-24: a 15-20 s freeze during an Auctionator scan,
--- gone with Auction off). The replicate list is one per client, so its
--- answer would also land on our scan's "waiting" or our late-answer path,
--- and we'd read every auction again while that addon reads them - twice
--- the work, and the item loads it sets off, in the same seconds. So when
--- someone else asks for a full scan: our waiting scan stands down, the
--- late answer is forgotten, and its events are ignored. Ours is the one
--- asked while Market.asking is set (ScanNow).
Market.foreignAt = nil
local function foreignScan()
    if Market.asking then return end
    Market.foreignAt = GetTime()
    Market.lateAnswerUntil = nil
    -- The server's one scan per 15 minutes is per account: theirs used it,
    -- so ours (by itself on opening) waits its turn instead of asking for
    -- an answer that would be theirs.
    A.DB().lastFullScan = now()
    if scan and scan.phase ~= "finishing" then
        -- Waiting: the answer coming is theirs. Reading: the list we read
        -- is being replaced under us. Either way, ours stops here.
        scan = nil
        A:Fire("MARKET_SCAN_FAILED", "another addon's full scan")
    end
end
Market.ForeignScan = foreignScan   -- (tests)
if AH and type(AH.ReplicateItems) == "function" and hooksecurefunc then
    pcall(hooksecurefunc, AH, "ReplicateItems", foreignScan)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE")
ev:SetScript("OnEvent", function()
    if scan then
        scan.events = scan.events + 1
        return
    end
    -- The answer to a scan that had given up came after all: read it -
    -- unless another addon asked for one since (then it's theirs).
    if Market.lateAnswerUntil and Market.foreignAt and Market.foreignAt > (Market.askedAt or 0) then
        Market.lateAnswerUntil = nil
    end
    if Market.lateAnswerUntil and GetTime() < Market.lateAnswerUntil and A.IsOpen() then
        Market.lateAnswerUntil = nil
        scan = { phase = "waiting", started = GetTime(), events = 1, lastN = -1, stableAt = GetTime() }
        A.DB().lastFullScan = now()
        driver:Show()
        A:Fire("MARKET_SCAN_STARTED")
    end
end)

--- WHEN TO SCAN (Equinox 11-24: "Most users will think you need to do
--- this every time you use sniper or Scan bags or market"): the SCAN AH
--- button's hover (UI/Window.lua). What only the full scan feeds is the
--- price book - the going rate (cheapRate, OWN_RATE_DAYS), the 14-day
--- history, the Vendor / Disenchant / Post advice and the sniper's usual-
--- price targets; the Sniper, SCAN BAGS, Browse and the Market tab send
--- their own searches (A.Search) and read what's listed right now.
Market.SCAN_TIP = "Reads every auction (under a minute) to refresh your price book: the going rates and price history in tooltips, the Vendor / Disenchant / Post advice and the sniper's usual-price targets. "
    .. "The Sniper, SCAN BAGS, Browse and the Market tab don't need it first - they search the auction house live by themselves. "
    .. "Once or twice a day (or when prices feel stale) is plenty. "
    .. "The server allows one per 15 minutes per account; it also runs by itself when you open the auction house unless you turn that off (Auction settings). Also: /ffah scan"

--- Run the full scan now if the account's 15 minutes are up.
function Market:ScanIfDue()
    if not A.Get("market.autoScan", true) then return end
    self:ScanNow()
end

--- Start the full scan by hand (the SCAN AH button, /ffah scan) - with
--- "scan when you open it" off, this is the only way (holyjezus, 10-04).
--- Returns true when it started, or false and why not.
function Market:ScanNow()
    if scan then return false, "a full scan is already running." end
    if not A.IsOpen() then return false, "open the auction house first." end
    if not AH.ReplicateItems then return false, "this client can't do a full scan." end
    local wait = self:NextScanIn()
    if wait > 0 then
        return false, string.format("the server allows one full scan per 15 minutes - the next one in %d min.",
            math.ceil(wait / 60))
    end
    scan = { phase = "waiting", started = GetTime(), events = 0, lastN = -1, stableAt = GetTime() }
    local was = A.From("Full scan")
    Market.asking, Market.askedAt = true, GetTime()
    local ok = pcall(AH.ReplicateItems)
    Market.asking = false
    A.From(was)
    if not ok then scan = nil return false, "the auction house refused the scan." end
    -- Stamp it now: even with no answer, the server has used the account's
    -- scan, so trying again before 15 minutes would get nothing.
    A.DB().lastFullScan = now()
    driver:Show()
    A:Fire("MARKET_SCAN_STARTED")
    return true
end

function Market:Scanning() return scan ~= nil end

--- For the progress bar: "waiting" (asking the server), "reading" or
--- "finishing" (working out prices), rows read so far and the total. nil
--- when no scan is running.
function Market:Progress()
    local s = scan
    if not s then return nil end
    return s.phase, s.i or 0, s.n or 0
end

--- Seconds until the next full scan is allowed (0 when due).
function Market:NextScanIn()
    return math.max(0, (A.DB().lastFullScan or 0) + SCAN_COOLDOWN - now())
end

--------------------------------------------------------------- Deposits

-- The deposit, as a share of the vendor price, for each posting duration.
-- Measured from the auction house itself the first time it's open with a
-- sellable item in your bags (CalculateItemDeposit), and remembered.
local DEFAULT_DEPOSIT = { 0.05, 0.15, 0.30 }   -- a guess until measured
-- A measured rate over twice the usual one is a bad read, never a deposit: the item it
-- was measured on had a client sell price far below what it really sells
-- for (common on Forever - core's VendorPrices exists for it), and it made
-- every craft's auction profit look like a loss (Wrest, 11-05: Sulfuric
-- Acid, 2s 4c to make, 2s 98c on the AH, shown as -2s 63c).
local function plausible(dur, r) return r <= (DEFAULT_DEPOSIT[dur] or 0.15) * 2 end

local function measureDeposits()
    if not (AH.CalculateItemDeposit and ItemLocation) then return end
    for _, bag in ipairs((F.API.PlayerBags and F.API.PlayerBags()) or { 0, 1, 2, 3, 4 }) do
        for slot = 1, (F.API.GetContainerNumSlots(bag) or 0) do
            local info = F.API.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if id and not (info.isBound) then
                local vendor = select(11, F.API.GetItemInfo(id))
                local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
                if vendor and vendor >= 100 and loc and AH.IsSellItemValid(loc, false)
                    and AH.GetItemCommodityStatus(loc) ~= (Enum.ItemCommodityStatus and Enum.ItemCommodityStatus.Commodity or 2) then
                    local ratios = {}
                    for dur = 1, 3 do
                        local ok, dep = pcall(AH.CalculateItemDeposit, loc, dur, 1)
                        local r = ok and type(dep) == "number" and dep > 0 and dep / vendor
                        if r and plausible(dur, r) then ratios[dur] = r end
                    end
                    if ratios[1] or ratios[2] or ratios[3] then
                        A.DB().depositRatio = ratios
                        return
                    end
                end
            end
        end
    end
end

--- The deposit for one of an item, at your posting duration.
--- An item that doesn't stack pays at least 1s a posting on Forever
--- (Walord 11-11). `unstackable`: gear, bags, wands.
Market.MIN_DEPOSIT = 100

function Market.Deposit(vendor, unstackable)
    if unstackable then
        return math.max(Market.MIN_DEPOSIT, Market.Deposit(vendor, false))
    end
    if not vendor or vendor <= 0 then return 0 end
    local dur = A.Get("post.duration", 2)
    local r = (A.DB().depositRatio or {})[dur]
    -- (A rate saved before the check above is checked here too.)
    if type(r) ~= "number" or not plausible(dur, r) then r = DEFAULT_DEPOSIT[dur] or 0.15 end
    return math.floor(vendor * r + 0.5)
end

A:On("OPENED", function()
    pcall(measureDeposits)
    C_Timer.After(3, function() Market:ScanIfDue() end)
end)

------------------------------------------------------------- Disenchanting

-- Classic's disenchant odds, by item level, checked against thousands of
-- logged disenchants (the Enchantrix logs). Armour gives mostly dust,
-- weapons mostly essence. Item level 15 and below never gives a shard -
-- the first table here said 5% from level 11, which was wrong (0.3.0).
-- Forever may differ, so the addon also LEARNS from your own disenchants
-- (below) and uses those odds once it has enough.
local DUST = { strange = 10940, soul = 11083, vision = 11137, dream = 11176, illusion = 16204 }
local ESS = { lmagic = 10938, gmagic = 10939, lastral = 10998, gastral = 11082, lmystic = 11134,
    gmystic = 11135, lnether = 11174, gnether = 11175, leternal = 16202, geternal = 16203 }
local SHARD = { sglim = 10978, lglim = 11084, sglow = 11138, lglow = 11139, srad = 11177, lrad = 11178,
    sbril = 14343, lbril = 14344, nexus = 20725 }

-- Greens: upper item level; dust, essence, shard as { itemID, min, max };
-- then the armour chances (dust, essence, shard). Weapons swap dust and
-- essence.
local GREEN = {
    { 15, { DUST.strange, 1, 2 }, { ESS.lmagic, 1, 2 }, nil, 80, 20, 0 },
    { 20, { DUST.strange, 2, 3 }, { ESS.gmagic, 1, 2 }, { SHARD.sglim, 1, 1 }, 75, 20, 5 },
    { 25, { DUST.strange, 4, 6 }, { ESS.lastral, 1, 2 }, { SHARD.sglim, 1, 1 }, 75, 15, 10 },
    { 30, { DUST.soul, 1, 2 }, { ESS.gastral, 1, 2 }, { SHARD.lglim, 1, 1 }, 75, 20, 5 },
    { 35, { DUST.soul, 2, 5 }, { ESS.lmystic, 1, 2 }, { SHARD.sglow, 1, 1 }, 75, 20, 5 },
    { 40, { DUST.vision, 1, 2 }, { ESS.gmystic, 1, 2 }, { SHARD.lglow, 1, 1 }, 75, 20, 5 },
    { 45, { DUST.vision, 2, 5 }, { ESS.lnether, 1, 2 }, { SHARD.srad, 1, 1 }, 75, 20, 5 },
    { 50, { DUST.dream, 1, 2 }, { ESS.gnether, 1, 2 }, { SHARD.lrad, 1, 1 }, 75, 20, 5 },
    { 55, { DUST.dream, 2, 5 }, { ESS.leternal, 1, 2 }, { SHARD.sbril, 1, 1 }, 75, 20, 5 },
    { 60, { DUST.illusion, 1, 2 }, { ESS.geternal, 1, 2 }, { SHARD.lbril, 1, 1 }, 75, 20, 5 },
    { 999, { DUST.illusion, 2, 5 }, { ESS.geternal, 2, 3 }, { SHARD.lbril, 1, 1 }, 75, 20, 5 },
}
local BLUE = {
    { 25, SHARD.sglim }, { 30, SHARD.lglim }, { 35, SHARD.sglow }, { 40, SHARD.lglow },
    { 45, SHARD.srad }, { 50, SHARD.lrad }, { 55, SHARD.sbril }, { 999, SHARD.lbril },
}
local PURPLE = {
    { 45, { SHARD.srad, 2, 4 } }, { 50, { SHARD.lrad, 2, 4 } }, { 55, { SHARD.sbril, 2, 4 } },
    { 60, { SHARD.nexus, 1, 1 } }, { 999, { SHARD.nexus, 1, 2 } },
}

-- Three lesser essences make one greater and a greater splits into three
-- lesser, so neither sells for more than the other form allows: a lesser
-- is worth at most a third of a greater, a greater at most three lesser
-- (SkullCandyEdit, 10-09). Keyed by essence: { the other form, how many of
-- the other make one of this }.
local ESSENCE_PAIR = {}
for _, p in ipairs({ { ESS.lmagic, ESS.gmagic }, { ESS.lastral, ESS.gastral }, { ESS.lmystic, ESS.gmystic },
    { ESS.lnether, ESS.gnether }, { ESS.leternal, ESS.geternal } }) do
    ESSENCE_PAIR[p[1]] = { p[2], 1 / 3 }
    ESSENCE_PAIR[p[2]] = { p[1], 3 }
end

--- The lowest price of a disenchanting material, essences at the cheaper
--- of their two forms. Then which form set it: nil, or the other form's
--- itemID when that was cheaper. nil when neither has a price yet.
function Market:MatLow(itemID)
    itemID = tonumber(itemID) or itemID
    local m = self:Get(tostring(itemID))
    local low = m and m.low
    local pair = ESSENCE_PAIR[itemID]
    if not pair then return low end
    local o = self:Get(tostring(pair[1]))
    local via = o and o.low and math.ceil(o.low * pair[2])
    if via and (not low or via < low) then return via, pair[1] end
    return low
end
Market.ESSENCE_PAIR = ESSENCE_PAIR

--- MatLow for the sniper (MONEY SAFETY 2.8.7): each form's price from
--- your own scans since `since` (Market:BuyLow); a shared price - of either
--- form - only when it is lower. nil without a recent price of your own
--- for either form. Then the form that set it (as MatLow) and when you saw
--- the price of yours it rests on.
function Market:BuyMatLow(itemID, since)
    itemID = tonumber(itemID) or itemID
    local pair = ESSENCE_PAIR[itemID]
    local forms = { { itemID, 1 } }
    if pair then forms[2] = { pair[1], pair[2] } end
    local best, via, ownT, anyOwn
    for _, f in ipairs(forms) do
        local key = tostring(f[1])
        local own, t = self:BuyLow(key, since)
        local v = own and math.ceil(own * f[2])
        if v then
            anyOwn = true
            if not best or v < best or (v == best and ownT and t and t > ownT) then
                best, via, ownT = v, f[1] ~= itemID and f[1] or nil, t
            end
        else
            -- No price of yours for this form: a shared one may still
            -- only lower it (checked below, once one of yours exists).
            local e = self:Get(key)
            local sv = type(e) == "table" and e.low and e.low > 0 and (not since or (tonumber(e.t) or 0) >= since)
                and math.ceil(e.low * f[2]) or nil
            f.shared = sv
        end
    end
    if not anyOwn then return nil end
    for _, f in ipairs(forms) do
        if f.shared and f.shared < best then best = f.shared end
    end
    return best, via, ownT
end

--- A material's "recent typical" price (sageris 11-21): the middle of its
--- daily lowest going rates over the last `days` days (today and the days
--- before; 3 unless given) - the lower one with an even count, like
--- Market:Usual - essences at the cheaper of their two forms (as MatLow).
--- nil when no day in that span has a rate. Only ever used to make a
--- material worth LESS than its price now (Market:DisenchantSpread's
--- `typical`), never more.
Market.TYPICAL_DAYS = 3
function Market:MatTypical(itemID, days)
    itemID = tonumber(itemID) or itemID
    days = tonumber(days) or Market.TYPICAL_DAYS
    local book = self.Book()
    local after = today() - days
    local function mid(key)
        local d = book.days[key]
        if type(d) ~= "table" then return nil end
        local lows = {}
        for day, v in pairs(d) do
            if type(day) == "number" and day > after and type(v) == "table" and tonumber(v[1]) and v[1] > 0 then
                lows[#lows + 1] = v[1]
            end
        end
        if #lows == 0 then return nil end
        table.sort(lows)
        return lows[math.floor((#lows + 1) / 2)]
    end
    local best = mid(tostring(itemID))
    local pair = ESSENCE_PAIR[itemID]
    if pair then
        local o = mid(tostring(pair[1]))
        local via = o and math.ceil(o * pair[2])
        if via and (not best or via < best) then best = via end
    end
    return best and math.floor(best + 0.5) or nil
end

local LEARN_MIN = 15   -- disenchants in a band before your own odds are used

-- Green WEAPONS of item level 21-30 give Greater Magic Essence, never an
-- astral one; their dust and shard still follow the level (a viewer's Dire
-- Wand, ilvl 26: Greater Magic twice, priced as Greater Astral - 10-17).
-- Blizzard's Classic realms do it for every such weapon: Wowhead Classic's
-- counts for all 127 seen (Dire Wand: 889 Greater Magic, 203 Soul Dust, 62
-- Large Glimmering of 1154), and no weapon ever gave an astral essence.
-- Research: D:/AddonVersions/Data/de_research (README.md).
local function essenceOf(row, weapon)
    if weapon and (row[1] == 25 or row[1] == 30) then return { ESS.gmagic, 1, 2 } end
    return row[3]
end

-- Items that still don't disenchant by their level, as the upper item
-- level of the band they really disenchant as (none known yet - the
-- weapon rule above covered every case found; your own and shared
-- disenchants add more).
local KNOWN_BAND = {}
Market.KNOWN_BAND = KNOWN_BAND

-- Which bands a disenchant result can come from, per quality: an essence
-- belongs to one band, dusts and shards to a few. A result that doesn't
-- fit the band we priced the item at shows the item is off (above).
-- With how many it gives: Strange Dust comes 1-2 at 5-15, 2-3 at 16-20
-- and 4-6 at 21-25, so four of them say 21-25.
-- Green weapons have their own map (their essence, above).
local MAT_BANDS = { [2] = {}, [3] = {}, [4] = {} }
local MAT_WEAPON = {}
local function matBand(map, m, up)
    if not m then return end
    local id, lo, hi = m, 1, 1
    if type(m) == "table" then id, lo, hi = m[1], m[2], m[3] end
    map[id] = map[id] or {}
    map[id][up] = { lo, hi }
end
for _, row in ipairs(GREEN) do
    matBand(MAT_BANDS[2], row[2], row[1]) matBand(MAT_BANDS[2], row[3], row[1])
    matBand(MAT_WEAPON, row[2], row[1]) matBand(MAT_WEAPON, essenceOf(row, true), row[1])
    if row[4] then matBand(MAT_BANDS[2], row[4], row[1]) matBand(MAT_WEAPON, row[4], row[1]) end
end
for _, row in ipairs(BLUE) do matBand(MAT_BANDS[3], row[2], row[1]) end
for _, row in ipairs(PURPLE) do matBand(MAT_BANDS[4], row[2], row[1]) end
local function matsFor(quality, weapon)
    if quality == 2 and weapon then return MAT_WEAPON end
    return MAT_BANDS[quality]
end
local function rowsFor(q) return q == 2 and GREEN or q == 3 and BLUE or PURPLE end

--- The band an item's item level puts it in (index into its rows).
local function levelIndex(quality, ilvl)
    for i, row in ipairs(rowsFor(quality)) do
        if (ilvl or 1) <= row[1] then return i end
    end
end

--- Is this band believable for the item? A real band of its quality, and
--- at most `maxOff` bands (default two, 10 levels) from where its item
--- level puts it - the check that keeps a stray loot window or a bad
--- shared message from moving an item somewhere silly. Shared corrections
--- get one band at most (MONEY SAFETY 2.8.7).
function Market.PlausibleBand(itemID, up, maxOff)
    local _, _, quality, ilvl = F.API.GetItemInfo(itemID)
    if not quality or not MAT_BANDS[quality] then return false end
    local li = levelIndex(quality, ilvl)
    for i, row in ipairs(rowsFor(quality)) do
        if row[1] == up then return li ~= nil and math.abs(i - li) <= (maxOff or 2) end
    end
    return false
end

local function itemIdOf(itemID, link)
    return tonumber(itemID) or (link and tonumber(link:match("item:(%d+)")))
end

-- MONEY SAFETY (2.8.7, sageris 11-19): disenchant corrections shared by
-- other players (and your own from before 2.8.7, which could be learned
-- from how MANY materials came - a yield bonus read as the next band up)
-- never make the sniper pay more on one player's word:
--   db.deSharedBy[itemID] = { [user] = band }  who said what (a negative
--       band: said by an older ForeverForge, whose learning could be
--       fooled by counts - it never counts toward raising a value)
--   db.deShared[itemID]   the band tooltips show (most users; ties: the
--       lower band). Entries from before 2.8.7 have no names: shown only.
--   db.deItemOld[itemID]  your own correction from before 2.8.7: priced
--       by, never shared, and the sniper only lets it LOWER a value until
--       a disenchant confirms it.
--   db.deItemCount[itemID] your correction was told by counts only: kept
--       for you, never shared.
--   db.deBadSharer[user] = { n, t }  a user whose correction your own
--       disenchant proved wrong: their corrections are dropped, no more
--       taken for a week, and a second one (within 30 days) mutes them
--       (Share.Mute).
-- The sniper (Market.BuyBands, Sniper's deValue): a shared band only
-- counts when it makes the item worth LESS. MONEY SAFETY (2.8.8, audit
-- 11-19): it never makes it worth more, however many agree - "users" are
-- character names, and one player's alts could out-vote everyone.
-- Tooltips still show it (Market.ItemBand), and /ffah bands lists it.
local SHARED_BAND_OFF = 1      -- bands a shared correction may move an item
local BAND_NAMES = 6           -- users kept per item
local BAND_ITEMS = 5000
local BAD_FOR = 7 * 86400       -- no corrections taken from them
local BAD_KEEP = 30 * 86400     -- how long being proved wrong is remembered

local function deDB()
    local db = A.DB()
    if db.deTrust ~= 1 then
        -- Saved before 2.8.7: your corrections can't be told apart from
        -- ones learned by counts; one-user verifications are dropped.
        db.deItemOld = db.deItemOld or {}
        for id in pairs(db.deItem or {}) do db.deItemOld[id] = true end
        db.deVerShared = nil
        db.deTrust = 1
    end
    return db
end
Market.DEDB = deDB   -- (tests)

local function sharedBandsOn() return A.Get("market.sharedBands", true) ~= false end

--- The band an item really disenchants as when it's off its level, and
--- whose it is ("yours", "shared", "known"). nil = by item level.
--- `mode`: nil = what tooltips price by (yours, else the shared one, else
--- the known list); true = no shared one; "plain" = no shared one and
--- not your own from before 2.8.7; a number = that band.
function Market.ItemBand(itemID, link, mode)
    local id = itemIdOf(itemID, link)
    if not id then return nil end
    if type(mode) == "number" then return mode, "forced" end
    local db = A.DB and deDB()
    local mine = db and db.deItem and db.deItem[id]
    if mine and not (mode == "plain" and db.deItemOld and db.deItemOld[id]) then return mine, "yours" end
    local shared = mode == nil and sharedBandsOn() and db and db.deShared and db.deShared[id]
    if shared then return shared, "shared" end
    if KNOWN_BAND[id] then return KNOWN_BAND[id], "known" end
    return nil
end

--- Is this item priced by a band another user shared (not your own
--- disenchants)?
function Market.UsesSharedBand(itemID, link)
    local _, how = Market.ItemBand(itemID, link)
    return how == "shared"
end

--- The users behind a shared band for an item, as words ("ann, bob"),
--- and how many of them use the new learning. nil when nobody.
local function bandUsers(db, id, up)
    local rec = db.deSharedBy and db.deSharedBy[id]
    local names, newer = {}, 0
    for who, b in pairs(type(rec) == "table" and rec or {}) do
        if math.abs(b) == up then
            names[#names + 1] = who
            if b > 0 then newer = newer + 1 end
        end
    end
    if #names == 0 then return nil, 0 end
    table.sort(names)
    return table.concat(names, ", "), newer, #names
end

--- The band tooltips show for an item from what users said (most users;
--- ties: the lower band).
local function pickShown(db, id)
    local rec = db.deSharedBy and db.deSharedBy[id]
    if type(rec) ~= "table" or next(rec) == nil then
        if db.deSharedBy then db.deSharedBy[id] = nil end
        if db.deShared then db.deShared[id] = nil end
        return
    end
    local count = {}
    for _, b in pairs(rec) do count[math.abs(b)] = (count[math.abs(b)] or 0) + 1 end
    local best
    for up, n in pairs(count) do
        if not best or n > count[best] or (n == count[best] and up < best) then best = up end
    end
    db.deShared = db.deShared or {}
    db.deShared[id] = best
end

--- What the sniper prices an item's disenchant by besides its plain band
--- (yours, else the known list, else its level): nil when nothing else
--- applies, else { { band, raise = may it RAISE the value (2.8.8: never
--- for a shared band), from = whose }, ... }.
--- Then whether your disenchants or Classic's records confirm the plain band.
function Market.BuyBands(itemID, link)
    local id = itemIdOf(itemID, link)
    if not id then return nil end
    local db = deDB()
    local mine = db.deItem and db.deItem[id]
    if mine and not (db.deItemOld and db.deItemOld[id]) then return nil end
    local plain = Market.ItemBand(id, link, "plain")
    local out, seen = {}, {}
    local function add(up, raise, from)
        if not up or seen[up] or up == plain then return end
        seen[up] = true
        out[#out + 1] = { band = up, raise = raise, from = from }
    end
    if mine then add(mine, false, "your disenchants before 2.8.7") end
    if sharedBandsOn() then
        local rec = db.deSharedBy and db.deSharedBy[id]
        if type(rec) == "table" then
            for _, b in pairs(rec) do
                local up = math.abs(b)
                if not seen[up] then
                    local names = bandUsers(db, id, up)
                    add(up, false, names)
                end
            end
        elseif db.deShared and db.deShared[id] then
            add(db.deShared[id], false, "another player")
        end
    end
    if #out == 0 then return nil end
    -- Your disenchants or Classic's records confirm the plain band: nothing
    -- shared may raise it.
    local confirmed = Market.DEVerifiedAt and Market.DEVerifiedAt(id, link, "plain") or false
    if confirmed then for _, c in ipairs(out) do c.raise = false end end
    return out, confirmed
end

--- Corrections found by your own disenchants, to share (Share.lua): not
--- ones from before 2.8.7 and not ones told by counts alone.
function Market.ItemBandsToShare()
    local db = A.DB and deDB()
    local out = {}
    for id, up in pairs(db and db.deItem or {}) do
        if not (db.deItemOld and db.deItemOld[id]) and not (db.deItemCount and db.deItemCount[id]) then out[id] = up end
    end
    return out
end

--- A correction another user (`from`) found; `v` = their payload version
--- (3 and up: the 2.8.7 learning). Noted when it's believable (one band
--- from the item's level at most), you haven't found your own, two of
--- your disenchants haven't confirmed another band, and that user's
--- corrections haven't been proved wrong lately.
function Market.TakeSharedBand(id, up, from, v)
    id, up = tonumber(id), tonumber(up)
    if not (id and up and id > 0 and id < 1e7) then return false end
    if type(from) ~= "string" then return false end
    local who = string.lower((from:gsub("%-.*$", "")))   -- realm left off (Share's nameKey)
    if who == "" then return false end
    local db = deDB()
    if db.deItem and db.deItem[id] then return false end
    local rec = db.deVerify and db.deVerify[id]
    if type(rec) == "table" and rec.up ~= up and (rec.n or 0) >= 2 then return false end
    local bad = db.deBadSharer and db.deBadSharer[who]
    if type(bad) == "table" and time() - (bad.t or 0) < BAD_FOR then return false end
    if not Market.PlausibleBand(id, up, SHARED_BAND_OFF) then return false end
    db.deSharedBy = db.deSharedBy or {}
    local by = db.deSharedBy[id]
    if type(by) ~= "table" then
        local n = tonumber(db.deSharedByN) or 0
        if n >= BAND_ITEMS then return false end
        by = {}
        db.deSharedBy[id] = by
        db.deSharedByN = n + 1
    end
    local val = (tonumber(v) or 0) >= 3 and up or -up
    if by[who] == val then return false end
    if by[who] == nil then
        local names = 0
        for _ in pairs(by) do names = names + 1 end
        if names >= BAND_NAMES then return false end
    end
    by[who] = val
    pickShown(db, id)
    return true
end

--- Your own disenchant of item `id` gave results that can only come from
--- the bands in `possible`: every shared correction outside them is wrong.
--- Its users' corrections all go, none are taken for a week, and a user
--- proved wrong twice is muted (Share.Mute).
local function sharedProvedWrong(db, id, possible)
    local rec = db.deSharedBy and db.deSharedBy[id]
    local wrong = {}
    for who, b in pairs(type(rec) == "table" and rec or {}) do
        if not possible[math.abs(b)] then wrong[#wrong + 1] = who end
    end
    if type(rec) ~= "table" and db.deShared and db.deShared[id] and not possible[db.deShared[id]] then
        db.deShared[id] = nil   -- (from before 2.8.7: no name to hold to it)
    end
    if #wrong == 0 then return end
    db.deBadSharer = db.deBadSharer or {}
    for who, b in pairs(db.deBadSharer) do
        if type(b) ~= "table" or time() - (b.t or 0) > BAD_KEEP then db.deBadSharer[who] = nil end
    end
    for _, who in ipairs(wrong) do
        local b = db.deBadSharer[who] or { n = 0 }
        b.n, b.t = (b.n or 0) + 1, time()
        db.deBadSharer[who] = b
        for item, by in pairs(db.deSharedBy) do
            if type(by) == "table" and by[who] ~= nil then
                by[who] = nil
                pickShown(db, item)
            end
        end
        if b.n >= 2 and A.Share and A.Share.Mute then pcall(A.Share.Mute, who, "disenchant corrections proved wrong") end
    end
end

--- Shared disenchant corrections, as lines for /ffah bands.
function Market.SharedBandLines(max)
    local db = deDB()
    local out, n = {}, 0
    for id, by in pairs(db.deSharedBy or {}) do
        n = n + 1
        if #out < (max or 30) and type(by) == "table" then
            local name = (F.API.GetItemInfo(id)) or ("item " .. id)
            local parts = {}
            local bands = {}
            for _, b in pairs(by) do bands[math.abs(b)] = true end
            for up in pairs(bands) do
                local names, newer, all = bandUsers(db, id, up)
                parts[#parts + 1] = string.format("band %d by %s%s", up, names or "?",
                    (all or 0) > newer and " (older ForeverForge)" or "")
            end
            table.sort(parts)
            local plain = Market.ItemBand(id, nil, "plain")
            out[#out + 1] = string.format("%s: %s; its own band %s", name, table.concat(parts, "; "),
                plain and tostring(plain) or "by item level")
        end
    end
    for id, up in pairs(db.deShared or {}) do
        if not (db.deSharedBy and db.deSharedBy[id]) then
            n = n + 1
            if #out < (max or 30) then
                out[#out + 1] = string.format("%s: band %d (from before 2.8.7, no name - shown only)",
                    (F.API.GetItemInfo(id)) or ("item " .. id), up)
            end
        end
    end
    table.sort(out)
    return out, n
end

--- Which band an item falls in: the table row, its quality, whether it's a
--- weapon, and a key for learning ("2:a:15" = green armour up to item
--- level 15). nil if it can't be disenchanted.
local function band(itemID, link, mode)
    -- Gear the game won't disenchant (the enchanter-made wands, PvP rank
    -- rewards...): core's list from the game's item data.
    if F.NoDisenchant and F.NoDisenchant(itemID or link) then return nil end
    local _, _, quality, ilvl, _, _, _, _, _, _, _, classID = F.API.GetItemInfo(link or itemID)
    if not (classID == 2 or classID == 4) or not quality or quality < 2 or quality > 4 then return nil end
    if C_Item and C_Item.GetDetailedItemLevelInfo and link then
        local ok, eff = pcall(C_Item.GetDetailedItemLevelInfo, link)
        if ok and eff then ilvl = eff end
    end
    ilvl = ilvl or 1
    local rows = quality == 2 and GREEN or quality == 3 and BLUE or PURPLE
    local own = Market.ItemBand and Market.ItemBand(itemID, link, mode)
    if own then
        for _, row in ipairs(rows) do
            if row[1] == own then
                return row, quality, classID == 2, string.format("%d:%s:%d", quality, classID == 2 and "w" or "a", row[1])
            end
        end
    end
    for _, row in ipairs(rows) do
        if ilvl <= row[1] then
            return row, quality, classID == 2, string.format("%d:%s:%d", quality, classID == 2 and "w" or "a", row[1])
        end
    end
end

local function tableResults(row, quality, weapon)
    if quality == 2 then
        local dustC, essC, shardC = row[5], row[6], row[7]
        if weapon then dustC, essC = essC, dustC end
        local ess = essenceOf(row, weapon)
        local out = {
            { dustC, row[2][1], row[2][2], row[2][3] },
            { essC, ess[1], ess[2], ess[3] },
        }
        if row[4] and shardC > 0 then out[3] = { shardC, row[4][1], row[4][2], row[4][3] } end
        table.sort(out, function(a, b) return a[1] > b[1] end)
        return out
    elseif quality == 3 then
        return { { 100, row[2], 1, 1 } }
    else
        return { { 100, row[2][1], row[2][2], row[2][3] } }
    end
end

local function learned(key)
    local db = A.DB()
    db.deLearn = db.deLearn or {}
    return db.deLearn, db.deLearn[key]
end

--- What an item disenchants into: a list of { chance, itemID, min, max },
--- then where the odds came from ("yours" or "classic") and how many of
--- your disenchants are behind them. nil if it can't be disenchanted.
--- `mode`: which band (see Market.ItemBand; nil = what tooltips use).
function Market.DisenchantResults(itemID, link, mode)
    local row, quality, weapon, key = band(itemID, link, mode)
    if not row then return nil end
    local _, mine = learned(key)
    if mine and (mine.n or 0) >= LEARN_MIN then
        local out = {}
        for id, r in pairs(mine.r or {}) do
            out[#out + 1] = { math.floor(r.hits / mine.n * 100 + 0.5), id, r.min, r.max }
        end
        table.sort(out, function(a, b) return a[1] > b[1] end)
        if #out > 0 then return out, "yours", mine.n end
    end
    return tableResults(row, quality, weapon), "classic", mine and mine.n or 0
end

-- Verified disenchant tables (the sniper's DE SAFETY, Walord 10-17): an
-- item counts as verified when two of your disenchants agreed with its
-- table or Classic's recorded results do (DEVerified.lua). Always for the
-- band it's priced at now - a correction un-verifies it until disenchants
-- confirm the new band. Other users' verifications (two different users
-- agreeing) are shown, but never let the sniper buy (MONEY SAFETY 2.8.7,
-- sageris 11-19: Market.DEVerifiedForBuy).
local VERIFY_N = 2
local SHARED_VERIFY_N = 2      -- different users who must agree (shown only)
local SHARED_VERIFY_NAMES = 6  -- names kept per item
local SHARED_VERIFY_ITEMS = 5000
Market.SHARED_VERIFY_N = SHARED_VERIFY_N

-- Who verified what: db.deVerBy[itemID] = { [user] = band, ... }. The old
-- deVerShared (2.8.6 and before: one user's word, no names) is dropped -
-- other users send theirs again whenever prices are shared.
local function verBy(db)
    if db.deVerShared ~= nil then db.deVerShared = nil end
    if type(db.deVerBy) ~= "table" then db.deVerBy, db.deVerByN = {}, 0 end
    return db.deVerBy
end

--- How many different users verified this item at this band.
local function sharedVerifiers(db, id, up)
    local rec = db.deVerBy and db.deVerBy[id]
    if type(rec) ~= "table" then return 0 end
    local n = 0
    for _, b in pairs(rec) do if b == up then n = n + 1 end end
    return n
end
local preText, PRE
function Market.SetPreverified(s) preText, PRE = s, nil end
local function preverified()
    if not PRE then
        PRE = {}
        for id, up in (preText or ""):gmatch("(%d+):(%d+)") do PRE[tonumber(id)] = tonumber(up) end
    end
    return PRE
end

--- Is this item's table verified by YOUR disenchants or Classic's records,
--- at the band `mode` gives (see Market.ItemBand)? true plus how
--- ("yours", "classic"), or false.
function Market.DEVerifiedAt(itemID, link, mode)
    local id = itemIdOf(itemID, link)
    if not id then return false end
    local row = band(id, link, mode)
    if not row then return false end
    local up, db = row[1], deDB()
    local rec = db.deVerify and db.deVerify[id]
    if rec and rec.up == up and (rec.n or 0) >= VERIFY_N then return true, "yours" end
    if preverified()[id] == up then return true, "classic" end
    return false
end

--- Is this item's disenchant table verified? true plus how ("yours",
--- "shared", "classic"), or false. Not disenchantable: false. (What the
--- tooltips and lists say - the sniper uses Market.DEVerifiedForBuy.)
function Market.DEVerified(itemID, link)
    local ok, how = Market.DEVerifiedAt(itemID, link)
    if ok then return ok, how end
    local id = itemIdOf(itemID, link)
    local row = id and band(id, link)
    if not row then return false end
    local db = deDB()
    if db.deVerShared ~= nil then verBy(db) end
    if sharedVerifiers(db, id, row[1]) >= SHARED_VERIFY_N then return true, "shared" end
    return false
end

--- DE SAFETY's check (MONEY SAFETY 2.8.7): verified by your own
--- disenchants or Classic's records only - at the item's own band or the
--- band tooltips price it by. Other users' word never counts here.
function Market.DEVerifiedForBuy(itemID, link)
    local ok, how = Market.DEVerifiedAt(itemID, link, "plain")
    if ok then return ok, how end
    return Market.DEVerifiedAt(itemID, link)
end

--- How many of your disenchants agree with the item's table so far.
function Market.DEVerifyCount(itemID, link)
    local id = itemIdOf(itemID, link)
    local row = id and band(id, link, true)
    local rec = row and A.DB().deVerify and A.DB().deVerify[id]
    return (rec and rec.up == row[1]) and rec.n or 0, VERIFY_N
end

--- Items your disenchants verified, to share: { {id, band}, ... }.
function Market.VerifiedToShare()
    local out = {}
    for id, rec in pairs(A.DB().deVerify or {}) do
        if (rec.n or 0) >= VERIFY_N and #out < 500 then out[#out + 1] = { id, rec.up } end
    end
    return out
end

--- Another user (`from`) verified this item at this band: noted when it's
--- the band you'd price it at (after any corrections) and believable. It
--- shows as verified once SHARED_VERIFY_N different users agree.
function Market.TakeSharedVerified(id, up, from)
    id, up = tonumber(id), tonumber(up)
    if not (id and up and id > 0 and id < 1e7) then return false end
    if type(from) ~= "string" or from == "" then return false end
    local row = band(id)
    if not row or row[1] ~= up or not Market.PlausibleBand(id, up) then return false end
    local db = deDB()
    local all = verBy(db)
    local who = string.lower((from:gsub("%-.*$", "")))   -- realm left off (Share's nameKey)
    if who == "" then return false end
    local rec = all[id]
    if type(rec) ~= "table" then
        local n = (tonumber(db.deVerByN) or 0)
        if n >= SHARED_VERIFY_ITEMS then return false end
        rec = {}
        all[id] = rec
        db.deVerByN = n + 1
    end
    if rec[who] == up then return false end
    if rec[who] == nil then
        local names = 0
        for _ in pairs(rec) do names = names + 1 end
        if names >= SHARED_VERIFY_NAMES then return false end
    end
    rec[who] = up
    return true
end

-- Learning: whenever you disenchant anything - Ctrl+Shift, Professions
-- Mode, the Training tab or Blizzard's way - note the item (the one the
-- game locks while the spell is aimed at it) and what the loot window holds.
--
-- What a disenchant shows (2.8.7, sageris 11-19): the KIND of material
-- tells the band - an essence or a shard belongs to one band, a dust to a
-- few. HOW MANY came can be more than the table says (a yield bonus, or
-- luck): more never moves an item up a band, it only means you got lucky.
-- So an item moves to another band when the kinds can't come from the one
-- it's priced at - up to the LOWEST band they can come from; and down
-- when fewer came than its band gives (told by counts: kept for you,
-- never shared). Learning compares with your own band, never a shared
-- one, and a result that rules out a shared correction proves it wrong.
local DISENCHANT = 13262
local pending

local learn = CreateFrame("Frame")
for _, e in ipairs({ "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
    "ITEM_LOCK_CHANGED", "LOOT_READY" }) do pcall(learn.RegisterEvent, learn, e) end
learn:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
    if event == "UNIT_SPELLCAST_SENT" then
        if a1 == "player" and a4 == DISENCHANT then pending = { t = GetTime() } end
    elseif event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        if a1 == "player" and a3 == DISENCHANT then pending = nil end
    elseif event == "ITEM_LOCK_CHANGED" then
        if pending and not pending.link and a1 and a2 and a1 >= 0 then
            local link = C_Container and C_Container.GetContainerItemLink(a1, a2)
            if link and band(nil, link) then pending.link = link end
        end
    elseif event == "LOOT_READY" then
        local p = pending
        pending = nil
        if not (p and p.link and GetTime() - p.t < 15) then return end
        local _, _, _, key = band(nil, p.link, true)
        if not key then return end
        local got = {}
        for i = 1, (GetNumLootItems and GetNumLootItems() or 0) do
            local lootLink = GetLootSlotLink and GetLootSlotLink(i)
            local id = lootLink and tonumber(lootLink:match("item:(%d+)"))
            local _, _, qty = GetLootSlotInfo(i)
            if id and qty and qty > 0 then got[id] = (got[id] or 0) + qty end
        end
        if next(got) == nil then return end
        local row, quality, weapon = band(nil, p.link, true)
        local priced = row[1]
        local mats = matsFor(quality, weapon)
        local function inRange(r, qty) return r and qty >= r[1] and qty <= r[2] end
        local function countsFit(up)
            for mid, qty in pairs(got) do
                local b = mats and mats[mid]
                if b and not inRange(b[up], qty) then return false end
            end
            return true
        end
        -- The bands every result's KIND can come from, and whether fewer
        -- came than the priced band gives.
        local agree, possible, fewer = true, nil, false
        for mid, qty in pairs(got) do
            local b = mats and mats[mid]
            if not b then
                agree = false
            else
                if possible == nil then
                    possible = {}
                    for up in pairs(b) do possible[up] = true end
                else
                    for up in pairs(possible) do if not b[up] then possible[up] = nil end end
                end
                local r = b[priced]
                if r and qty < r[1] then fewer = true end
            end
        end
        if possible and next(possible) == nil then possible = nil end
        local id = itemIdOf(nil, p.link)
        local db = deDB()
        if id and possible then sharedProvedWrong(db, id, possible) end
        local best, byCount
        if possible and not possible[priced] then
            local list = {}
            for up in pairs(possible) do list[#list + 1] = up end
            table.sort(list)
            if #list == 1 or list[1] > priced then
                -- The kind says so: the lowest band it can come from.
                best = list[1]
            else
                -- Below, and only counts tell which: the nearest that fits.
                for _, up in ipairs(list) do
                    if up < priced and countsFit(up) and (not best or up > best) then best = up end
                end
                byCount = best and true or nil
            end
        elseif possible and fewer then
            -- Fewer than its band gives: a lower band the kind allows.
            for up in pairs(possible) do
                if up < priced and countsFit(up) and (not best or up > best) then best = up end
            end
            byCount = best and true or nil
        end
        if best then
            db.deItem = db.deItem or {}
            -- Further than two bands from its level: wait for a second
            -- disenchant that says the same (a loot window from something
            -- else can't move an item on its own).
            if id and not Market.PlausibleBand(id, best) then
                db.deDoubt = db.deDoubt or {}
                if db.deDoubt[id] ~= best then
                    db.deDoubt[id] = best
                    best = nil
                else
                    db.deDoubt[id] = nil
                end
            end
            if id and best and (db.deItem[id] ~= best or (db.deItemOld and db.deItemOld[id])) then
                local was = db.deItem[id]
                db.deItem[id] = best
                if db.deItemOld then db.deItemOld[id] = nil end
                db.deItemCount = db.deItemCount or {}
                db.deItemCount[id] = byCount or nil
                local lo = 1
                for _, r in ipairs(quality == 2 and GREEN or quality == 3 and BLUE or PURPLE) do
                    if r[1] == best then break end
                    lo = r[1] + 1
                end
                if was ~= best and A.Say then
                    A.Say(string.format("%s disenchants like a level %d-%d item on Forever, not its own level - its disenchant value is fixed from now on%s.",
                        p.link, lo, best, byCount and "" or " (and shared with other ForeverForge users)"))
                end
            end
            if not best then return end
            _, _, _, key = band(nil, p.link, true)
        elseif not (possible and possible[priced]) or fewer then
            agree = false
        elseif id and db.deItem and db.deItem[id] == priced and db.deItemOld and db.deItemOld[id] then
            -- Your correction from before 2.8.7, confirmed by what came.
            local only = true
            for up in pairs(possible) do if up ~= priced then only = false end end
            if only then db.deItemOld[id] = nil end
        end
        -- One more disenchant that agrees with the item's table (two
        -- verify it - Market.DEVerified).
        if agree then
            local r2 = band(nil, p.link, true)
            if id and r2 then
                db.deVerify = db.deVerify or {}
                local rec = db.deVerify[id]
                if not rec or rec.up ~= r2[1] then rec = { up = r2[1], n = 0 }; db.deVerify[id] = rec end
                rec.n = rec.n + 1
            end
        end
        local all, mine = learned(key)
        if not mine then mine = { n = 0, r = {} }; all[key] = mine end
        mine.n = mine.n + 1
        for mid, qty in pairs(got) do
            local r = mine.r[mid]
            if not r then r = { hits = 0, min = qty, max = qty }; mine.r[mid] = r end
            r.hits = r.hits + 1
            if qty < r.min then r.min = qty end
            if qty > r.max then r.max = qty end
        end
    end
end)

----------------------------------------------------------- The evaluation

--- The price you'd post at: the lowest now. Posting starts every line on
--- MATCH (2.8.10, Equinox: this auction house doesn't sell the cheapest
--- first), so the advice does too - UNDERCUT is a click on a line.
function Market.PostPrice(low, unstackable)
    if not low or low <= 0 then return nil end
    -- Gear, bags, wands: never under the auction house's 1s floor.
    return math.max(unstackable and 100 or 1, low)
end

--- Does this item not stack (gear, bags, wands)? Those have the 1s floors.
function Market.Unstackable(itemID, link)
    local maxStack = select(8, F.API.GetItemInfo(link or itemID))
    if maxStack then return maxStack <= 1 end
    return isGear(itemID)
end

-- Advice style (Parzival 11-17, approved): one setting for how hopeful
-- the advice is. What it changes is "lost deposits" - the postings that
-- expire before the one that sells. The posting that sells gets its
-- deposit back, so it never counts (it used to: three deposits came off,
-- and Heavy Leather, 1s 50c at a vendor and ~2s 15c on the AH, said
-- Vendor - Wohee).
--   cautious    2 lost deposits (sells on the third try)
--   balanced    (1 - sell rate) / sell rate, 0 to 2; 1 when the sell rate
--               isn't known yet (Market:SellRate). The default.
--   optimistic  none; Hold at a fifth more and 50c more
--   raw         none; no Hold, ties go to the AH, and "Least worth
--               posting" and postage don't count - lowest listing less
--               the 5% cut, nothing else
-- The 5% cut comes off at every level.
local ADVICE_STYLES = {
    cautious = { hold = { 1.33, 100 } },
    balanced = { hold = { 1.33, 100 } },
    optimistic = { hold = { 1.2, 50 } },
    raw = { raw = true },
}
Market.ADVICE_STYLES = ADVICE_STYLES

--- The advice style: "cautious", "balanced", "optimistic" or "raw".
function Market.AdviceStyle()
    local s = A.Get("market.adviceStyle", "balanced")
    return ADVICE_STYLES[s] and s or "balanced"
end

--- How many postings expire (their deposits lost) before one sells, for
--- the advice style - a fraction for Balanced. `key` (a price key) gives
--- Balanced the item's sell rate; without it, or without enough scans, 1.
function Market.LostDeposits(key, style)
    style = ADVICE_STYLES[style] and style or Market.AdviceStyle()
    if style == "cautious" then return MAX_LOST_DEPOSITS end
    if style ~= "balanced" then return 0 end
    local rate
    if key and Market.SellRate then
        local ok, r = pcall(Market.SellRate, Market, key, 2)
        rate = ok and tonumber(r) or nil
    end
    if not rate then return 1 end
    if rate <= 0 then return MAX_LOST_DEPOSITS end
    return math.max(0, math.min(MAX_LOST_DEPOSITS, (1 - rate) / rate))
end

--- What one brings in on the AH: the post price less the 5% cut, less the
--- deposits of the postings that don't sell (Market.LostDeposits - the one
--- that sells is refunded). `key` (optional): the item's price key, for
--- Balanced's sell rate. `lost` (optional): that count, worked out already.
function Market.AfterPostings(postPrice, vendor, unstackable, key, lost)
    if not postPrice then return nil end
    lost = tonumber(lost) or Market.LostDeposits(key)
    local deposits = lost > 0 and lost * Market.Deposit(vendor, unstackable) or 0
    return math.floor(postPrice * (1 - AH_CUT) - deposits + 0.5)
end

--- Is Hold advised at this style? Raw numbers never. Migration (Parzival
--- 11-17): the old "Advise HOLD" toggle is gone, folded into the style -
--- if you had switched it off, Hold stays off until you pick an advice
--- style yourself (picking one says you want that style's Hold).
function Market.HoldOn(style)
    style = ADVICE_STYLES[style] and style or Market.AdviceStyle()
    if ADVICE_STYLES[style].raw then return false end
    if A.Get("market.holdAdvice", true) == false then
        local store = A.Store()
        local picked = store and store.IsSaved and store:IsSaved("market.adviceStyle")
        if not picked then return false end
    end
    return true
end

-- Vendor wins but the AH is close: the tooltip says "Vendor (AH ~1s 38c)"
-- (Parzival 11-17). Close = the AH brings at most a quarter less than the
-- vendor, or at most 50c less (whichever allows more) - or more than the
-- vendor, when "Least worth posting" kept it out.
Market.CLOSE_SHARE, Market.CLOSE_COPPER = 0.25, 50

--- Is `ahNet` close to the `vendor` price (see above)?
function Market.CloseToVendor(vendor, ahNet)
    vendor, ahNet = tonumber(vendor) or 0, tonumber(ahNet)
    if vendor <= 0 or not ahNet or ahNet <= 0 then return false end
    return vendor - ahNet <= math.max(Market.CLOSE_COPPER, vendor * Market.CLOSE_SHARE)
end

--- " (AH ~1s 38c)" for an evaluation whose Vendor advice had a close AH
--- net (out.closeAH from Market:Evaluate), else "".
function Market.CloseText(v)
    local net = type(v) == "table" and v.best == "vendor" and tonumber(v.closeAH)
    if not net then return "" end
    return " (AH ~" .. A.MoneyPlain(net) .. ")"
end

--- The lost deposits as words, for the tooltip ("2 unsold postings",
--- "no unsold postings", "~0.4 unsold postings").
function Market.LostText(lost)
    lost = tonumber(lost) or 0
    if lost <= 0 then return "no unsold postings" end
    if math.abs(lost - math.floor(lost + 0.5)) < 0.05 then
        local n = math.floor(lost + 0.5)
        return n .. " unsold posting" .. (n == 1 and "" or "s")
    end
    return string.format("~%.1f unsold postings", lost)
end

--- Can this character disenchant? IsPlayerSpell first (the check tested in
--- game: C_SpellBook.IsSpellKnown can say false for profession abilities
--- like Disenchant); a yes from either one counts.
function Market.CanDisenchant()
    if IsPlayerSpell then
        local ok, known = pcall(IsPlayerSpell, DISENCHANT)
        if ok and known then return true end
    end
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, known = pcall(C_SpellBook.IsSpellKnown, DISENCHANT)
        if ok and known then return true end
    end
    return false
end

-- An alt's disenchant must beat the vendor price by this much (it has to
-- be mailed over, and a guess at a few coppers isn't worth the trip).
local ALT_DE_MARGIN = 1.2
local ALT_DE_POSTAGE = 30
-- NO SKILL GATE ON FOREVER (Parzival and sageris, tested in game 11-19):
-- any character with Enchanting disenchants any green or better, whatever
-- its item level. Browse, tooltips, Sell or hold and the sniper presets
-- all go by this (whatever core version says otherwise).
Market.DE_NO_GATE = true
-- (Only with DE_NO_GATE off:) until the game's skill table is confirmed
-- (core's probe), an alt only counts with this much skill to spare.
local ALT_DE_SPARE = 25
Market.ALT_DE_SPARE = ALT_DE_SPARE   -- Browse and the sniper presets use it too

--- The spare skill an alt needs over the table (0 with no gate or once
--- the table is confirmed).
function Market.DESpare(assumed)
    if Market.DE_NO_GATE or not assumed then return 0 end
    return ALT_DE_SPARE
end

--- Can a character with this Enchanting disenchant an item that needs
--- `need` (core's DisenchantSkill)? With no gate: any Enchanting at all.
function Market.DESkillOK(skill, need, assumed)
    skill = tonumber(skill) or 0
    if Market.DE_NO_GATE then return skill > 0 end
    return skill >= (tonumber(need) or 0) + Market.DESpare(assumed)
end

--- Your enchanter alt that could disenchant this one (plan GAP-20 /
--- PROF-14): { key, skill, need, at } - an included alt of your faction
--- with enough Enchanting that the item can be mailed to. nil when none,
--- when it can't be disenchanted, or Auction's "alts.deAlt" is off.
function Market.AltDisenchanter(itemID, link)
    if not (A.AltOn and A.AltOn("deAlt")) then return nil end
    local Alts = F.Alts
    if not (Alts.Disenchanters and Alts.CanReach) then return nil end
    local item = link or itemID
    local ok, list, assumed = pcall(Alts.Disenchanters, Alts, item, {})
    if not ok or type(list) ~= "table" then return nil end
    local me = F.PlayerKey()
    for _, r in ipairs(list) do
        local enough = Market.DESkillOK(r.skill, r.need, assumed) and (Market.DE_NO_GATE or r.can)
        if enough and not r.isMe and r.key ~= me then
            local okR, reach = pcall(Alts.CanReach, Alts, me, r.key, item)
            if okR and reach == true then
                return { key = r.key, skill = r.skill, need = r.need, at = r.at }
            end
        end
    end
    return nil
end

--- Everything the tooltip shows, for one item. `canTrade` false for
--- soulbound; `canDE` when this character can disenchant; `vendorPrice`
--- and `vendorHow` (see Tooltip.lua sellPrice) when the caller knows them.
--- The vendor price is what a vendor really pays (seen at a vendor, with
--- ForeverForge 1.29.0+); deposits stay on the item data's price, which is
--- what the deposit ratio was measured against. `altDE` (from
--- Market.AltDisenchanter, tradeable items only): an enchanter alt - its
--- disenchant counts when it beats the vendor price plus a margin, and
--- then out.best is "altde" with out.deAlt = it.
--- `ctx` (optional) says which copy it is, for its random suffix: { guid }
--- or { bag, slot } or { loc } (see A.SuffixOf).
---
--- A random-suffix item is priced by its own suffix only - never by the
--- plain item or another suffix. With no price for its suffix yet,
--- `noSuffixPrice` is set and, tradeable, the recommendation is "check"
--- (look at the auction house first): no vendor or disenchant advice on
--- missing prices (tomzi1: 4g gloves said "Disenchant", 0.11.3).
-- (Hold's margin and least gain are each advice style's - ADVICE_STYLES.)

--- Postage per item when you post from your bank alt and this isn't it
--- (market.postFromBankAlt, market.postage - 30c a letter by default).
function Market.Postage()
    if not A.Get("market.postFromBankAlt", false) then return 0 end
    local AL = F.Alts
    if not (AL and AL.IsBank and AL.WithRole) then return 0 end
    local okB, mine = pcall(AL.IsBank, AL, F.PlayerKey())
    if okB and mine then return 0 end
    local okW, banks = pcall(AL.WithRole, AL, "bank")
    if not (okW and type(banks) == "table" and next(banks)) then return 0 end
    return math.max(0, tonumber(A.Get("market.postage", 30)) or 30)
end

--- The least an item must GAIN over the vendor price at the auction house
--- (what posting brings after the cut and lost deposits, less what a
--- vendor pays - Parzival 11-17; it was the whole amount before) for
--- "Post on AH" or "Hold" to be advised over a vendor that buys it, in
--- copper; 0 = off. The setting is in silver. Raw numbers ignores it.
function Market.MinAhValue()
    local s = tonumber(A.Get("market.minAhValue", 0)) or 0
    return math.max(0, math.floor(s * 100 + 0.5))
end

function Market:Evaluate(itemID, link, canTrade, canDE, vendorPrice, vendorHow, altDE, ctx)
    local key, suffix = Market.KeyFor(itemID, link, ctx)
    local e = self:Get(key)
    local listed = select(11, F.API.GetItemInfo(link or itemID))
    if not vendorPrice and F.VendorPrice then vendorPrice, vendorHow = F.VendorPrice(link or itemID) end
    -- A vendor refused it (Sniper.MarkUnsellable): no vendor advice.
    local un = A.DB().unsellable
    if un and itemID and un[itemID] then vendorPrice, vendorHow = 0, nil end
    local vendor = vendorPrice or listed or 0
    vendorHow = vendorPrice and vendorHow or nil
    local out = { key = key, entry = e, vendor = vendor, vendorHow = vendorHow, suffix = suffix,
        depositBase = (vendorHow == "seen" or vendorHow == "estimate") and listed or vendor }
    if suffix ~= 0 and not (e and e.low) then out.noSuffixPrice = true end

    -- The advice style (Parzival 11-17): how many postings' deposits are
    -- lost before it sells, and Raw numbers' own rules below.
    local style = Market.AdviceStyle()
    local raw = ADVICE_STYLES[style].raw and true or false
    out.style = style
    out.lostDeposits = Market.LostDeposits(key, style)
    -- You post from your bank alt (setting): getting it there costs
    -- postage, taken off the auction house's side (Gigglestomp 10-27).
    -- Raw numbers is the cut only.
    out.postage = raw and 0 or Market.Postage()
    -- (2.8.8: the lowest price another player shared, not yours - the
    -- tooltip says so beside the advice.)
    out.sharedLow = (e and e.low and e.src ~= nil and e.src ~= AT_SRC) and true or nil
    if canTrade and e and e.low then
        local one = Market.Unstackable(itemID, link)
        out.post = Market.PostPrice(e.low, one)
        out.ahNet = Market.AfterPostings(out.post, out.depositBase, one, key, out.lostDeposits) - out.postage
    end
    out.rangeLo, out.rangeHi = self:Range(key, true)

    local de, source, samples = Market.DisenchantResults(itemID, link)
    out.de, out.deSource, out.deSamples = de, source, samples
    if de then
        local total, known = 0, true
        out.deLines = {}
        for _, d in ipairs(de) do
            local low, via = self:MatLow(d[2])
            local mVendor = select(11, F.API.GetItemInfo(d[2])) or 0
            local each = low and Market.AfterPostings(Market.PostPrice(low), mVendor, nil, A.PriceKey(d[2])) or nil
            if not each then known = false end
            out.deLines[#out.deLines + 1] = { chance = d[1], itemID = d[2], min = d[3], max = d[4],
                each = each, via = via, lowV = each and each * d[3], highV = each and each * d[4] }
            total = total + (d[1] / 100) * ((d[3] + d[4]) / 2) * math.max(0, each or 0)
        end
        out.deValue = math.floor(total + 0.5)
        out.deKnown = known
    end

    -- Recommendation: the best of the three that apply. Ties go to the
    -- simplest (vendor, then disenchant) - at Raw numbers to the AH.
    local best, bestV
    local function consider(name, v, winsTies)
        if v and v > 0 and (not bestV or v > bestV or (winsTies and v == bestV)) then best, bestV = name, v end
    end
    consider("vendor", vendor > 0 and vendor or nil)
    if canDE and de and out.deValue and out.deValue > 0 then consider("disenchant", out.deValue) end
    -- Not worth posting below a minimum you set (Woulve 11-15: a few copper
    -- over vendor isn't worth the time): a vendor that buys it wins then.
    -- It's the GAIN over the vendor price that counts (Parzival 11-17).
    -- Raw numbers ignores it.
    local minAH = raw and 0 or Market.MinAhValue()
    local tooCheap = minAH > 0 and vendor > 0
    local function underMin(net) return tooCheap and net - vendor < minAH end
    if out.ahNet and not underMin(out.ahNet) then consider("ah", out.ahNet, raw) end
    if out.ahNet and underMin(out.ahNet) then out.belowMinAH = true end
    -- Your enchanter alt: only when you can't yourself, the item can be
    -- mailed, and the dust beats the vendor price by a margin.
    if not canDE and canTrade and type(altDE) == "table" and de and out.deValue and out.deValue > 0
        and out.deValue >= vendor * ALT_DE_MARGIN + ALT_DE_POSTAGE
        and (not bestV or out.deValue > bestV) then
        best, bestV = "altde", out.deValue
        out.deAlt = altDE
    end
    -- HOLD (Gigglestomp 10-27): today's price is low, but it usually goes
    -- for clearly more - keep it and post it later. Needs 3 days of
    -- history, a third more than the best today, and at least 1s more
    -- (Optimistic: a fifth more and 50c; Raw numbers: never - Market.HoldOn).
    local holdRule = ADVICE_STYLES[style].hold
    if canTrade and holdRule and Market.HoldOn(style) and best ~= "check" then
        local usual = self:Usual(key, 3)
        if usual and usual > 0 then
            local one = Market.Unstackable(itemID, link)
            local holdNet = Market.AfterPostings(Market.PostPrice(usual, one), out.depositBase, one, key, out.lostDeposits) - out.postage
            local now = bestV or 0
            if holdNet > now * holdRule[1] and holdNet - now >= holdRule[2]
                and (not out.post or out.post < usual * 0.85)
                and not underMin(holdNet) then
                out.hold = { usual = usual, net = holdNet, now = now, nowHow = best }
                best, bestV = "hold", holdNet
                out.deAlt = nil
            end
        end
    end
    -- Its suffix has no price yet: it may well be worth more than any of
    -- these, so nothing is advised before a look at the auction house.
    if out.noSuffixPrice and canTrade then best, bestV, out.deAlt = "check", nil, nil end
    out.best, out.bestValue = best, bestV
    -- Vendor, but the AH is close: say what it would bring (CloseToVendor).
    if best == "vendor" and out.ahNet and Market.CloseToVendor(vendor, out.ahNet) then out.closeAH = out.ahNet end
    return out
end

--- One disenchant gives ONE result (dust, or essence, or a shard), so an
--- item is worth a range, not one number:
---   low   the least valuable result at its smallest count (a bad roll)
---   avg   what it makes per item over many disenchants
---   high  the most valuable result at its biggest count
--- Materials are valued like the tooltip's: what they'd fetch posted.
--- `missing` lists results with no price yet (left out of the three).
--- nil when it can't be disenchanted.
---
--- `buy` (the sniper, MONEY SAFETY 2.8.7): { since = oldest time a price
--- of yours may be from, band = which band - see Market.ItemBand }.
--- Materials are then priced from YOUR scans since then (a shared price
--- only when lower - Market:BuyMatLow), and each line says when you saw
--- its price (ownT).
--- `buy.typical` (sageris 11-21, Sniper » "Price disenchants by material
--- price: Recent typical"): each material at the LOWER of that price and
--- its 3-day middle (Market:MatTypical) - never higher than today's, and
--- still nil without a recent price of yours (line.typical says when the
--- middle set it).
function Market:DisenchantSpread(itemID, link, buy)
    if type(buy) ~= "table" then buy = nil end
    local de = Market.DisenchantResults(itemID, link, buy and buy.band)
    if not de then return nil end
    local out = { lines = {}, missing = {}, buy = buy and true or nil }
    local avg = 0
    for _, d in ipairs(de) do
        local low, via, ownT
        if buy then low, via, ownT = self:BuyMatLow(d[2], buy.since) else low, via = self:MatLow(d[2]) end
        local typical
        if buy and buy.typical and low then
            local mid = self:MatTypical(d[2])
            if mid and mid < low then low, typical = mid, true end
        end
        local mVendor = select(11, F.API.GetItemInfo(d[2])) or 0
        local each = low and Market.AfterPostings(Market.PostPrice(low), mVendor, nil, A.PriceKey(d[2])) or nil
        local line = { chance = d[1], itemID = d[2], min = d[3], max = d[4], each = each, via = via, ownT = ownT,
            typical = typical }
        out.lines[#out.lines + 1] = line
        if each then
            each = math.max(0, each)
            local lo, hi = each * d[3], each * d[4]
            if not out.low or lo < out.low then out.low = lo end
            if not out.high or hi > out.high then out.high = hi end
            avg = avg + (d[1] / 100) * ((d[3] + d[4]) / 2) * each
        else
            out.missing[#out.missing + 1] = line
        end
    end
    if out.low then
        out.avg = math.floor(avg + 0.5)
        out.low, out.high = math.floor(out.low + 0.5), math.floor(out.high + 0.5)
    end
    return out
end

A:On("OPENED", function() pcall(Market.Prune, Market) end)

------------------------------------------------------------ Crafting

--- What one reagent costs you: a shop's price when a shop sells it (you
--- can always buy it there), the lowest on the AH if that's less, else
--- nil (no price yet). `how` says which: "shop" / "ah".
function Market:ReagentCost(itemID)
    local shop = A.Paid and A.Paid.ShopPrice and A.Paid.ShopPrice(itemID)
    local ah = self:MatLow(itemID)
    if shop and (not ah or shop <= ah) then return shop, "shop" end
    if ah then return ah, "ah" end
    return nil
end

--- Cost and profit of one craft, for the Training profession window
--- (holyjezus, 10-05: "To Craft", "Profit", "DE Profit" like Auctionator).
--- `reagents` = { { itemID, need }, ... }; `out` = the made item (nil for
--- an enchant), made `qmin`-`qmax` at a time.
--- Returns {
---   cost, missing = reagents with no price (cost leaves them out),
---   made = how many one craft makes (the average),
---   vendor = what a vendor pays for them,
---   ah = their posting price (the lowest now: MATCH), ahNet = that
---        after the 5% cut and deposits (Market.AfterPostings),
---   de = { low, avg, high } for them all, or nil,
--- } - each nil when unknown. Profit is the caller's sum (value - cost).
---
--- Out of pocket (ForeverForge 2.0, plan PROF-05) - profit above stays at
--- market value; these only say what you'd actually spend:
---   toBuy     what the reagents you don't have (bags + bank) cost
---   unpricedShort  how many of those reagents have no price seen yet
---             (not in toBuy)
---   withAlts  the same if your alts mailed you what they hold (nil when
---             they hold none of it, or alt-aware is off), with
---             unpricedWithAlts the same count for it
---   altParts  { { key, itemID, n, at }, ... } what that counts on
---   parts     { { itemID, need, have, onAlts, buy, each }, ... }
--- Market.CostText(r) words it.
function Market:CraftValue(out, qmin, qmax, reagents)
    local r = { cost = 0, missing = {}, toBuy = 0, unpricedShort = 0, parts = {}, altParts = {} }
    local altsOn = A.AltOn and A.AltOn() or false
    local withAlts, usedAlts, unpricedAlts = 0, false, 0
    for _, g in ipairs(reagents or {}) do
        local each = self:ReagentCost(g.itemID)
        local need = g.need or 1
        if each then
            r.cost = r.cost + each * need
        else
            r.missing[#r.missing + 1] = g.itemID
        end
        -- What you have and what your alts could mail you.
        local have = 0
        if C_Item and C_Item.GetItemCount then
            local ok, n = pcall(C_Item.GetItemCount, g.itemID, true)
            have = ok and tonumber(n) or 0
        end
        local short = math.max(0, need - have)
        local fromAlts = 0
        if altsOn and short > 0 and F.Alts.Who then
            local ok, w = pcall(F.Alts.Who, F.Alts, g.itemID)
            for _, a in ipairs(ok and type(w) == "table" and w.alts or {}) do
                if fromAlts >= short then break end
                local n = (tonumber(a.bags) or 0) + (tonumber(a.bank) or 0)
                if a.mailable ~= false and n > 0 then
                    local take = math.min(n, short - fromAlts)
                    fromAlts = fromAlts + take
                    local where = (tonumber(a.bags) or 0) >= take and "bags" or "bank"
                    local ages = type(a.ages) == "table" and a.ages or {}
                    r.altParts[#r.altParts + 1] = { key = a.key, itemID = g.itemID, n = take, where = where,
                        at = where == "bags" and ages.bags or ages.bank }
                end
            end
        end
        if fromAlts > 0 then usedAlts = true end
        r.parts[#r.parts + 1] = { itemID = g.itemID, need = need, have = math.min(have, need), onAlts = fromAlts,
            buy = short - fromAlts, each = each }
        if each then
            r.toBuy = r.toBuy + each * short
            withAlts = withAlts + each * (short - fromAlts)
        else
            -- Short with no price seen: still to buy, just not in the sums.
            if short > 0 then r.unpricedShort = r.unpricedShort + 1 end
            if short - fromAlts > 0 then unpricedAlts = unpricedAlts + 1 end
        end
    end
    if usedAlts then
        r.withAlts = withAlts
        r.unpricedWithAlts = unpricedAlts
    end
    if not out then return r end
    local made = ((qmin or 1) + (qmax or qmin or 1)) / 2
    r.made = made
    local vendor = F.VendorPrice and F.VendorPrice(out) or select(11, F.API.GetItemInfo(out))
    if vendor and vendor > 0 then r.vendor = math.floor(vendor * made + 0.5) end
    local e = self:Get(A.PriceKey(out))
    if e and e.low then
        -- Crafted gear, bags, wands: the 1s floor and the 1s gear deposit
        -- apply, as on the tooltip (Parzival 11-17 - they were left out).
        local one = Market.Unstackable(out)
        local post = Market.PostPrice(e.low, one)
        local listed = select(11, F.API.GetItemInfo(out)) or 0
        r.ah = math.floor(post * made + 0.5)
        r.ahNet = math.floor((Market.AfterPostings(post, listed, one, A.PriceKey(out)) or 0) * made + 0.5)
    end
    local s = self:DisenchantSpread(out)
    if s and s.low then
        r.de = { low = math.floor(s.low * made + 0.5), avg = math.floor(s.avg * made + 0.5),
            high = math.floor(s.high * made + 0.5), missing = #s.missing > 0 }
    end
    return r
end

--- One craft's out-of-pocket cost as words (plan PROF-05): "1g 20s to
--- buy (or 35s using Brandy Mae's 20 Linen Cloth, bank 3d ago)", "nothing
--- to buy", or nil when no reagent has a price. `r` from Market:CraftValue.
function Market.CostText(r)
    if type(r) ~= "table" or not r.toBuy then return nil end
    local priced = false
    for _, p in ipairs(r.parts or {}) do if p.each then priced = true break end end
    if not priced then return nil end
    -- Short reagents with no price seen are named, never left out: a
    -- craft you still have to buy for never reads "nothing to buy".
    local function amount(copper, unpriced)
        unpriced = tonumber(unpriced) or 0
        local u = unpriced > 0 and (unpriced .. " unpriced reagent" .. (unpriced > 1 and "s" or "")) or nil
        if copper > 0 and u then return A.MoneyPlain(copper) .. " + " .. u end
        if copper > 0 then return A.MoneyPlain(copper) end
        return u or "nothing"
    end
    if r.toBuy <= 0 and (tonumber(r.unpricedShort) or 0) <= 0 then return "nothing to buy" end
    local text = amount(r.toBuy, r.unpricedShort) .. " to buy"
    local first = r.altParts and r.altParts[1]
    if r.withAlts and first then
        local X = F.Alts
        local name = (X and X.Name) and X:Name(first.key, { plain = true }) or tostring(first.key)
        local item = F.API.GetItemInfo(first.itemID) or ("item " .. first.itemID)
        local age = (X and X.Ago and first.at) and (", " .. first.where .. " " .. X:Ago(first.at, true) .. " ago") or ""
        text = text .. " (or " .. amount(r.withAlts, r.unpricedWithAlts) .. " using " .. name .. "'s "
            .. first.n .. " " .. item .. age .. (#r.altParts > 1 and (" and " .. (#r.altParts - 1) .. " more") or "") .. ")"
    end
    return text
end
