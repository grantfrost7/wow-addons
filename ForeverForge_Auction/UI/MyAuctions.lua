--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/MyAuctions.lua

    Everything you have up: price, time left, and whether someone has
    undercut you. CANCEL NEXT UNDERCUT (or the key binding) cancels them one
    per press, so they can be posted again from the Posting tab.

    Cancelling needs a real click or key press per auction, like posting.

    Your other characters (ForeverForge 2.0, alt-aware; needs a core with
    F.Alts, and follows its "Alt-aware features" switch):
      - Each time the auction house hands over this character's whole list,
        it is saved to core (F.Alts:SetSection(me, "ah", ...)): item, how
        many, price each and when it ends (worked out from the time left).
        The other files ask A.AltAH (below) about everyone's listings.
      - ALT CHEAPEST: the cheaper listing is one of your own characters'
        (its owner's full name in the search results, or else an alt's saved
        listing at that exact price). It is not an undercut, so CANCEL NEXT
        UNDERCUT and the key binding leave it alone.
      - THIS CHARACTER / ALL CHARACTERS: the second lists every included
        alt's saved listings (read-only), with how old each list is and
        "ended" once a listing is past its end time.

    The money columns (Equinox 11-18): gold, silver and copper each sit in a
    sub-column of their own (moneyCell below), so amounts line up down the
    list. YOUR PRICE is the price each; a stack, sold or still listed,
    adds the whole of it under it ("=" - Equinox 11-19 for listed ones), and
    the column sorts by that whole amount. CHEAPEST / YOU GET is someone
    else's cheapest price for a listing (level with your price each), and
    for a sale what reaches your mailbox after the 5% cut.
    TOTAL SOLD, over the list, adds up YOU GET for every sale not yet
    collected: the same money Mail gold shows on its way (Mail:Reconcile
    hands each SOLD row its line's money).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W, Kit = F.Media, F.Widgets, A.Kit
local unpackColor = M.unpackColor
local AH = C_AuctionHouse

local SOLD = (Enum and Enum.AuctionStatus and Enum.AuctionStatus.Sold) or 1
local SORT = Enum and Enum.AuctionHouseSortOrder or {}
local OWNED_SORTS = { { sortOrder = SORT.Name or 1, reverseSort = false } }

-------------------------------------------------- Your characters' listings

-- A.AltAH: what every one of your characters has listed, from core's
-- saved "ah" section (one list per character, saved by this file whenever
-- the auction house hands over that character's whole list):
--   { { id, q, u, exp, est, s }, ... }  item, how many, price each (copper,
--   nil = bid only), when it ends (server time; est = worked out from the
--   time-left band, its longest), s = the item string when it has a suffix,
--   x = its random suffix ID (the auction's item key - on Forever the link
--   never says it), "?" when it has one that isn't known; nil for none.
--   (Equinox 11-19: before 2.8.10 nothing said which suffix, so "Your
--   listings" on a Monkey showed your Tiger - same item ID.)
-- Read-only for everyone else: Post.lua, the posting tab and the tooltip
-- ask here. Nothing here works without a core that has F.Alts; the alts
-- (not you) also need its "Alt-aware features" switch on.
local AltAH = {}
A.AltAH = AltAH

local SECTION = "ah"
local MAX_SAVED = 60          -- listings saved per character (grouped by item and price)
-- The longest each time-left band can mean. Forever's longest post is 24 h.
local BAND_END = { [0] = 1800, [1] = 7200, [2] = 43200, [3] = 86400 }
-- Posting durations (A.DURATIONS: 2, 8 and 24 hours on Forever).
local DURATION_SECS = { 7200, 28800, 86400 }

local function now() return (F.Now and F.Now()) or time() end

--- Core's F.Alts while its alt features are on, else nil.
function AltAH.Core()
    local X = F.Alts
    if not (X and X.Enabled and X.List and X.Get) then return nil end
    local ok, on = pcall(X.Enabled, X)
    if ok and on then return X end
end

--- True when your other characters count here (core 2.0, switch on).
function AltAH.On() return AltAH.Core() ~= nil end

local function myKey()
    local ok, k = pcall(F.PlayerKey)
    return ok and k or nil
end

-- The section is announced once (a newer core keeps a spec for the sync).
local registered
local function register()
    if registered then return end
    local X = F.Alts
    if X and X.RegisterSection then registered = X:RegisterSection(SECTION, {}) and true or false end
end
register()

-- "First Surname" (or its key, "First Surname-Realm") of each included
-- alt, lower case -> its key. Full names only: a first name alone could be
-- anybody's, so it never matches (the Forever client quirk).
local names, namesAt
-- Every saved listing by item: [itemID] = { { key, isMe, q, u, exp, est, at }, ... }.
local index, indexAt

local function invalidate()
    names, index = nil, nil
end
AltAH.Invalidate = invalidate

do
    local R = F.Registry
    if R and R.On then
        R:On("FG_ALTS_CHANGED", function(_, section)
            if section == nil or section == SECTION or section == "forgotten" or section == "linked" then invalidate() end
        end)
        R:On("FG_ALT_SETTINGS_CHANGED", invalidate)
        R:On("FG_ALT_FORGOTTEN", invalidate)
        R:On("FG_SETTING_CHANGED", function(moduleKey, path)
            if moduleKey == "core" or moduleKey == nil then
                if path == nil or tostring(path):find("^alts%.") then invalidate() end
            end
        end)
    end
end

local function lower(s)
    if type(s) ~= "string" or (issecretvalue and issecretvalue(s)) then return nil end
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return nil end
    return s:lower()
end

local function stripRealm(s) return (s:gsub("%-[^%-%s]+$", "")) end

local function nameMap()
    local tick = GetTime()
    if names and namesAt and tick - namesAt < 60 then return names end
    names, namesAt = {}, tick
    local X = AltAH.Core()
    if not X then return names end
    local ok, rows = pcall(X.List, X, {})
    if not ok or type(rows) ~= "table" then return names end
    local function add(text, key)
        local l = lower(text)
        if not l then return end
        -- A full name has a surname: "brandy mae" or "brandy mae-realm".
        if not stripRealm(l):find(" ", 1, true) then return end
        if names[l] == nil then names[l] = key end
        local bare = stripRealm(l)
        if names[bare] == nil then names[bare] = key end
    end
    for _, row in ipairs(rows) do
        if type(row) == "table" and type(row.key) == "string" and not row.isMe then
            add(row.key, row.key)
            add(row.name, row.key)
        end
    end
    return names
end

local function isMyName(l)
    local key = lower(myKey())
    local name = lower(F.CharacterName and F.CharacterName() or nil)
    local bare = stripRealm(l)
    return (key and (l == key or bare == stripRealm(key))) or (name and bare == name) or false
end

--- Who an owner name from the search results is: one of your alts (its
--- key), "me", false (somebody else: a full name that isn't yours) or nil
--- (can't tell: a first name alone, or nothing readable).
function AltAH.OwnerKey(name)
    local l = lower(name)
    if not l then return nil end
    local map = nameMap()
    local key = map[l] or map[stripRealm(l)]
    if key then return key end
    if isMyName(l) then return "me" end
    if not stripRealm(l):find(" ", 1, true) then return nil end
    return false
end

--- A result's owners: "alt" (only your characters, at least one alt) plus
--- that alt's key; "other" (somebody else among them, or owners the client
--- didn't name: never treated as all yours); "unknown" (no names to go
--- by), with an alt's key when one of the names was yours.
function AltAH.Owners(owners, total)
    if type(owners) ~= "table" or #owners == 0 then return "unknown" end
    local alt, unknown = nil, false
    for _, n in ipairs(owners) do
        local k = AltAH.OwnerKey(n)
        if k == false then return "other" end
        if k == nil then unknown = true
        elseif k ~= "me" then alt = alt or k end
    end
    if type(total) == "number" and total > #owners then return "other" end
    if unknown or not alt then return "unknown", alt end
    return "alt", alt
end

local function ended(e, t) return type(e.exp) == "number" and (t or now()) >= e.exp end
AltAH.Ended = function(e) return ended(e) end

-- Every character's saved list, by item. Rebuilt after a change (or a
-- minute), never while a tooltip waits on it.
local function buildIndex()
    local tick = GetTime()
    if index and indexAt and tick - indexAt < 60 then return index end
    index, indexAt = {}, tick
    local X = F.Alts
    if not (X and X.Get) then return index end
    local me = myKey()
    local keys = {}
    if me then keys[#keys + 1] = me end
    local XA = AltAH.Core()
    if XA then
        local ok, rows = pcall(XA.List, XA, {})
        if ok and type(rows) == "table" then
            for _, row in ipairs(rows) do
                if type(row) == "table" and type(row.key) == "string" and row.key ~= me then keys[#keys + 1] = row.key end
            end
        end
    end
    for _, key in ipairs(keys) do
        local list, at = AltAH.Listings(key)
        for _, e in ipairs(list) do
            local byItem = index[e.id]
            if not byItem then
                byItem = {}
                index[e.id] = byItem
            end
            byItem[#byItem + 1] = { key = key, isMe = key == me, id = e.id, q = e.q, u = e.u, exp = e.exp,
                est = e.est, at = at, x = AltAH.SuffixOfListing(e) }
        end
    end
    return index
end

--- One character's saved listings and when they were read (nil: never).
--- Only well-formed entries; the saved table itself is never handed out.
function AltAH.Listings(key)
    local X = F.Alts
    if not (X and X.Get) or type(key) ~= "string" then return {}, nil end
    local ok, v = pcall(X.Get, X, key)
    if not ok or type(v) ~= "table" then return {}, nil end
    local at = type(v.at) == "table" and v.at[SECTION] or nil
    local out = {}
    if type(v[SECTION]) == "table" then
        for _, e in ipairs(v[SECTION]) do
            if type(e) == "table" and type(e.id) == "number" and type(e.q) == "number" then
                out[#out + 1] = { id = e.id, q = e.q, u = tonumber(e.u), exp = tonumber(e.exp), est = e.est, s = e.s,
                    x = (tonumber(e.x) or e.x == "?") and e.x or nil }
            end
        end
    end
    return out, type(at) == "number" and at or nil
end

--- A saved listing's random suffix: its ID, "?" (it has one, not known
--- which), or 0 (none - or saved before 2.8.10 without one: the item string
--- of a link, which on Forever never carries it).
function AltAH.SuffixOfListing(e)
    if type(e) ~= "table" then return 0 end
    if e.x == "?" then return "?" end
    local x = tonumber(e.x)
    if x and x ~= 0 then return x end
    if type(e.s) == "string" and A.LinkSuffix then
        local s = A.LinkSuffix(e.s)
        if s ~= 0 then return s end
    end
    return 0
end

--- Is a listing (its suffix, AltAH.SuffixOfListing) of the suffix asked
--- about? nil asks about every suffix (the item ID only); 0 the plain item.
--- "?" (the hovered copy's suffix isn't known) matches no listing of a known
--- suffix - which one it is can't be told, so none is claimed.
local function sameSuffix(want, have)
    if want == nil then return true end
    if want == "?" then return have == "?" end
    return (tonumber(want) or 0) == (have or 0)
end
AltAH.SameSuffix = sameSuffix

--- Every character's listings of an item: { { key, isMe, q, u, exp, est,
--- at, ended, x }, ... } - you first, then cheapest first. opts.includeMe:
--- yours too; opts.live: none past its end time; opts.suffix: only that
--- random suffix (its ID, 0 for none, "?" - see sameSuffix); nil = all.
function AltAH.ForItem(item, opts)
    opts = opts or {}
    local id = type(item) == "number" and item
        or (type(item) == "string" and tonumber(item:match("item:(%-?%d+)"))) or nil
    if not id then return {} end
    local t, out = now(), {}
    for _, r in ipairs(buildIndex()[id] or {}) do
        local isEnded = ended(r, t)
        if (opts.includeMe or not r.isMe) and not (opts.live and isEnded) and sameSuffix(opts.suffix, r.x) then
            out[#out + 1] = { key = r.key, isMe = r.isMe, id = r.id, q = r.q, u = r.u, exp = r.exp, est = r.est,
                at = r.at, ended = isEnded, x = r.x }
        end
    end
    table.sort(out, function(a, b)
        if a.isMe ~= b.isMe then return a.isMe end
        if (a.u or math.huge) ~= (b.u or math.huge) then return (a.u or math.huge) < (b.u or math.huge) end
        return a.key < b.key
    end)
    return out
end

--- One of your alts' saved listings still up at exactly this price each:
--- its key and how many your alts have at that price (nil when none).
--- `suffix` (optional): only listings of that random suffix.
function AltAH.AtPrice(itemID, unit, suffix)
    if not (AltAH.On() and type(itemID) == "number" and type(unit) == "number") then return nil end
    local want = math.floor(unit + 0.5)
    local t, key, n = now(), nil, 0
    for _, r in ipairs(buildIndex()[itemID] or {}) do
        if not r.isMe and r.u and math.floor(r.u + 0.5) == want and not ended(r, t) and sameSuffix(suffix, r.x) then
            key = key or r.key
            n = n + r.q
        end
    end
    if key then return key, n end
end

--- The alt a cheaper listing belongs to, or nil (somebody else, or can't
--- tell). By the owner names the client gives; without names, by an alt's
--- saved listing at exactly that price - for `qty` (when given) only when
--- your alts have at least that many there, so a mixed tier stays someone
--- else's. `used` (a table the caller makes once per set of results): what
--- earlier results already took of the alts' count at each price, so two
--- auctions at the alt's price where it has one up aren't both its.
--- `suffix` (optional, an item's random suffix): only the alts' listings
--- of that suffix count - your alt's Tiger at a price says nothing about a
--- Monkey there.
function AltAH.AltFor(itemID, unit, qty, owners, total, used, suffix)
    if not AltAH.On() then return nil end
    local kind, key = AltAH.Owners(owners, total)
    if kind == "alt" then return key end
    if kind == "other" then return nil end
    local saved, have = AltAH.AtPrice(itemID, unit, suffix)
    if not saved then return nil end
    local want = math.floor(unit + 0.5)
    local taken = type(used) == "table" and (used[want] or 0) or 0
    local n = (type(qty) == "number" and qty > 0) and qty or 1
    if have - taken < n then return nil end
    if type(used) == "table" then used[want] = taken + n end
    return saved
end

-- The item string of a link with a random suffix ("of the Bear"); nil for
-- everything else (the item ID says it all).
local function suffixString(link)
    if type(link) ~= "string" then return nil end
    local fields = link:match("item:([%-%d:]+)")
    if not fields then return nil end
    local i, suffix = 0, 0
    for v in (fields .. ":"):gmatch("([%-%d]*):") do
        i = i + 1
        if i == 7 then suffix = tonumber(v) or 0 break end
    end
    if suffix == 0 then return nil end
    local AS = F.AltStore
    return AS and AS.ItemString and AS.ItemString(link) or nil
end

-- The random suffix to save with a listing (Publish, AddPosted): its ID,
-- "?" when it has one that isn't known, nil for none. The auction's item
-- key says it (A.SuffixOf: the key, then the link, then the name).
local function listingSuffix(itemID, link, key)
    if not A.SuffixOf then return nil end
    local ok, x = pcall(A.SuffixOf, itemID, link, type(key) == "table" and { itemKey = key } or nil)
    if not ok or x == 0 or x == nil then return nil end
    return x
end

local lastSig, lastAt

-- Save this character's list to core, read at `at` (now).
local function save(list, at, sig)
    local X = F.Alts
    if not (X and X.SetSection) then return false end
    register()
    -- The same list again within 30 s (every cancel, every refresh) only
    -- moves the stamp: not worth telling every listener.
    if sig and sig == lastSig and lastAt and at - lastAt < 30 then return false end
    local ok, done = pcall(X.SetSection, X, nil, SECTION, list, at)
    if ok and done then
        lastSig, lastAt = sig, at
        invalidate()
        return true
    end
    return false
end

local function signature(list)
    local parts = {}
    for i, e in ipairs(list) do
        parts[i] = e.id .. ":" .. e.q .. ":" .. tostring(e.u) .. ":" .. tostring(e.s) .. ":" .. tostring(e.x)
    end
    return table.concat(parts, ",")
end

--- Save this character's listings (A.Owned's list, sold ones left out):
--- grouped by item and price each, up to MAX_SAVED groups (the ones ending
--- last kept). True when it was written.
function AltAH.Publish(owned)
    if type(owned) ~= "table" then return false end
    local t = now()
    local groups, out = {}, {}
    for _, a in ipairs(owned) do
        local id = type(a) == "table" and not a.sold and a.key and a.key.itemID
        if type(id) == "number" then
            local u = a.unit and math.floor(a.unit + 0.5) or nil
            local left, est = a.timeLeftSeconds, nil
            if type(left) ~= "number" or left <= 0 then left, est = BAND_END[a.timeLeft] or 86400, true end
            local exp = t + math.floor(left)
            local s = (not a.commodity) and suffixString(a.link) or nil
            local x = (not a.commodity) and listingSuffix(id, a.link, a.key) or nil
            local g = id .. ":" .. tostring(u) .. ":" .. tostring(s) .. ":" .. tostring(x)
            local e = groups[g]
            if e then
                e.q = e.q + (a.quantity or 1)
                if exp > e.exp then e.exp, e.est = exp, est end
            else
                e = { id = id, q = a.quantity or 1, u = u, exp = exp, est = est, s = s, x = x }
                groups[g] = e
                out[#out + 1] = e
            end
        end
    end
    if #out > MAX_SAVED then
        table.sort(out, function(x, y) return x.exp > y.exp end)
        for i = #out, MAX_SAVED + 1, -1 do out[i] = nil end
    end
    table.sort(out, function(x, y)
        if x.id ~= y.id then return x.id < y.id end
        return (x.u or 0) < (y.u or 0)
    end)
    return save(out, t, signature(out))
end

--- A post just went up (Post.lua, AUCTION_HOUSE_AUCTION_CREATED): add it
--- to this character's saved list without a fresh read, so your other
--- characters see it before My auctions is next opened. The read stamp
--- stays as it was. Only onto a list that was read whole once: before
--- that, the first full read (My auctions) starts it - a list holding
--- only this post, stamped as read, would hide every other auction.
--- `suffix`: the posted line's random suffix (Post.lua's, from its key).
function AltAH.AddPosted(itemID, link, qty, unit, durationIndex, commodity, suffix)
    if type(itemID) ~= "number" or type(qty) ~= "number" or qty < 1 then return false end
    local me = myKey()
    if not me then return false end
    local list, at = AltAH.Listings(me)
    if not at then return false end
    local u = type(unit) == "number" and math.floor(unit + 0.5) or nil
    local exp = now() + (DURATION_SECS[durationIndex] or DURATION_SECS[#DURATION_SECS])
    local s = (not commodity) and suffixString(link) or nil
    local x = nil
    if not commodity then
        if suffix == "?" or (tonumber(suffix) and suffix ~= 0) then x = suffix
        elseif suffix == nil then x = listingSuffix(itemID, link, nil) end
    end
    local merged = false
    for _, e in ipairs(list) do
        if e.id == itemID and e.u == u and e.s == s and e.x == x then
            e.q = e.q + qty
            if not e.exp or exp > e.exp then e.exp, e.est = exp, nil end
            merged = true
            break
        end
    end
    if not merged then
        if #list >= MAX_SAVED then return false end
        list[#list + 1] = { id = itemID, q = qty, u = u, exp = exp, s = s, x = x }
    end
    -- Fresh tables in the saved shape (no nil holes to carry over).
    local out = {}
    for i, e in ipairs(list) do out[i] = { id = e.id, q = e.q, u = e.u, exp = e.exp, est = e.est, s = e.s, x = e.x } end
    lastSig = nil
    return save(out, at, nil)
end

--- "2h" left on a listing (from its end time), "~2h" when worked out from
--- a time-left band, "ended" when past it.
function AltAH.LeftText(e)
    if type(e) ~= "table" or type(e.exp) ~= "number" then return "?" end
    local s = e.exp - now()
    if s <= 0 then return "ended" end
    local text
    if s >= 3600 then text = math.floor(s / 3600) .. "h"
    else text = math.max(1, math.floor(s / 60)) .. "m" end
    return (e.est and "~" or "") .. text
end

--- "2h ago" for a read stamp, in the core's stale tint when it's old.
function AltAH.AgeText(at)
    local X = F.Alts
    if type(at) ~= "number" then return "not seen yet" end
    local text = (X and X.Ago) and X:Ago(at, true) or "?"
    if text ~= "now" then text = text .. " ago" else text = "just now" end
    if X and X.AgeColor then
        local _, _, _, hex = X:AgeColor(at)
        if hex then text = hex .. text .. "|r" end
    end
    return text
end

--- A character's name for these lines: class-colored, "(Bank)" added.
function AltAH.Name(key, plain)
    local X = F.Alts
    if X and X.Name then
        local ok, n = pcall(X.Name, X, key, { plain = plain })
        if ok and n then return n end
    end
    return (tostring(key or "?"):gsub("%-[^%-]*$", ""))
end

------------------------------------------------------------------- Data

-- lowest: someone else's cheapest price each (false: only yours are up).
-- others: everyone else's listings for the item, { unit, qty } - to count
-- how many sit under your price ("UNDERCUT (24)").
-- altLow: your other characters' cheapest, { unit, key } (alt-aware;
-- listings of theirs are left out of lowest and others).
local Owned = { list = {}, lowest = {}, others = {}, altLow = {}, checkedAt = {} }
-- An item's cheapest listing is checked again only after this long (or on
-- REFRESH): the owned list updates after every purchase, and checking each
-- of 30+ listings each time spent the server's whole search allowance
-- (100 a minute) - the sniper sat still for 30 s after a buy (Zulbix 11-13).
local RECHECK = 120
A.Owned = Owned

-- Sale money reaches the mailbox an hour after the sale. A SOLD row's own
-- countdown says when (soldMoney below); without one, Mail gold's line for
-- the sale (its "buyer found" notice), else the first time we see it sold
-- stands in, so the wait shown may be longer than the real one. Kept per
-- character across reloads. A stack that sells in part gets a SOLD row of
-- its own, with an auction ID no notice carried.
local MAIL_DELAY = 3600

local function soldSeen()
    local db = A.CharDB()
    db.soldSeen = db.soldSeen or {}
    return db.soldSeen
end

-- The "a buyer has been found" notice carries the auction's ID and fires
-- wherever you are, so a sale is timed exactly even away from the AH.
local SOLD_NOTE = (Enum and Enum.AuctionHouseNotification and Enum.AuctionHouseNotification.AuctionSold) or 4
local saleWatch = CreateFrame("Frame")
F.RegisterEvents(saleWatch, "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION")
saleWatch:SetScript("OnEvent", function(_, _, note, _, auctionID)
    if note == SOLD_NOTE and auctionID then soldSeen()[auctionID] = time() end
end)

local function pruneSold()
    local seen, now = soldSeen(), time()
    for id, t in pairs(seen) do
        if now - t > MAIL_DELAY * 2 then seen[id] = nil end
    end
end

-- An item listing's prices are kept per item and random suffix (Equinox
-- 11-23): "of the Monkey" is not "of Strength". The game's answer to one
-- search can list every suffix of the weapon, so each answer is sorted by
-- suffix (ITEM_RESULTS below).
local function lowestKey(key, commodity)
    if commodity then return "c" .. key.itemID end
    return "i" .. tostring(key.itemID) .. ":" .. tostring(key.itemSuffix or 0)
end
Owned.LowestKey = lowestKey   -- (tests)

--- @param fresh  check every listing's price again (the REFRESH button)
function Owned:Query(fresh)
    if not A.IsOpen() then return end
    if fresh then wipe(self.checkedAt) end
    self.loading = true
    local was = A.From("My auctions")
    AH.QueryOwnedAuctions(OWNED_SORTS)
    A.From(was)
end

--- What you're asking per item. For stackables the auction house reports
--- the price each; for other items, the buyout of the listing.
local function myUnit(a)
    if not a.buyoutAmount then return nil end
    if a.commodity then return a.buyoutAmount end
    return a.buyoutAmount / math.max(1, a.quantity or 1)
end

--- A SOLD row's money: the whole sale (a.total), the price each (a.unit)
--- and what it brings after the cut (a.net). For a sold row the auction
--- house reports the whole sale, stackables too (Parzival 11-15: 98 Wool
--- Cloth at 1s 75c read "1g 71s 50c ea"); a bid-only sale, its bid.
--- When the money arrives (a.mailAt): the row's own countdown when it has
--- one (a.mailExact), else an hour after it was first seen sold. Mail gold
--- (Mail:Reconcile) may set both from its line for the sale, so both
--- windows show the same.
local function soldMoney(a, t)
    local total = tonumber(a.buyoutAmount) or tonumber(a.bidAmount)
    a.total = total
    a.unit = total and total / math.max(1, a.quantity or 1) or nil
    a.net = total and (A.Mail and A.Mail.Net and A.Mail.Net(total) or math.floor(total * 0.95 + 0.5)) or nil
    a.netExact = nil
    local left = tonumber(a.timeLeftSeconds)
    if left and left > 0 then
        a.mailAt, a.mailExact = t + math.floor(left), true
    else
        a.mailAt, a.mailExact = (a.soldAt or t) + MAIL_DELAY, nil
    end
end
Owned.SoldMoney = soldMoney

function Owned:Rebuild()
    local out, want = {}, {}
    local readAt = time()   -- one clock with Mail gold (Mail.lua)
    for i = 1, AH.GetNumOwnedAuctions() do
        local r = AH.GetOwnedAuctionInfo(i)
        if r then
            local info = A.KeyInfo(r.itemKey)
            local raw = not info and AH.GetItemKeyInfo(r.itemKey)
            local commodity = (info and info.isCommodity) or (raw and raw.isCommodity) or false
            local a = {
                auctionID = r.auctionID, key = r.itemKey, link = r.itemLink, quantity = r.quantity or 1,
                buyoutAmount = r.buyoutAmount, bidAmount = r.bidAmount, sold = r.status == SOLD,
                timeLeftSeconds = r.timeLeftSeconds, timeLeft = r.timeLeft, commodity = commodity,
            }
            a.unit = myUnit(a)
            if a.sold then
                local seen = soldSeen()
                seen[a.auctionID] = seen[a.auctionID] or readAt
                a.soldAt = seen[a.auctionID]
                soldMoney(a, readAt)
            end
            out[#out + 1] = a
            if not a.sold then want[lowestKey(a.key, commodity)] = a end
        end
    end
    self.list = out
    self.loading = false
    pruneSold()
    -- Your other characters see this list (core 2.0). Only a whole list:
    -- a part of one would read as sold or ended.
    local full = true
    if AH.HasFullOwnedAuctionResults then
        local ok, v = pcall(AH.HasFullOwnedAuctionResults)
        full = ok and v and true or false
    end
    if full then AltAH.Publish(out) end
    -- Mail gold settles the sales on their way from the SOLD rows (and
    -- hands back each sale's arrival time and money). Nothing is asked of
    -- the server: it reads this list.
    if A.Mail and A.Mail.Reconcile then
        local ok, err = pcall(A.Mail.Reconcile, A.Mail, out, full)
        if not ok then A.ReportError(err, "mail reconcile", { hand = true }) end
    end
    -- Check each item's current cheapest listing, to spot undercuts.
    local t = GetTime()
    for k, a in pairs(want) do
        local at = self.checkedAt[k]
        if not at or t - at >= RECHECK then
            self.checkedAt[k] = t   -- asked: not again while the answer is on its way
            A.Search:Request(a.key, "own")
        end
    end
    A:Fire("OWNED_CHANGED")
end

--- True / false once the item's listings are known, nil until then.
function Owned:IsUndercut(a)
    if a.sold or not a.unit then return false end
    local low = self.lowest[lowestKey(a.key, a.commodity)]
    if low == nil then return nil end
    if low == false then return false end
    return low < a.unit
end

function Owned:Lowest(a)
    local low = self.lowest[lowestKey(a.key, a.commodity)]
    return low or nil
end

--- Not undercut by anyone else, but one of your other characters lists it
--- for less: that alt's key and its price each. nil otherwise (and always
--- with the alt features off).
function Owned:AltCheapest(a)
    if a.sold or not a.unit or not AltAH.On() then return nil end
    if self:IsUndercut(a) then return nil end
    local alt = self.altLow[lowestKey(a.key, a.commodity)]
    if alt and alt.unit < a.unit then return alt.key, alt.unit end
end

--- How many of the item other sellers list for less than you ask, or nil
--- until the item's listings are known.
function Owned:CheaperCount(a)
    if a.sold or not a.unit then return nil end
    local list = self.others[lowestKey(a.key, a.commodity)]
    if not list then return nil end
    local n = 0
    for _, o in ipairs(list) do
        if o.unit < a.unit then n = n + o.qty end
    end
    return n
end

A:On("OWNED_AUCTIONS_UPDATED", function() Owned:Rebuild() end)
A:On("AUCTION_CANCELED", function()
    Owned.busy = nil
    -- Say what was cancelled (Equinox 11-18: "it's not obvious if it
    -- worked"). The deposit isn't given back.
    local c = Owned.cancelling
    Owned.cancelling = nil
    if c and GetTime() - c.at < 10 then
        A.Say("cancelled " .. ((c.qty or 1) > 1 and (c.qty .. " ") or "") .. (c.name or "your auction") .. ".")
    end
    Owned:Query()
end)
A:On("AUCTION_HOUSE_AUCTION_CREATED", function() Owned.stale = true end)
A:On("AUCTION_HOUSE_SHOW_ERROR", function() Owned.busy = nil end)

-- Is this read of an item's listings a real answer - one that may replace
-- what My auctions knows of it? (Parzival 11-20: searching an item - a
-- LOOP, a right-click, the sniper - snapped its rows to "none" / "cheapest".
-- A refresh empties the game's results for a moment before the new ones
-- come (Query.lua; the Market tab and the live board already wait it out),
-- and read then, every other seller looked gone.) Not one:
--   - an empty read - no listing at all, not even yours, which are always
--     among them while you have the item up;
--   - a first page of many (the game says the rest is still to come) with
--     nobody else's listing on it.
-- What was known stays until the real answer comes.
function Owned.RealAnswer(n, found, full)
    if (tonumber(n) or 0) <= 0 then return false end
    if not found and full == false then return false end
    return true
end

local function hasFull(fn, arg)
    if type(fn) ~= "function" then return true end
    local ok, full = pcall(fn, arg)
    if not ok then return true end
    return full and true or false
end

-- Someone else's cheapest listing, or false when only yours are up. Your
-- other characters' listings are kept apart (altLow): an alt is never an
-- undercut.
A:On("ITEM_RESULTS", function(key)
    if not key or #Owned.list == 0 then return end
    local n = AH.GetNumItemSearchResults(key) or 0
    -- Sorted by suffix: each listing counts only for its own suffix (a
    -- listing without a key of its own is of the key searched).
    local groups = {}
    local function group(sfx)
        local g = groups[sfx]
        if not g then g = { low = false, others = {}, used = {} } groups[sfx] = g end
        return g
    end
    local searched = key.itemSuffix or 0
    group(searched)
    for i = 1, n do
        local r = AH.GetItemSearchResultInfo(key, i)
        if r and r.buyoutAmount and r.buyoutAmount > 0 then
            local sfx = (r.itemKey or key).itemSuffix or 0
            local g = group(sfx)
            if r.containsOwnerItem then
                g.mine = true
            else
                local qty = A.ItemResultQty(r, key.itemID)
                local unit = r.buyoutAmount / qty
                -- (Only your alts' listings of this result's own suffix.)
                local alt = AltAH.AltFor(key.itemID, unit, A.ItemResultAvail(r, key.itemID), r.owners, r.totalNumberOfOwners,
                    g.used, sfx)
                if alt then
                    if not g.altLow or unit < g.altLow.unit then g.altLow = { unit = unit, key = alt } end
                else
                    if not g.low or unit < g.low then g.low = unit end
                    g.others[#g.others + 1] = { unit = unit, qty = qty }
                end
            end
        end
    end
    local full = hasFull(AH.HasFullItemSearchResults, key)
    local changed = false
    for sfx, g in pairs(groups) do
        -- A suffix's answer counts when it was the one searched, when your
        -- own listing of it is among the results (so its listings are
        -- there), or when the search was the plain item (every suffix).
        if sfx == searched or g.mine or searched == 0 then
            if Owned.RealAnswer(n, g.low ~= false or g.altLow ~= nil, full) then
                local k = lowestKey({ itemID = key.itemID, itemSuffix = sfx }, false)
                Owned.lowest[k], Owned.others[k], Owned.altLow[k] = g.low, g.others, g.altLow
                changed = true
            end
        end
    end
    if changed then A:Fire("OWNED_CHANGED") end
end)

A:On("COMMODITY_RESULTS", function(itemID)
    if not itemID or #Owned.list == 0 then return end
    -- Cheapest first: the first with someone else's stock is the lowest;
    -- every tier with others' stock counts toward "how many under you". A
    -- tier only your alts list is theirs; a mixed one stays someone else's.
    local n = AH.GetNumCommoditySearchResults(itemID) or 0
    local low, others, altLow, used = false, {}, nil, {}
    for i = 1, n do
        local r = AH.GetCommoditySearchResultInfo(itemID, i)
        local theirs = r and (r.quantity - (r.numOwnerItems or 0)) or 0
        if theirs > 0 then
            local alt = AltAH.AltFor(itemID, r.unitPrice, theirs, r.owners, r.totalNumberOfOwners, used)
            if alt then
                if not altLow then altLow = { unit = r.unitPrice, key = alt } end
            else
                if not low then low = r.unitPrice end
                others[#others + 1] = { unit = r.unitPrice, qty = theirs }
            end
        end
    end
    if not Owned.RealAnswer(n, low ~= false or altLow ~= nil, hasFull(AH.HasFullCommoditySearchResults, itemID)) then return end
    Owned.lowest["c" .. itemID] = low
    Owned.others["c" .. itemID] = others
    Owned.altLow["c" .. itemID] = altLow
    A:Fire("OWNED_CHANGED")
end)

--- Cancel one auction. Must be called from a click or key press.
function Owned:Cancel(a)
    if not a or a.sold then return end
    if self.busy and GetTime() - self.busy < 4 then return end
    self.busy = GetTime()
    local info = a.key and A.KeyInfo and A.KeyInfo(a.key)
    self.cancelling = { at = GetTime(), qty = a.quantity or a.qty, name = (info and info.name) or a.name }
    local was = A.From("My auctions")
    AH.CancelAuction(a.auctionID)
    A.From(was)
end

function Owned:NextUndercut()
    for _, a in ipairs(self.list) do
        if self:IsUndercut(a) then return a end
    end
end

--- listed, undercut, sold, and how many only your other characters list
--- for less (ALT CHEAPEST).
function Owned:Counts()
    local listed, under, sold, alt = 0, 0, 0, 0
    for _, a in ipairs(self.list) do
        if a.sold then sold = sold + 1
        else
            listed = listed + 1
            if self:IsUndercut(a) then under = under + 1
            elseif self:AltCheapest(a) then alt = alt + 1 end
        end
    end
    return listed, under, sold, alt
end

--------------------------------------------------------------------- View

local function clock(s)
    if s >= 3600 then return string.format("%dh %02dm", math.floor(s / 3600), math.floor(s / 60) % 60) end
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

local function timeText(a)
    if a.sold then
        -- Counts down to the money arriving in your mailbox (the same
        -- arrival time as Mail gold's line for the sale).
        local left = (a.mailAt or ((a.soldAt or time()) + MAIL_DELAY)) - time()
        if left <= 0 then return A.ccRole("green") .. "in your mail|r" end
        return A.ccRole("green") .. "mail in " .. clock(left) .. "|r"
    end
    local s = a.timeLeftSeconds
    if s and s > 0 then
        if s >= 3600 then return string.format("%dh %02dm", math.floor(s / 3600), math.floor(s / 60) % 60) end
        return string.format("%dm", math.max(1, math.floor(s / 60)))
    end
    local bands = { [0] = "< 30m", [1] = "30m - 2h", [2] = "2 - 12h", [3] = "12 - 48h" }
    return bands[a.timeLeft] or ""
end

-- The list's two views: this character's auctions, or every character's
-- (yours live, your alts' as last saved). Kept per character.
local VIEWS = { { "me", "THIS CHARACTER" }, { "all", "ALL CHARACTERS" } }

local function viewMode()
    if not AltAH.On() then return "me" end
    return A.CharDB().mineView == "all" and "all" or "me"
end
Owned.ViewMode = viewMode

--- The ALL CHARACTERS list: a heading per character, then its listings -
--- you first (live), then each included alt by name (saved, read-only).
--- Alts with nothing listed fold into one line at the end.
function Owned:AllItems()
    local out = {}
    local listed = 0
    for _, a in ipairs(self.list) do if not a.sold then listed = listed + 1 end end
    out[#out + 1] = { head = true, isMe = true, n = listed, sold = #self.list - listed }
    -- (A column picked: each character's listings in that order.)
    for _, a in ipairs(self:SortRows(self.list)) do out[#out + 1] = a end
    local X = AltAH.Core()
    local none = {}
    if X then
        local ok, rows = pcall(X.List, X, { sort = "name" })
        for _, row in ipairs(ok and type(rows) == "table" and rows or {}) do
            local list, at = AltAH.Listings(row.key)
            if #list > 0 then
                -- Still up first, ended last.
                table.sort(list, function(x, y)
                    local ex, ey = AltAH.Ended(x), AltAH.Ended(y)
                    if ex ~= ey then return ey end
                    return x.id < y.id
                end)
                local live = 0
                for _, e in ipairs(list) do if not AltAH.Ended(e) then live = live + 1 end end
                out[#out + 1] = { head = true, key = row.key, n = live, ended = #list - live, at = at }
                local rows = {}
                for _, e in ipairs(list) do
                    rows[#rows + 1] = { alt = row.key, e = e, at = at }
                end
                for _, x in ipairs(self:SortRows(rows)) do out[#out + 1] = x end
            else
                none[#none + 1] = { key = row.key, at = at }
            end
        end
    end
    if #none > 0 then out[#out + 1] = { head = true, none = none } end
    return out
end

--- Your alts' listings in the ALL CHARACTERS view: still up, and ended,
--- over every included alt.
function Owned:AltCounts()
    local live, gone = 0, 0
    local X = AltAH.Core()
    if not X then return 0, 0 end
    local ok, rows = pcall(X.List, X, {})
    for _, row in ipairs(ok and type(rows) == "table" and rows or {}) do
        for _, e in ipairs((AltAH.Listings(row.key))) do
            if AltAH.Ended(e) then gone = gone + 1 else live = live + 1 end
        end
    end
    return live, gone
end

-- A heading line's text: "Brandy Mae  ·  5 listed  ·  AH read 6h ago".
local function headText(h)
    local dim, dot = A.ccRole("textDim"), "  \194\183  "
    if h.none then
        -- A few names; the rest (and every one's age) on the hover.
        local parts = {}
        for i, c in ipairs(h.none) do
            if i > 3 then
                parts[#parts] = parts[#parts] .. dim .. "  +" .. (#h.none - 3) .. " more (hover)|r"
                break
            end
            local name = AltAH.Name(c.key)
            parts[#parts + 1] = c.at and name or (name .. dim .. " (auctions not seen yet)|r")
        end
        return dim .. "Nothing listed:|r " .. table.concat(parts, ", ")
    end
    if h.isMe then
        local text = "You" .. dim .. dot .. h.n .. " listed"
        if h.sold > 0 then text = text .. dot .. h.sold .. " sold" end
        return text .. dot .. "live|r"
    end
    local text = AltAH.Name(h.key) .. dim .. dot .. h.n .. " listed"
    if h.ended > 0 then text = text .. dot .. h.ended .. " ended" end
    return text .. dot .. "AH read |r" .. AltAH.AgeText(h.at)
end

-- An alt's saved listing: its item's name, quality and icon.
local function itemOf(id)
    local name, _, quality, _, _, _, _, _, _, icon = F.API.GetItemInfo(id)
    if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return name, quality, icon
end

------------------------------------------------------------------ Sorting

-- Click a column heading to sort the list by it, click it again to turn
-- the order round (Equinox 11-18). Kept per character (A.CharDB().mineSort
-- = { key, asc }); none picked = the order the auction house gives (by
-- name). Each row's value is worked out once before sorting (a name or a
-- price arriving mid-sort can't upset it); rows with nothing to sort by
-- (bid only, "..." still checking) go last either way; equal values keep
-- the auction house's order. CANCEL NEXT UNDERCUT doesn't follow the sort:
-- the row it cancels is lit as always.
-- ALL CHARACTERS sorts within each character's listings.
local SORT_KEYS = { name = true, qty = true, mine = true, low = true, time = true, state = true }
-- The first click's direction: names A-Z, least time left first, problems
-- (UNDERCUT) first; numbers biggest first.
local SORT_FIRST_ASC = { name = true, time = true, state = true }
Owned.SORT_KEYS = SORT_KEYS

--- The column picked and its direction (true = A-Z / low to high), or nil.
local function sortChoice()
    local s = A.CharDB().mineSort
    if type(s) == "table" and SORT_KEYS[s.key] then return s.key, s.asc and true or false end
    return nil
end
Owned.SortChoice = sortChoice

--- Pick a column: a new one starts in its usual direction, the same one
--- again turns round.
function Owned:SetSort(key)
    if not SORT_KEYS[key] then return end
    local cur, asc = sortChoice()
    if cur == key then
        asc = not asc
    else
        asc = SORT_FIRST_ASC[key] and true or false
    end
    A.CharDB().mineSort = { key = key, asc = asc }
end

-- STATUS from top to bottom: UNDERCUT, ALT CHEAPEST, checking..., cheapest
-- (an alt's "listed" with them), SOLD, ENDED.
local STATE_UNDER, STATE_ALT, STATE_CHECK, STATE_OK, STATE_SOLD, STATE_ENDED = 1, 2, 3, 4, 5, 6

-- One row's value for a column (nil: nothing to sort by).
local function sortValue(a, key)
    if a.alt then
        -- One of your alts' saved listings (ALL CHARACTERS).
        local e = a.e
        if key == "name" then
            local name = itemOf(e.id)
            return name and name:lower() or nil
        elseif key == "qty" then return e.q
        elseif key == "mine" then return e.u and e.u * (e.q or 1) or nil
        elseif key == "low" then return nil
        elseif key == "time" then
            return type(e.exp) == "number" and math.max(0, e.exp - now()) or nil
        elseif key == "state" then return AltAH.Ended(e) and STATE_ENDED or STATE_OK end
        return nil
    end
    if key == "name" then
        local info = A.KeyInfo(a.key)
        return info and info.name and info.name:lower() or nil
    elseif key == "qty" then return a.quantity
    elseif key == "mine" then
        -- The whole sale or listing (Equinox 11-19: 100 Essence of Fire is a
        -- bigger sale than one item at 35s): what the column's bottom line
        -- shows on a stack, and the price itself on one.
        if a.sold then return a.total end
        return Owned.ListedWhole(a)
    elseif key == "low" then
        -- A sale shows what you get there.
        if a.sold then return a.net end
        -- What the column shows: someone else's cheapest, or your alt's.
        local low = Owned:Lowest(a)
        local altKey, altUnit = Owned:AltCheapest(a)
        if altKey and (not low or altUnit < low) then return altUnit end
        return low
    elseif key == "time" then
        if a.sold then
            return math.max(0, (a.mailAt or ((a.soldAt or time()) + MAIL_DELAY)) - time())
        end
        local s = a.timeLeftSeconds
        if type(s) == "number" and s > 0 then return s end
        return BAND_END[a.timeLeft]
    elseif key == "state" then
        if a.sold then return STATE_SOLD end
        local under = Owned:IsUndercut(a)
        if under then return STATE_UNDER end
        if Owned:AltCheapest(a) then return STATE_ALT end
        if under == false then return STATE_OK end
        return STATE_CHECK
    end
    return nil
end

--- `rows` in the picked order: a new table (the list itself, the order
--- the auction house gives, is never changed). No column picked: as given.
function Owned:SortRows(rows)
    local key, asc = sortChoice()
    if not key or type(rows) ~= "table" or #rows < 2 then return rows end
    local tmp = {}
    for i, r in ipairs(rows) do tmp[i] = { r = r, i = i, v = sortValue(r, key) } end
    table.sort(tmp, function(x, y)
        local a, b = x.v, y.v
        if a == nil or b == nil then
            if a ~= nil then return true end
            if b ~= nil then return false end
            return x.i < y.i
        end
        if a ~= b then
            if asc then return a < b end
            return a > b
        end
        return x.i < y.i
    end)
    local out = {}
    for i, t in ipairs(tmp) do out[i] = t.r end
    return out
end

------------------------------------------------------------ Money columns

-- A money cell: one or two lines of money, right-aligned, with gold, silver
-- and copper each in a sub-column of its own (silver and copper a fixed
-- width: "88" and its coin), so the units line up down the list whatever
-- the amounts (Equinox 11-18: "1g 2s 3c ea" over "=10g 20s 3c" was hard to
-- read). A short dim tag ("ea", "=", "alt") follows the amount on the
-- RIGHT, in a narrow column of its own that every cell keeps (tagged or
-- not), so the units still line up down the list: "12s 18c ea" over
-- "24s 36c =" (Equinox 11-19: at the left edge "ea" read as if it were
-- about the quantity beside it). Text that isn't money ("none", "bid
-- only") ends where the copper does.
--   cell:Set(nil)                         empty
--   cell:Set({ text = "..." })            text
--   cell:Set({ lines = { l1, l2 } })      money lines; l = { amount, tag,
--                                         role } (role: A.ccRole's, e.g.
--                                         "green"); l1 = false leaves the
--                                         top line empty (a sale's YOU GET
--                                         sits level with its "=" total)
local MoneyCell = {}

local function moneyCell(row, width, size)
    local sz = Kit.Sz
    local cell = F.NewFrame("Frame", nil, row)
    cell.Set, cell.Plain = MoneyCell.Set, MoneyCell.Plain
    cell:SetSize(width, sz(28))
    cell:EnableMouse(false)
    size = size or 12
    -- The sub-columns: "88" and its coin, measured in the cell's own font
    -- (a little room beside each); a font that measures oddly gets a
    -- sensible width instead.
    local probe = Kit.Label(cell, "", "mono", size, M.color.text)
    local _, sPart = A.MoneyParts(888800)
    probe:SetText(sPart)
    local w = math.floor(((probe.GetStringWidth and probe:GetStringWidth()) or 0) + 0.5) + 2
    if w < sz(16) then w = sz(30) end
    w = math.min(w, math.floor(width * 0.3))
    probe:SetText("")
    probe:Hide()
    cell.partW = w
    cell.gap = 3
    -- The tag column: as wide as the widest tag ("alt"), in the tag's font.
    local tagSize = math.max(8, size - 3)
    local tprobe = Kit.Label(cell, "", "mono", tagSize, M.color.textDim)
    tprobe:SetText("alt")
    local tw = math.floor(((tprobe.GetStringWidth and tprobe:GetStringWidth()) or 0) + 0.5) + 2
    if tw < sz(10) then tw = sz(20) end
    tw = math.min(tw, math.floor(width * 0.2))
    tprobe:SetText("")
    tprobe:Hide()
    cell.tagW = tw
    cell.lines = {}
    for i = 1, 2 do
        local l = {}
        l.c = Kit.Label(cell, "", "mono", size, M.color.text)
        l.c:SetWidth(w)
        l.c:SetJustifyH("RIGHT")
        l.c:SetWordWrap(false)
        l.s = Kit.Label(cell, "", "mono", size, M.color.text)
        l.s:SetWidth(w)
        l.s:SetJustifyH("RIGHT")
        l.s:SetWordWrap(false)
        l.s:SetPoint("RIGHT", l.c, "LEFT", -cell.gap, 0)
        -- Gold: as wide as it needs, growing left from silver.
        l.g = Kit.Label(cell, "", "mono", size, M.color.text)
        l.g:SetJustifyH("RIGHT")
        l.g:SetWordWrap(false)
        l.g:SetPoint("RIGHT", l.s, "LEFT", -cell.gap, 0)
        l.tag = Kit.Label(cell, "", "mono", tagSize, M.color.textDim)
        l.tag:SetWidth(tw)
        l.tag:SetJustifyH("LEFT")
        l.tag:SetWordWrap(false)
        l.tag:SetPoint("LEFT", l.c, "RIGHT", cell.gap, 0)
        cell.lines[i] = l
    end
    cell.text = Kit.Label(cell, "", "mono", size, M.color.text)
    cell.text:SetPoint("TOPLEFT", cell, "TOPLEFT", 0, 0)
    cell.text:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", -(tw + cell.gap), 0)
    cell.text:SetJustifyH("RIGHT")
    cell.lineGap = sz(7)
    return cell
end

local function paint(text, role)
    if text == "" or not role then return text end
    return A.ccRole(role) .. text .. "|r"
end

function MoneyCell:Set(spec)
    spec = spec or {}
    local lines = spec.lines or {}
    local n = math.min(2, #lines)
    for i = 1, 2 do
        local l, m = self.lines[i], (i <= n) and lines[i] or nil
        local y = 0
        if n == 2 then y = (i == 1) and self.lineGap or -self.lineGap end
        -- Copper ends left of the tag column; the tag follows it.
        l.c:ClearAllPoints()
        l.c:SetPoint("RIGHT", self, "RIGHT", -(self.tagW + self.gap), y)
        if m and m.amount then
            local g, s, c = A.MoneyParts(m.amount)
            l.g:SetText(paint(g, m.role))
            l.s:SetText(paint(s, m.role))
            l.c:SetText(paint(c, m.role))
            l.tag:SetText(m.tag or "")
        else
            l.g:SetText("")
            l.s:SetText("")
            l.c:SetText("")
            l.tag:SetText("")
        end
    end
    self.text:SetText(spec.text or "")
    self.spec = spec
end

--- What a cell shows, as plain words (tests, and reading a row back):
--- "32c ea / 18s 88c =".
function MoneyCell:Plain()
    local spec = self.spec or {}
    if spec.text then return (spec.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    local out = {}
    for _, m in ipairs(spec.lines or {}) do
        if m and m.amount then
            out[#out + 1] = A.MoneyPlain(m.amount) .. (m.tag and (" " .. m.tag) or "")
        end
    end
    return table.concat(out, " / ")
end
Owned.MoneyCell = moneyCell

local View = {}

local function build(parent)
    local v = setmetatable({ parent = parent }, { __index = View })

    local refresh = W:Button(parent, "REFRESH", "ghost", 100, 32)
    refresh:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    refresh:SetScript("OnClick", function() Owned:Query(true) end)

    local cancelNext = W:Button(parent, "CANCEL NEXT UNDERCUT", "primary", 220, 32)
    cancelNext:SetPoint("LEFT", refresh, "RIGHT", 10, 0)
    cancelNext:SetScript("OnClick", function() Owned:Cancel(Owned:NextUndercut()) end)
    W.AttachTooltip(cancelNext, "Cancel next undercut",
        "Cancels the next auction someone has undercut, one per press, so you can post it again at a better price. Canceling may cost part of the deposit. Auctions only your other characters list for less (ALT CHEAPEST) are left alone.")
    v.cancelNext = cancelNext

    local cancel = W:Button(parent, "CANCEL SELECTED", "danger", 150, 32)
    cancel:SetPoint("LEFT", cancelNext, "RIGHT", 10, 0)
    cancel:SetScript("OnClick", function() Owned:Cancel(v.selected) end)
    v.cancel = cancel

    -- THIS CHARACTER / ALL CHARACTERS (with your alt features on).
    local views = W:Segmented(parent, VIEWS, function(key)
        A.CharDB().mineView = key
        v.selected = nil
        v:Refresh()
    end, { height = 32, fontSize = 11 })
    views:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    for _, b in ipairs(views.buttons) do
        if b.key == "all" then
            W.AttachTooltip(b, "All characters",
                "Every listing of your included characters, as each one last saw the auction house (log in on one and open the auction house to update it). Read-only: cancel on that character.")
        else
            W.AttachTooltip(b, "This character", "This character's auctions, live.")
        end
    end
    v.views = views

    local status = M:Label(parent, "", "body", 12, M.color.textDim)
    status:SetPoint("LEFT", cancel, "RIGHT", 14, 0)
    status:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    status:SetJustifyH("LEFT")
    v.status = status

    -- TOTAL SOLD: what every sale not yet collected brings (Equinox 11-18).
    local total = F.NewFrame("Frame", nil, parent)
    total:SetHeight(16)
    total:SetPoint("TOPLEFT", parent, "TOPLEFT", 2, -40)
    total:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -40)
    total.caption = Kit.Caption(total, "TOTAL SOLD", 9)
    total.caption:SetPoint("LEFT", total, "LEFT", 0, 0)
    total.text = M:Label(total, "", "body", 12, M.color.text)
    total.text:SetPoint("LEFT", total.caption, "RIGHT", 8, 0)
    total.text:SetPoint("RIGHT", total, "RIGHT", 0, 0)
    total.text:SetJustifyH("LEFT")
    total.text:SetWordWrap(false)
    W.AttachTooltip(total, "Total sold", function()
        return "What your sold auctions bring after the auction house's 5% cut, added up: the YOU GET column. "
            .. "The money reaches your mailbox an hour after each sale (your deposit comes back on top). "
            .. "Mail gold shows the same money on its way."
    end)
    v.total = total

    local head = F.NewFrame("Frame", nil, parent)
    head:SetHeight(18)
    head:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -62)
    head:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -62)
    -- Columns, icon and rows at the list text size (Kit.Sz; Normal = as always).
    local sz = Kit.Sz
    local W_STATE, W_TIME, W_PRICE, W_QTY, ICON = sz(135), sz(90), sz(140), sz(50), sz(22)
    -- Each heading is a button: a click sorts by its column, again turns
    -- the order round; the sorted one shows a small arrow (up = A-Z / low
    -- to high). The Browse tab's headings' look: the caption, lit on hover.
    v.headers = {}
    local hover = A.BLIZZ and M.color.text or M.color.accent
    local function heading(key, text, width, rightOf, pad, justify, tipTitle, tip)
        local b = F.NewFrame("Button", nil, head)
        b:SetHeight(18)
        if width then b:SetWidth(width) end
        b:RegisterForClicks("LeftButtonUp")
        b.key, b.justify = key, justify or "RIGHT"
        b.text = Kit.ListCaption(b, text, 9)
        b.text:SetAllPoints(b)
        b.text:SetJustifyH(b.justify)
        b.text:SetWordWrap(false)
        b.arrow = b:CreateTexture(nil, "OVERLAY")
        b.arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
        b.arrow:SetSize(sz(10), sz(10))
        -- ForeverForge: the accent; Blizzard: the game's own gold arrow.
        if not A.BLIZZ then
            b.arrow:SetDesaturated(true)
            b.arrow:SetVertexColor(unpackColor(M.color.accent))
        end
        b.arrow:Hide()
        b:SetScript("OnClick", function() v:SortBy(key) end)
        if tip then
            -- What the column means, with the same hover colour.
            b.fgOnEnter = function() b.text:SetTextColor(unpackColor(hover)) end
            b.fgOnLeave = function() b.text:SetTextColor(unpackColor(Kit.CaptionColor())) end
            W.AttachTooltip(b, tipTitle, tip)
        else
            b:SetScript("OnEnter", function() b.text:SetTextColor(unpackColor(hover)) end)
            b:SetScript("OnLeave", function() b.text:SetTextColor(unpackColor(Kit.CaptionColor())) end)
        end
        if rightOf then b:SetPoint("RIGHT", rightOf, rightOf == head and "RIGHT" or "LEFT", pad, 0) end
        v.headers[key] = b
        return b
    end
    local hState = heading("state", "STATUS", W_STATE, head, -17)
    local hTime = heading("time", "TIME LEFT", W_TIME, hState, -10)
    local hLow = heading("low", "CHEAPEST / YOU GET", W_PRICE, hTime, -10, nil, "Cheapest / You get",
        "Still listed: the cheapest price each anyone else asks for the item (\"alt\": one of your own characters'). "
        .. "Sold: what reaches your mailbox after the auction house's 5% cut. Click to sort.")
    local hMine = heading("mine", "YOUR PRICE", W_PRICE, hLow, -10, nil, "Your price",
        "Your price for each item. A stack, sold or still listed, shows the price each (\"ea\") with the whole of it under it (\"=\"). "
        .. "Click to sort - by the whole amount, so a big stack comes before one cheap item.")
    local hQty = heading("qty", "QTY", W_QTY, hMine, -10)
    local hName = heading("name", "ITEM", nil, nil, nil, "LEFT")
    hName:SetPoint("LEFT", head, "LEFT", 4 + ICON + 10, 0)
    hName:SetPoint("RIGHT", hQty, "LEFT", -10, 0)

    local list = Kit.List(parent, {
        rowHeight = sz(28),
        build = function(row)
            row.icon = Kit.Icon(row, ICON)
            row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
            row.icon:EnableMouse(false)
            local function col(width, rightOf, pad, size)
                local l = Kit.Label(row, "", "mono", size or 12, M.color.text)
                l:SetWidth(width)
                l:SetJustifyH("RIGHT")
                l:SetPoint("RIGHT", rightOf, rightOf == row and "RIGHT" or "LEFT", pad, 0)
                return l
            end
            row.state = col(W_STATE, row, -6, 11)
            row.time = col(W_TIME, row.state, -10, 11)
            row.low = moneyCell(row, W_PRICE)
            row.low:SetPoint("RIGHT", row.time, "LEFT", -10, 0)
            row.mine = moneyCell(row, W_PRICE)
            row.mine:SetPoint("RIGHT", row.low, "LEFT", -10, 0)
            row.qty = col(W_QTY, row.mine, -10)
            row.name = Kit.Label(row, "", "body", 13, M.color.text)
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
            row.name:SetPoint("RIGHT", row.qty, "LEFT", -8, 0)
            row.name:SetJustifyH("LEFT")
            row.name:SetWordWrap(false)
            -- A character's heading in ALL CHARACTERS: across the row.
            row.headText = Kit.Label(row, "", "body", 12, M.color.text)
            row.headText:SetPoint("LEFT", row, "LEFT", 8, 0)
            row.headText:SetPoint("RIGHT", row, "RIGHT", -8, 0)
            row.headText:SetJustifyH("LEFT")
            row.headText:SetWordWrap(false)
            row.headText:Hide()
            row:SetScript("OnClick", function(r)
                -- Only this character's own auctions can be picked.
                local a = r.item
                if a and not a.head then
                    if A.ModifiedItemClick(function()
                        return a.alt and a.e and (a.e.s or ("item:" .. a.e.id)) or (a.key and A.LinkFromKey(a.key))
                    end) then return end
                end
                if not r.item or r.item.head or r.item.alt then return end
                v.selected = r.item
                v.list:Refresh()
                -- The button follows the pick at once (Equinox 11-18: a picked
                -- row left CANCEL SELECTED grey until the tab redrew, e.g.
                -- after alt-tabbing).
                v.cancel:SetEnabledState(not r.item.sold)
            end)
            row:SetScript("OnDoubleClick", function(r)
                if not r.item or r.item.head or r.item.alt then return end
                if A.Get("buy.doubleClick", true) then Owned:Cancel(r.item) end
            end)
            row:SetScript("OnEnter", function(r) v:RowTooltip(r) end)
            row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end,
        update = function(row, a)
            v:UpdateRow(row, a)
        end,
    })
    list:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 20)
    v.list = list

    local empty = M:Label(list, "You have nothing on the auction house.", "body", 13, M.color.textFaint)
    empty:SetPoint("CENTER")
    v.empty = empty

    local keyHint = M:Label(parent, "", "body", 11, M.color.textDim)
    keyHint:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 2, 0)
    v.keyHint = keyHint

    A:On("OWNED_CHANGED", function() if parent:IsVisible() then v:Refresh() end end)
    -- Another character's list arriving (a sync) or an alt setting changing.
    local R = F.Registry
    if R and R.On then
        local function redraw() if parent:IsVisible() then v:Refresh() end end
        R:On("FG_ALTS_CHANGED", function(_, section)
            if section == nil or section == "ah" or section == "forgotten" or section == "linked" then redraw() end
        end)
        R:On("FG_ALT_SETTINGS_CHANGED", redraw)
    end

    -- Tick the countdowns once a second while anything sold is waiting.
    local ticker, acc = CreateFrame("Frame", nil, parent), 0
    ticker:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc < 1 then return end
        acc = 0
        for _, a in ipairs(Owned.list) do
            if a.sold then
                v.list:Refresh()
                v:PaintTotal()
                return
            end
        end
    end)
    v:PaintSort()
    return v
end

--- A heading clicked: sort by its column (again: the other way round).
function View:SortBy(key)
    Owned:SetSort(key)
    self:PaintSort()
    self:Refresh()
end

--- The small arrow on the sorted column's heading, beside its caption
--- (up: A-Z / low to high; down: the other way). None while unsorted.
function View:PaintSort()
    local key, asc = sortChoice()
    for k, b in pairs(self.headers or {}) do
        if k == key then
            local w = (b.text.GetStringWidth and b.text:GetStringWidth()) or 0
            b.arrow:ClearAllPoints()
            if b.justify == "LEFT" then
                b.arrow:SetPoint("LEFT", b, "LEFT", w + 3, 0)
            else
                b.arrow:SetPoint("RIGHT", b, "RIGHT", -(w + 3), 0)
            end
            -- The texture points down; flipped for up.
            if asc then b.arrow:SetTexCoord(0, 1, 1, 0) else b.arrow:SetTexCoord(0, 1, 0, 1) end
            b.arrow:Show()
            b.sortDir = asc and "up" or "down"
        else
            b.arrow:Hide()
            b.sortDir = nil
        end
    end
end

--- A SOLD row's two money cells (moneyCell specs): YOUR PRICE, the price
--- each ("ea", dim) over the whole sale ("="), or one amount when one sold;
--- and CHEAPEST / YOU GET, what reaches your mailbox after the 5% cut, in
--- green, level with the whole sale (Parzival 11-15, Equinox 11-18).
function Owned.SoldCells(a)
    local dim = A.ccRole("textDim")
    local two = (a.quantity or 1) > 1 and a.unit and a.total
    local mine
    if not a.total then
        mine = { text = dim .. "?|r" }
    elseif two then
        mine = { lines = { { amount = math.floor(a.unit + 0.5), tag = "ea", role = "textDim" },
            { amount = a.total, tag = "=" } } }
    else
        mine = { lines = { { amount = a.total } } }
    end
    local get = {}
    if a.net then
        local l = { amount = a.net, role = "green" }
        get = { lines = two and { false, l } or { l } }
    end
    return mine, get
end

--- A listed (not yet sold) auction's whole price: the buyout of an
--- item's listing, the price each times how many for a stackable. nil:
--- bid only.
function Owned.ListedWhole(a)
    if not a then return nil end
    local q = math.max(1, a.quantity or 1)
    if not a.buyoutAmount then
        return a.unit and math.floor(a.unit * q + 0.5) or nil
    end
    if a.commodity then return a.buyoutAmount * q end
    return a.buyoutAmount
end

--- YOUR PRICE for a listing still up, laid out like a sale's (Equinox
--- 11-19): more than one, the price each ("ea", dim) over the whole
--- listing ("="); one, its price. `whole` nil: unit * qty.
function Owned.ListedMine(unit, qty, whole)
    local dim = A.ccRole("textDim")
    if not unit then return { text = dim .. "bid only|r" } end
    qty = qty or 1
    local each = math.floor(unit + 0.5)
    if qty > 1 then
        return { lines = { { amount = each, tag = "ea", role = "textDim" },
            { amount = whole or math.floor(unit * qty + 0.5), tag = "=" } } }
    end
    return { lines = { { amount = each } } }
end

--- CHEAPEST for a listing still up: level with the price each (the top
--- line) when YOUR PRICE has two lines. `line`: { amount, tag }.
function Owned.ListedLow(line, qty)
    if (qty or 1) > 1 then return { lines = { line, false } } end
    return { lines = { line } }
end

--- TOTAL SOLD: every SOLD row (a sale whose money isn't collected yet),
--- how many, what they bring (the YOU GET column added up: the same money
--- as Mail gold's lines, which Mail:Reconcile hands each row), how many
--- have no price yet, and how many are already in the mailbox.
function Owned:SoldTotal()
    local t = { count = 0, net = 0, unpriced = 0, arrived = 0 }
    local now = time()
    for _, a in ipairs(self.list or {}) do
        if a.sold then
            t.count = t.count + 1
            if a.net then t.net = t.net + a.net else t.unpriced = t.unpriced + 1 end
            if (a.mailAt or ((a.soldAt or now) + MAIL_DELAY)) <= now then t.arrived = t.arrived + 1 end
        end
    end
    return t
end

--- TOTAL SOLD's line: "4 sold  ·  4g 12s 30c on its way to your mail".
function Owned.SoldTotalText(t)
    local dim = A.ccRole("textDim")
    if not t or t.count == 0 then return dim .. "nothing sold waiting|r" end
    local text = t.count .. " sold"
    if t.net > 0 or t.unpriced == 0 then
        text = text .. "  \194\183  " .. A.ccRole("green") .. A.Money(t.net) .. "|r"
            .. (t.arrived >= t.count and " in your mailbox" or " on its way to your mail")
    end
    if t.unpriced > 0 then
        text = text .. dim .. "  (" .. t.unpriced .. " not priced yet)|r"
    end
    return text
end

--- STILL LISTED (CurseForge 11-18: "the amount of money you'll make from
--- all posted items"): this character's unsold auctions with a buyout -
--- how many, and what they'd bring after the 5% cut if they all sell at
--- your price. Bid-only ones aren't counted.
function Owned:ListedTotal()
    local t = { count = 0, net = 0, bidOnly = 0 }
    for _, a in ipairs(self.list or {}) do
        if not a.sold then
            if a.unit then
                t.count = t.count + 1
                local total = math.floor(a.unit * (a.quantity or 1) + 0.5)
                t.net = t.net + (A.Mail and A.Mail.Net and A.Mail.Net(total) or math.floor(total * 0.95 + 0.5))
            else
                t.bidOnly = t.bidOnly + 1
            end
        end
    end
    return t
end

--- "27 listed  ·  ~38g 12s if they all sell" (empty when nothing's up).
function Owned.ListedTotalText(t)
    if not t or t.count == 0 then return "" end
    return t.count .. " listed  \194\183  " .. A.ccRole("accent") .. "~" .. A.Money(t.net) .. "|r"
        .. A.ccRole("textDim") .. " if they all sell|r"
end

--- A SOLD row's tooltip lines ({ text, Kit tip role }): the sale, the cut,
--- what you get and when it arrives.
function Owned.SoldLines(a)
    local out = {}
    local n = a.quantity or 1
    if a.total then
        out[#out + 1] = { "Sold " .. n .. (n > 1 and a.unit and (" at " .. A.MoneyPlain(math.floor(a.unit + 0.5)) .. " each") or "")
            .. ": " .. A.MoneyPlain(a.total), "tipBody" }
    end
    if a.net and a.netExact then
        out[#out + 1] = { "You get " .. A.MoneyPlain(a.net) .. " (from the mailbox's invoice: your deposit back included).", "tipBody" }
    elseif a.net and a.total then
        out[#out + 1] = { "The auction house keeps 5% (" .. A.MoneyPlain(a.total - a.net) .. "): you get "
            .. A.MoneyPlain(a.net) .. ", plus your deposit back.", "tipBody" }
    end
    local left = (a.mailAt or ((a.soldAt or time()) + MAIL_DELAY)) - time()
    out[#out + 1] = { left > 0 and ("The money reaches your mailbox in " .. clock(left) .. (a.mailExact and "" or " (about)") .. ".")
        or "The money is in your mailbox.", "tipNote" }
    return out
end

-- One of this character's auctions (the list as it always was).
local function updateOwn(v, row, a)
    local info = A.KeyInfo(a.key)
    row.icon:SetItem(info and info.icon, info and info.quality)
    row.name:SetText(info and info.name or "...")
    row.name:SetTextColor(unpackColor(a.sold and M.color.textFaint or (M.quality[info and info.quality or 1] or M.color.text)))
    row.qty:SetText(tostring(a.quantity))
    local dim, green = A.ccRole("textDim"), A.ccRole("green")
    local low = Owned:Lowest(a)
    local altKey, altUnit = Owned:AltCheapest(a)
    if a.sold then
        -- What it sold for (each, then the whole sale) and, where the
        -- cheapest other seller would be, what reaches your mailbox.
        local mine, get = Owned.SoldCells(a)
        row.mine:Set(mine)
        row.low:Set(get)
    else
        -- The price each; a stack also the whole listing under it, as a
        -- sale shows it (Equinox 11-19).
        local q = a.quantity or 1
        row.mine:Set(Owned.ListedMine(a.unit, q, Owned.ListedWhole(a)))
        if not a.unit then q = 1 end
        if altKey and (not low or altUnit < low) then
            -- The cheapest is your own alt's: its price, marked as theirs.
            row.low:Set(Owned.ListedLow({ amount = math.floor(altUnit + 0.5), tag = "alt" }, q))
        elseif low then
            row.low:Set(Owned.ListedLow({ amount = math.floor(low + 0.5) }, q))
        else
            row.low:Set({ text = Owned.lowest[lowestKey(a.key, a.commodity)] == false and (dim .. "none|r") or (dim .. "...|r") })
        end
    end
    row.time:SetText(timeText(a))
    local under = Owned:IsUndercut(a)
    if a.sold then row.state:SetText(green .. "SOLD|r")
    elseif under then
        -- How many others list for less than you: "UNDERCUT (24)".
        local n = Owned:CheaperCount(a)
        local count = ""
        if n and n > 0 then
            count = n >= 10000 and string.format(" (%dK)", math.floor(n / 1000))
                or n >= 1000 and string.format(" (%.1fK)", n / 1000)
                or string.format(" (%d)", n)
        end
        row.state:SetText(A.ccRole("danger") .. "UNDERCUT" .. count .. "|r")
    elseif altKey then
        -- Not an undercut: one of your own characters is cheaper.
        row.state:SetText(A.ccRole("textMuted") .. "ALT CHEAPEST|r")
    elseif under == false then row.state:SetText(green .. "cheapest|r")
    else row.state:SetText(dim .. "checking...|r") end
    row.sel:SetShown(v.selected == a or (not v.selected and Owned:NextUndercut() == a))
end

-- One of your alts' saved listings (ALL CHARACTERS): read-only.
local function updateAlt(row, x)
    local e = x.e
    local name, quality, icon = itemOf(e.id)
    local gone = AltAH.Ended(e)
    row.icon:SetItem(icon, quality)
    row.name:SetText(name or ("item " .. e.id))
    row.name:SetTextColor(unpackColor(gone and M.color.textFaint or (M.quality[quality or 1] or M.color.text)))
    row.qty:SetText(tostring(e.q))
    local dim = A.ccRole("textDim")
    row.mine:Set(Owned.ListedMine(e.u, e.q))
    row.low:Set(nil)
    row.time:SetText(gone and (dim .. "ended|r") or AltAH.LeftText(e))
    row.state:SetText(dim .. (gone and "ENDED" or "listed") .. "|r")
    row.sel:SetShown(false)
end

function View:UpdateRow(row, a)
    local isHead = a.head and true or false
    row.headText:SetShown(isHead)
    for _, part in ipairs({ row.icon, row.name, row.qty, row.mine, row.low, row.time, row.state }) do
        part:SetShown(not isHead)
    end
    if isHead then
        row.headText:SetText(headText(a))
        row.sel:SetShown(false)
    elseif a.alt then
        updateAlt(row, a)
    else
        updateOwn(self, row, a)
    end
end

function View:RowTooltip(r)
    local a = r.item
    if not a then return end
    if a.head then
        if a.isMe then return end
        if a.none then
            -- Every folded character, with when its auctions were last read.
            GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
            Kit.TipLine("Nothing listed", "tipTitle")
            for _, c in ipairs(a.none) do
                local age = c.at and ("AH read " .. AltAH.AgeText(c.at)) or "auctions not seen yet"
                GameTooltip:AddDoubleLine(AltAH.Name(c.key), age, 0.9, 0.9, 0.9, 0.75, 0.75, 0.75)
            end
            Kit.TipLine("As each last saw the auction house. Log in on one and open the auction house to update it.",
                "tipNote", true)
            GameTooltip:Show()
            return
        end
        local who = AltAH.Name(a.key, true)
        GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
        Kit.TipLine(who, "tipTitle")
        Kit.TipLine("As " .. who .. " last saw the auction house (" .. AltAH.AgeText(a.at)
            .. "). Log in on " .. who .. " and open the auction house to update it.", "tipBody", true)
        GameTooltip:Show()
        return
    end
    if a.alt then
        local e = a.e
        local who = AltAH.Name(a.alt, true)
        Kit.ItemTooltip(r, e.s or ("item:" .. e.id), nil, true)
        GameTooltip:AddLine(" ")
        Kit.TipLine("Listed by " .. AltAH.Name(a.alt) .. " \194\183 AH read " .. AltAH.AgeText(a.at), "tipNote", true)
        if AltAH.Ended(e) then
            Kit.TipLine("Ended: sold or expired \194\183 check " .. who .. "'s mail.", "tipNote", true)
        elseif e.est then
            Kit.TipLine("Time left is worked out from what the auction house said then (" .. AltAH.LeftText(e) .. ").", "tipNote", true)
        end
        Kit.TipLine("Log in as " .. who .. " to cancel.", "tipHint", true)
        GameTooltip:Show()
        return
    end
    Kit.ItemTooltip(r, a.link, a.key, true)
    GameTooltip:AddLine(" ")
    if a.sold then
        for _, l in ipairs(Owned.SoldLines(a)) do Kit.TipLine(l[1], l[2], true) end
        GameTooltip:Show()
        return
    end
    local altKey, altUnit = Owned:AltCheapest(a)
    if altKey then
        Kit.TipLine("Cheapest is one of your other characters: " .. AltAH.Name(altKey) .. " ("
            .. A.MoneyPlain(math.floor(altUnit + 0.5)) .. (a.commodity and " each" or "")
            .. "). Not an undercut, so CANCEL NEXT UNDERCUT leaves it alone.", "tipNote", true)
    end
    local cost = AH.GetCancelCost and AH.GetCancelCost(a.auctionID)
    Kit.TipLine("Click to pick it, double-click to cancel it." ..
        ((cost and cost > 0) and ("  Canceling costs " .. A.MoneyPlain(cost) .. ".") or ""),
        "tipHint", true)
    GameTooltip:Show()
end

function View:Refresh()
    -- A selection that has gone (cancelled, sold) is dropped.
    if self.selected then
        local still = false
        for _, a in ipairs(Owned.list) do if a.auctionID == self.selected.auctionID then still = a end end
        self.selected = still or nil
    end
    local on = AltAH.On()
    local mode = viewMode()
    self.views:SetShown(on)
    self.views:SetValue(mode, true)
    self.status:SetPoint("RIGHT", self.parent, "RIGHT", on and -(self.views:GetWidth() + 10) or 0, 0)
    local listed, under, sold, alt = Owned:Counts()
    local parts = { listed .. " listed" }
    if under > 0 then parts[#parts + 1] = A.ccRole("danger") .. under .. " undercut|r" end
    if alt > 0 then parts[#parts + 1] = alt .. " alt cheapest" end
    if sold > 0 then parts[#parts + 1] = sold .. " sold" end
    local hasAny = #Owned.list > 0
    if mode == "all" then
        local live, gone = Owned:AltCounts()
        hasAny = hasAny or live + gone > 0
        parts[#parts + 1] = "alts " .. live .. " listed" .. (gone > 0 and (", " .. gone .. " ended") or "")
        self.list:SetItems(Owned:AllItems(), true)
        self.empty:SetText(Owned.loading and "Loading your auctions..." or "None of your characters has anything listed.")
    else
        self.list:SetItems(Owned:SortRows(Owned.list), true)
        self.empty:SetText(Owned.loading and "Loading your auctions..." or "You have nothing on the auction house.")
    end
    self.empty:SetShown(not hasAny)
    self.status:SetText(table.concat(parts, "  \194\183  "))
    self:PaintTotal(mode)
    self.cancelNext:SetEnabledState(under > 0)
    self.cancel:SetEnabledState(self.selected ~= nil and not self.selected.sold)
    local key = GetBindingKey and GetBindingKey("FOREVERFORGE_AUCTION_NEXT")
    self.keyHint:SetText(key and ("Press " .. A.ccRole("accent") .. key .. "|r to cancel the next undercut auction.")
        or "Tip: your ForeverForge Auction key binding cancels the next undercut auction on this tab.")
end

--- TOTAL SOLD's line (this character's sales: alts' sales are in Mail gold).
function View:PaintTotal(mode)
    if not self.total then return end
    local text = Owned.SoldTotalText(Owned:SoldTotal())
    local listed = Owned.ListedTotalText(Owned:ListedTotal())
    if listed ~= "" then text = text .. A.ccRole("textDim") .. "     |r" .. listed end
    if (mode or viewMode()) == "all" then text = text .. A.ccRole("textDim") .. "  (this character)|r" end
    self.total.text:SetText(text)
end

function View:OnShow()
    Owned:Query()
    self:Refresh()
end

A.Window:AddPage("mine", "My auctions", build, 4)
