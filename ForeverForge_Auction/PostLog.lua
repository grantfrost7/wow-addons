--[[---------------------------------------------------------------------------
    ForeverForge Auction - PostLog.lua

    POSTING HISTORY (Equinox 11-23: "keep track of how many times I have
    tried and failed to sell" - to know when to stop relisting an item and
    vendor or disenchant it instead).

    Per item and random suffix ("of the Bear" and "of the Eagle" apart -
    on Forever the link has no suffix field, so the item's name tells:
    A.SuffixOf), per realm group and faction like the price books,
    account-wide:
      - lifetime: auctions posted / sold / expired / cancelled, the units
        of each, money sold for and money asked (price x units), the last
        post and the last sale
      - tries: one try is one posting of the item (posting 3 copies at once,
        or again within 5 minutes, is one try); the current run is the
        tries since the last sale, and each sale keeps how many it took
      - the last 5 sales (day, tries, price each), the last 7 days and the
        last 3 calendar months (posted, sold, expired each), and posts /
        sales by weekday and by 4-hour block of the day

    Where it comes from (nothing is searched or sent):
      - a post: Mail.NotePost (the hook on C_AuctionHouse.PostItem /
        PostCommodity, any window) and Mail.Created (the auction the house
        made for it) - PostLog.NotePost / PostLog.Created. A post of 3 gear
        copies is 3 auctions; a stack is 1 auction of N units.
      - each auction made is remembered by this character until it ends
        (CharDB.postLive): a sale notice (AUCTION_SOLD) or a SOLD row of
        your auctions (Mail:Reconcile) for it is a sale, counted once
        whichever comes first; a cancel (the CancelAuction call) is
        counted from the cancel itself; an "Auction expired" letter at the
        mailbox ends the listing of that item whose time is up. Letters are
        read again and again: each is handled once (CharDB.postLetters:
        its subject and when it runs out, kept while it can be there).
        The "Auction cancelled" letter adds nothing (the cancel did).

    Saved compactly: one string per item (PostLog.Encode, format 1), about
    400 bytes for an item with a full history. Items untouched for a year
    are forgotten.

    Shown: one quiet tooltip line, the whole history while the detail key
    is held (Tooltip.lua), the POST hover (UI/PostView.lua - POST AGAIN's
    too), and an amber "Tried 4x since it last sold" on a Posting line.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction

local PL = {}
A.PostLog = PL

PL.FORMAT = 1
PL.SALES = 5                     -- last sales kept
PL.MONTHS = 3                    -- calendar months kept
PL.DAYS = 7                      -- days kept (the last 7 days - Equinox 11-23)
PL.GROUP_TRY = 300               -- posts of an item this close together: one try
PL.KEEP = 365 * 86400            -- an item untouched this long is forgotten
PL.LETTER_MATCH = 1800           -- a letter read again: its run-out time this close
PL.END_SLACK = 3600              -- an expired letter takes a listing whose time is up (this much leeway)
PL.LIVE_KEEP = 31 * 86400        -- a listing waits this long past its end for its letter
PL.GONE_KEEP = 3 * 86400         -- an ended listing is remembered this long (no second count)
PL.RECENT = 90 * 86400           -- sales this recent say what the item usually takes
PL.BEST_AFTER = 5                -- sales before "sells most on" means something

local function secret(v) return issecretvalue and issecretvalue(v) or false end

--- Posting history on (the master setting "Keep posting history").
function PL.On() return A.Get("history.enabled", true) ~= false end
local on = PL.On

--- The tooltip line on (and the master setting).
function PL.TooltipOn() return on() and A.Get("history.tooltip", true) ~= false end

----------------------------------------------------------------- Dates

local MONTH_NAMES = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
local DAY_NAMES = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
local BLOCK_NAMES = { "midnight-4 AM", "4-8 AM", "8 AM-noon", "noon-4 PM", "4-8 PM", "8 PM-midnight" }

--- year, month, day, weekday (1 = Sunday), hour - local time; worked out
--- by hand (UTC) when the game's date() gives no table.
local function parts(t)
    t = math.floor(tonumber(t) or 0)
    local ok, d = pcall(date, "*t", t)
    if ok and type(d) == "table" and d.year and d.month and d.wday and d.hour then
        return d.year, d.month, d.day or 1, d.wday, d.hour
    end
    local days = math.floor(t / 86400)
    local hour = math.floor((t - days * 86400) / 3600)
    local wday = (days + 4) % 7 + 1          -- 1970-01-01 was a Thursday
    local z = days + 719468
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local day = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = mp < 10 and mp + 3 or mp - 9
    local y = yoe + era * 400 + (m <= 2 and 1 or 0)
    return y, m, day, wday, hour
end
PL.Parts = parts   -- (tests)

local function monthIndex(t)
    local y, m = parts(t)
    return y * 12 + m - 1
end

--- "Nov 20" for a day number (days since 1970) or a time.
local function dayText(day)
    local _, m, d = parts(day * 86400 + 43200)
    return MONTH_NAMES[m] .. " " .. d
end

----------------------------------------------------------------- Storage

--- Which book: realm group and faction, as the price books are kept.
local function groupKey()
    local M = A.Market
    local g
    if M and M.RealmGroup then
        local ok, x = pcall(M.RealmGroup)
        if ok and type(x) == "string" and x ~= "" then g = x end
    end
    if not g then
        local ok, x = pcall(F.RealmKey)
        g = ok and type(x) == "string" and x or "?"
    end
    local faction = UnitFactionGroup and UnitFactionGroup("player") or "?"
    return g .. "-" .. tostring(faction or "?")
end
PL.GroupKey = groupKey

--- This book's items: { [priceKey] = packed string }; nil when there is
--- none and `create` isn't set.
local function book(group, create)
    local db = A.DB()
    local h = db.postHist
    if type(h) ~= "table" then
        if not create then return nil end
        h = { v = PL.FORMAT }
        db.postHist = h
    end
    group = group or groupKey()
    local t = h[group]
    if type(t) ~= "table" then
        if not create then return nil end
        t = {}
        h[group] = t
    end
    return t
end

local function zeros(n)
    local t = {}
    for i = 1, n do t[i] = 0 end
    return t
end

local function fresh()
    return { P = 0, S = 0, E = 0, C = 0, PU = 0, SU = 0, EU = 0, CU = 0, SM = 0, AM = 0, T = 0, ST = 0,
        LP = 0, LS = 0, R = 0, RA = 0, sales = {}, mo = {}, days = {}, wp = zeros(7), ws = zeros(7), hp = zeros(6), hs = zeros(6) }
end
PL.Fresh = fresh

local function nums(s, n)
    local out, i = {}, 0
    for v in ((s or "") .. ","):gmatch("([^,]*),") do
        i = i + 1
        out[i] = math.floor(tonumber(v) or 0)
    end
    for j = 1, n do out[j] = out[j] or 0 end
    for j = #out, n + 1, -1 do out[j] = nil end
    return out
end

local function int(v) return string.format("%d", math.floor((tonumber(v) or 0) + 0.5)) end

local function joinInts(t)
    local out = {}
    for i, v in ipairs(t) do out[i] = int(v) end
    return table.concat(out, ",")
end

--- One item's record as a string (format 1):
---   1;P,S,E,C;PU,SU,EU,CU;soldFor,asked;tries,saleTries;lastPost,lastSale;
---   run,runStart;day:tries:each/...;month:posted:sold:expired/...;
---   weekday posts;weekday sales;block posts;block sales;
---   day:posted:sold:expired/gap:posted:sold:expired/... (the last 7 days,
---   newest first: its day number, then each older one as days before the
---   one ahead of it)
function PL.Encode(r)
    local sales, mo = {}, {}
    for i, s in ipairs(r.sales) do sales[i] = int(s.d) .. ":" .. int(s.t) .. ":" .. int(s.p) end
    for i, m in ipairs(r.mo) do mo[i] = int(m.m) .. ":" .. int(m.p) .. ":" .. int(m.s) .. ":" .. int(m.e) end
    local days = {}
    for i, d in ipairs(r.days) do
        local at = i == 1 and d.d or (r.days[i - 1].d - d.d)
        days[i] = int(at) .. ":" .. int(d.p) .. ":" .. int(d.s) .. ":" .. int(d.e)
    end
    return table.concat({
        int(PL.FORMAT),
        joinInts({ r.P, r.S, r.E, r.C }),
        joinInts({ r.PU, r.SU, r.EU, r.CU }),
        joinInts({ r.SM, r.AM }),
        joinInts({ r.T, r.ST }),
        joinInts({ r.LP, r.LS }),
        joinInts({ r.R, r.RA }),
        table.concat(sales, "/"),
        table.concat(mo, "/"),
        joinInts(r.wp), joinInts(r.ws), joinInts(r.hp), joinInts(r.hs),
        table.concat(days, "/"),
    }, ";")
end

--- A record from its string, or nil (not one, or another format).
function PL.Decode(s)
    if type(s) ~= "string" then return nil end
    local f = {}
    for part in (s .. ";"):gmatch("([^;]*);") do f[#f + 1] = part end
    if tonumber(f[1]) ~= PL.FORMAT then return nil end
    local r = fresh()
    local a = nums(f[2], 4)
    r.P, r.S, r.E, r.C = a[1], a[2], a[3], a[4]
    a = nums(f[3], 4)
    r.PU, r.SU, r.EU, r.CU = a[1], a[2], a[3], a[4]
    a = nums(f[4], 2)
    r.SM, r.AM = a[1], a[2]
    a = nums(f[5], 2)
    r.T, r.ST = a[1], a[2]
    a = nums(f[6], 2)
    r.LP, r.LS = a[1], a[2]
    a = nums(f[7], 2)
    r.R, r.RA = a[1], a[2]
    for d, t, p in (f[8] or ""):gmatch("(%-?%d+):(%-?%d+):(%-?%d+)") do
        r.sales[#r.sales + 1] = { d = tonumber(d), t = tonumber(t), p = tonumber(p) }
    end
    for m, p, sd, e in (f[9] or ""):gmatch("(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+)") do
        r.mo[#r.mo + 1] = { m = tonumber(m), p = tonumber(p), s = tonumber(sd), e = tonumber(e) }
    end
    r.wp, r.ws, r.hp, r.hs = nums(f[10], 7), nums(f[11], 7), nums(f[12], 6), nums(f[13], 6)
    for at, p, sd, e in (f[14] or ""):gmatch("(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+)") do
        local prev = r.days[#r.days]
        r.days[#r.days + 1] = { d = prev and (prev.d - tonumber(at)) or tonumber(at), p = tonumber(p), s = tonumber(sd), e = tonumber(e) }
    end
    return r
end

--- An item's key (A.PriceKey), or nil while its suffix isn't known ("?").
function PL.KeyOf(itemID, suffix)
    itemID = tonumber(itemID)
    if not itemID or suffix == "?" then return nil end
    return A.PriceKey(itemID, tonumber(suffix) or 0)
end

--- An item's history in this book: the record and its key, or nil.
function PL.Get(itemID, suffix, group)
    local key = PL.KeyOf(itemID, suffix)
    local t = key and book(group)
    local r = t and PL.Decode(t[key])
    return r, key
end

--- The packed string as saved (tests, size).
function PL.Raw(key, group)
    local t = book(group)
    return t and t[key]
end

local function edit(group, key, fn)
    local t = book(group, true)
    local r = PL.Decode(t[key]) or fresh()
    fn(r)
    t[key] = PL.Encode(r)
    A:Fire("POSTLOG_CHANGED", key)
end

-- The last 7 days (Equinox 11-23): today's bucket, the oldest dropped.
local function bumpDay(r, field, t)
    local day = math.floor(t / 86400)
    local cur = r.days[1]
    if not cur or cur.d < day then
        cur = { d = day, p = 0, s = 0, e = 0 }
        table.insert(r.days, 1, cur)
    elseif cur.d > day then
        cur = nil
        for _, x in ipairs(r.days) do if x.d == day then cur = x end end
        if not cur then return end
    end
    for i = #r.days, 1, -1 do
        if i > PL.DAYS or r.days[i].d <= day - PL.DAYS then table.remove(r.days, i) end
    end
    cur[field] = cur[field] + 1
end

--- The last 7 days of a record: posted, sold, expired.
function PL.Week(r, now)
    local today = math.floor((now or time()) / 86400)
    local p, s, e = 0, 0, 0
    for _, d in ipairs(r and r.days or {}) do
        if d.d > today - PL.DAYS and d.d <= today then p, s, e = p + d.p, s + d.s, e + d.e end
    end
    return p, s, e
end

local function bump(r, field, t)
    bumpDay(r, field, t)
    local idx = monthIndex(t)
    local cur = r.mo[1]
    if not cur or cur.m < idx then
        cur = { m = idx, p = 0, s = 0, e = 0 }
        table.insert(r.mo, 1, cur)
        while #r.mo > PL.MONTHS do table.remove(r.mo) end
    elseif cur.m > idx then
        cur = nil
        for _, x in ipairs(r.mo) do if x.m == idx then cur = x end end
        if not cur then return end
    end
    cur[field] = cur[field] + 1
end

-- What this character has up: { [auctionID] = { k = key, g = book, e =
-- ends, u = units, p = price each, c = stackable, i = itemID, n = name,
-- d = units counted sold, nn = units the notices said, r = units the SOLD
-- rows say } }, or a short { x = 1, e = when } once it ended (so nothing
-- about it is counted twice).
local function liveMap()
    local c = A.CharDB()
    if type(c.postLive) ~= "table" then c.postLive = {} end
    return c.postLive
end
PL.Live = liveMap   -- (tests)

local function ended(map, id, now)
    map[id] = { x = 1, e = now }
end

----------------------------------------------------------------- Posts

local function hoursOf(dur)
    dur = tonumber(dur)
    for _, d in ipairs(A.DURATIONS or {}) do
        if d[1] == dur then
            local h = tonumber(tostring(d[2]):match("(%d+)"))
            if h then return h end
        end
    end
    return 48
end

local function suffixFor(itemID, link, name, loc)
    if not A.SuffixOf then return 0 end
    local ok, s = pcall(A.SuffixOf, itemID, link, { name = name, loc = loc })
    if ok and s ~= nil then return s end
    return "?"
end

--- A post went out (Mail.NotePost's new line `p`): which item and suffix
--- it is (our own post's line knows its suffix), and how long it runs.
function PL.NotePost(p, loc, dur)
    if not on() or type(p) ~= "table" or not p.itemID then return end
    local suffix
    if p.commodity then suffix = 0 end
    local b = A.Post and A.Post.busy
    local e = b and b.entry
    if suffix == nil and e and e.itemID == p.itemID and GetTime() - (b.at or 0) < 2 and e.suffix ~= nil and e.suffix ~= "?" then
        suffix = e.suffix
    end
    if suffix == nil then suffix = suffixFor(p.itemID, p.link, p.item, loc) end
    p.hkey = PL.KeyOf(p.itemID, suffix)
    p.hours = hoursOf(dur)
end

--- The auction house made an auction for post `p` (Mail.Created): one
--- auction posted (a stack's units, or one copy), a try when it's the
--- first of this posting.
function PL.Created(p, auctionID)
    if not on() or type(p) ~= "table" or not p.hkey then return end
    local key, group, now = p.hkey, groupKey(), time()
    local units = p.commodity and math.max(1, math.floor(tonumber(p.qty) or 1)) or 1
    local unit = tonumber(p.unit) or 0
    edit(group, key, function(r)
        r.P, r.PU = r.P + 1, r.PU + units
        r.AM = r.AM + math.floor(unit * units + 0.5)
        -- One try per posting: copies of one post, or posts of it a moment
        -- apart (Blizzard's window posts one at a time), are one.
        local again = p.tried or (r.R > 0 and r.LP >= r.LS and now - r.LP < PL.GROUP_TRY)
        if not again then
            r.T = r.T + 1
            if r.R == 0 then r.RA = now end
            r.R = r.R + 1
        end
        p.tried = true
        r.LP = now
        bump(r, "p", now)
        local _, _, _, wd, hr = parts(now)
        r.wp[wd] = r.wp[wd] + 1
        r.hp[math.floor(hr / 4) + 1] = r.hp[math.floor(hr / 4) + 1] + 1
    end)
    auctionID = tonumber(auctionID)
    if auctionID then
        liveMap()[auctionID] = { k = key, g = group, e = now + (p.hours or 48) * 3600, u = units,
            p = math.floor(unit + 0.5), c = p.commodity and 1 or nil, i = tonumber(p.itemID), n = p.item }
    end
end

----------------------------------------------------------------- Sales

local function recordSale(group, key, units, unit, first, now)
    edit(group, key, function(r)
        r.SU = r.SU + units
        r.SM = r.SM + math.floor((unit or 0) * units + 0.5)
        r.LS = now
        if not first then return end
        -- A new sale: how many tries it took; the run starts again.
        r.S = r.S + 1
        local took = math.max(1, r.R)
        r.ST = r.ST + took
        table.insert(r.sales, 1, { d = math.floor(now / 86400), t = took, p = math.floor((unit or 0) + 0.5) })
        while #r.sales > PL.SALES do table.remove(r.sales) end
        r.R, r.RA = 0, 0
        bump(r, "s", now)
        local _, _, _, wd, hr = parts(now)
        r.ws[wd] = r.ws[wd] + 1
        r.hs[math.floor(hr / 4) + 1] = r.hs[math.floor(hr / 4) + 1] + 1
    end)
end

-- A listing's sales so far: the most the notices or the SOLD rows say
-- (either can come first - each sale counted once), never more than it
-- had. Its first sale is a sale; more units of a stack add to it.
local function settle(map, id, L, unit, now)
    local have = math.min(math.max(L.nn or 0, L.r or 0), L.u or 1)
    local delta = have - (L.d or 0)
    if delta <= 0 then return end
    local first = (L.d or 0) == 0
    L.d = have
    recordSale(L.g, L.k, delta, unit or L.p or 0, first, now)
    if L.d >= (L.u or 1) then ended(map, id, now) end
end

local function nameID(name)
    if type(name) ~= "string" or name == "" or secret(name) then return nil end
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get then return nil end
    local ok, id = pcall(get, name)
    return ok and tonumber(id) or nil
end

local function keyFrom(itemID, link, name)
    itemID = tonumber(itemID) or nameID(name)
    if not itemID then return nil end
    return PL.KeyOf(itemID, suffixFor(itemID, link, name))
end

--- A sale notice (Mail.lua's AUCTION_SOLD).
function PL.Sold(info)
    if not on() or type(info) ~= "table" then return end
    local now, map = time(), liveMap()
    local id = tonumber(info.auctionID)
    local L = id and map[id]
    local qty = math.max(1, math.floor(tonumber(info.qty) or 1))
    local itemID = tonumber(info.itemID)
    if not L and itemID then
        -- Part of a stack sold under another ID: that item's stack still up.
        for aid, x in pairs(map) do
            if x.c and not x.x and x.i == itemID and (x.u or 0) > (x.d or 0) then L, id = x, aid break end
        end
    end
    local key
    if not L and not id then
        -- A notice with no auction ID: the listing of that item that ends
        -- soonest (so its SOLD row later isn't a second sale).
        key = keyFrom(itemID, info.link, info.name)
        for aid, x in pairs(map) do
            if key and not x.x and x.k == key and (x.u or 0) > (x.d or 0) and (not L or x.e < L.e) then L, id = x, aid end
        end
    end
    if L and L.x then return end
    if L then
        L.nn = (L.nn or 0) + qty
        settle(map, id, L, tonumber(info.unit), now)
        return
    end
    -- One we didn't see go up (posted before this, or elsewhere): only for
    -- an item that has a history, once.
    key = key or keyFrom(itemID, info.link, info.name)
    local group = groupKey()
    local t = key and book(group)
    if not (t and t[key]) then return end
    if id then ended(map, id, now) end
    recordSale(group, key, qty, tonumber(info.unit) or 0, true, now)
end

--- The SOLD rows of your auctions (Mail:Reconcile): a sale whose notice
--- was missed (sold while you were away) - or seen before its notice.
function PL.SoldRows(list)
    if not on() or type(list) ~= "table" then return end
    local sums, units = {}, {}
    for _, a in ipairs(list) do
        if type(a) == "table" and a.sold and a.auctionID then
            local q = math.max(1, math.floor(tonumber(a.quantity) or 1))
            sums[a.auctionID] = (sums[a.auctionID] or 0) + q
            units[a.auctionID] = units[a.auctionID] or tonumber(a.unit)
                or (tonumber(a.total) and tonumber(a.total) / q) or nil
        end
    end
    local map, now = liveMap(), time()
    for id, n in pairs(sums) do
        local L = map[id]
        if L and not L.x and n > (L.r or 0) then
            L.r = n
            settle(map, id, L, units[id], now)
        end
    end
end

---------------------------------------------------------- Cancels, expiry

local function recordEnd(group, key, which, units, now)
    edit(group, key, function(r)
        if which == "E" then
            r.E, r.EU = r.E + 1, r.EU + units
            bump(r, "e", now)
        else
            r.C, r.CU = r.C + 1, r.CU + units
        end
    end)
end

--- A cancel went out (the CancelAuction call, any window - My auctions'
--- CANCEL too): counted here, once; its "cancelled" letter adds nothing.
function PL.Cancelled(auctionID)
    if not on() then return end
    local id = tonumber(auctionID)
    if not id then return end
    local map, now = liveMap(), time()
    local L = map[id]
    if L and L.x then return end
    if L then
        ended(map, id, now)
        recordEnd(L.g, L.k, "C", math.max(0, (L.u or 1) - (L.d or 0)), now)
        return
    end
    -- Not one we saw go up: what the price list knows of it, for an item
    -- with a history.
    local cache = A.CharDB().ownedPrices
    local e = type(cache) == "table" and cache[id]
    if type(e) ~= "table" then return end
    local key = keyFrom(e.itemID, e.link, e.item)
    local group = groupKey()
    local t = key and book(group)
    if not (t and t[key]) then return end
    ended(map, id, now)
    recordEnd(group, key, "C", math.max(1, math.floor(tonumber(e.left or e.qty) or 1)), now)
end

-- An "Auction expired" letter seen for the first time: the listing of its
-- item whose time is up (the soonest), counted once. A letter for a
-- listing we never saw go up adds nothing.
local function expiredLetter(l, now)
    local itemID = tonumber(l.itemID) or nameID(l.name)
    local key = itemID and PL.KeyOf(itemID, suffixFor(itemID, l.link, l.name))
    local map = liveMap()
    local best, bestID, near, nearID
    for id, L in pairs(map) do
        if not L.x and L.k and (L.e or 0) <= now + PL.END_SLACK then
            local same = (key and L.k == key) or (not key and l.name and L.n == l.name)
            if same and (not best or L.e < best.e or (L.e == best.e and id < bestID)) then best, bestID = L, id end
            -- The letter may name the plain item ("Gladius") for a suffixed
            -- listing: the same item, when nothing matches exactly.
            if not same and itemID and L.i == itemID and (not near or L.e < near.e or (L.e == near.e and id < nearID)) then
                near, nearID = L, id
            end
        end
    end
    if not best and near and (key == nil or key == PL.KeyOf(itemID, 0)) then best, bestID = near, nearID end
    if not best then return false end
    map[bestID] = nil
    recordEnd(best.g, best.k, "E", math.max(1, (best.u or 1) - (best.d or 0)), now)
    return true
end

--- The expired-auction letters of a mailbox read (Mail:ReadInbox): {
--- { subject, exp (when it runs out), itemID, link, name, count }, ... }.
--- The inbox is read many times: a letter already handled (same subject,
--- run-out time within LETTER_MATCH - the closest first, so two letters
--- of one item are two) is skipped.
function PL.Letters(letters)
    if not on() or type(letters) ~= "table" then return 0 end
    local now = time()
    local c = A.CharDB()
    local seen = type(c.postLetters) == "table" and c.postLetters or {}
    c.postLetters = seen
    for i = #seen, 1, -1 do
        local s = seen[i]
        if type(s) ~= "table" or (tonumber(s.e) or 0) < now - 3600 then table.remove(seen, i) end
    end
    local cands = {}
    for li, l in ipairs(letters) do
        for si, s in ipairs(seen) do
            if s.s == l.subject then
                local d = math.abs((s.e or 0) - (l.exp or 0))
                if d <= PL.LETTER_MATCH then cands[#cands + 1] = { li = li, si = si, d = d } end
            end
        end
    end
    table.sort(cands, function(a, b)
        if a.d ~= b.d then return a.d < b.d end
        if a.li ~= b.li then return a.li < b.li end
        return a.si < b.si
    end)
    local doneL, doneS = {}, {}
    for _, m in ipairs(cands) do
        if not doneL[m.li] and not doneS[m.si] then
            doneL[m.li], doneS[m.si] = true, true
            seen[m.si].e = letters[m.li].exp   -- follows the letter
        end
    end
    local counted = 0
    for li, l in ipairs(letters) do
        if not doneL[li] and type(l.subject) == "string" then
            seen[#seen + 1] = { s = l.subject, e = l.exp or now }
            if expiredLetter(l, now) then counted = counted + 1 end
        end
    end
    return counted
end

----------------------------------------------------------------- Pruning

--- Forget items untouched for a year (once a week at most) and listings
--- long ended.
function PL.Prune(force)
    local now = time()
    local map = liveMap()
    for id, L in pairs(map) do
        if type(L) ~= "table" or (L.x and (tonumber(L.e) or 0) < now - PL.GONE_KEEP)
            or (not L.x and (tonumber(L.e) or 0) < now - PL.LIVE_KEEP) then
            map[id] = nil
        end
    end
    local h = A.DB().postHist
    if type(h) ~= "table" then return end
    if not force and now - (tonumber(h.pruned) or 0) < 7 * 86400 then return end
    h.pruned = now
    for g, t in pairs(h) do
        if type(t) == "table" then
            for key, s in pairs(t) do
                local lp, ls = tostring(s):match("^%d+;[^;]*;[^;]*;[^;]*;[^;]*;(%d+),(%d+);")
                local touched = math.max(tonumber(lp) or 0, tonumber(ls) or 0)
                if touched < now - PL.KEEP then t[key] = nil end
            end
            if next(t) == nil then h[g] = nil end
        end
    end
end

----------------------------------------------------------------- Showing

local function tries(n) return n == 1 and "1 try" or (n .. " tries") end
PL.Tries = tries

local function money(c) return A.MoneyPlain and A.MoneyPlain(c) or tostring(c) end

--- What the item usually takes lately (the last 3 sales within RECENT):
--- the average tries, or nil.
local function usual(r, now)
    local sum, n = 0, 0
    for i = 1, math.min(3, #r.sales) do
        local s = r.sales[i]
        if now - s.d * 86400 <= PL.RECENT then sum, n = sum + s.t, n + 1 end
    end
    return n > 0 and sum / n or nil
end

--- The Posting line's warning: "Tried 4x since it last sold - vendor or
--- disenchant?", or nil. From recent data, not lifetime: the tries since
--- the last sale against the setting's number - more for an item that
--- lately takes that many to sell anyway (half again its usual over the
--- last sales within 90 days), twice the setting when it sold in the last
--- 7 days (it's selling now) - so one that sells isn't flagged for an old
--- bad stretch. The week's numbers go in the text.
function PL.Warn(itemID, suffix)
    if not on() then return nil end
    local limit = math.floor(tonumber(A.Get("history.warnTries", 4)) or 4)
    if limit <= 0 then return nil end
    local r = PL.Get(itemID, suffix)
    if not r or r.R <= 0 then return nil end
    local u = usual(r, time())
    if u then limit = math.max(limit, math.ceil(u * 1.5)) end
    -- It sold in the last 7 days: it's selling now - twice the tries
    -- before calling it.
    local wp, ws = PL.Week(r, time())
    if ws > 0 then limit = math.max(limit, 2 * limit) end
    if r.R < limit then return nil end
    local week = wp > 0 and (" (sold " .. ws .. " of " .. wp .. " this week)") or ""
    if r.S > 0 then return "Tried " .. r.R .. "x since it last sold" .. week .. " - vendor or disenchant?", r.R end
    return "Tried " .. r.R .. "x and it never sold - vendor or disenchant?", r.R
end

--- The one quiet tooltip line: "Your AH: last sale 4 tries - avg 10 - now
--- 2 tries", or nil for an item never posted.
function PL.Line(itemID, suffix)
    if not on() then return nil end
    local r = PL.Get(itemID, suffix)
    if not r or r.P <= 0 then return nil end
    local bits = {}
    local last = r.sales[1]
    if last then
        bits[#bits + 1] = "last sale " .. tries(last.t)
        if r.S >= 2 then bits[#bits + 1] = "avg " .. math.floor(r.ST / r.S + 0.5) end
        if r.R > 0 then bits[#bits + 1] = "now " .. tries(r.R) end
    else
        bits[#bits + 1] = "no sale yet"
        bits[#bits + 1] = "tried " .. r.T .. "x"
    end
    return "Your AH: " .. table.concat(bits, " \194\183 ")
end

local function bestOf(list)
    local best, n = nil, 0
    for i, v in ipairs(list) do
        if v > n then best, n = i, v end
    end
    return best, n
end

--- The whole history, line by line: { { text, kind } } - kind "title",
--- "body" or "warn". Nil for an item never posted.
function PL.Lines(itemID, suffix)
    if not on() then return nil end
    local r = PL.Get(itemID, suffix)
    if not r or r.P <= 0 then return nil end
    local now = time()
    local out = {}
    local function add(text, kind) out[#out + 1] = { text = text, kind = kind or "body" } end
    add("Your AH history", "title")
    local warn = PL.Warn(itemID, suffix)
    if warn then add(warn, "warn") end
    for i, s in ipairs(r.sales) do
        local text = (i == 1 and "Last sale " or "  before: ") .. dayText(s.d) .. " - " .. tries(s.t)
        if (s.p or 0) > 0 then text = text .. ", " .. money(s.p) .. " each" end
        add(text)
    end
    -- The last 7 days (Equinox 11-23), then the last 3 calendar months
    -- (this one and the two before).
    local wp, ws, we = PL.Week(r, now)
    if wp > 0 or ws > 0 then
        add("Last 7 days: sold " .. ws .. " of " .. wp .. (wp == 1 and " post" or " posts")
            .. (we > 0 and (" \194\183 " .. we .. " expired") or ""))
    end
    local cur, p3, s3, e3 = monthIndex(now), 0, 0, 0
    for _, m in ipairs(r.mo) do
        if m.m > cur - PL.MONTHS and m.m <= cur then p3, s3, e3 = p3 + m.p, s3 + m.s, e3 + m.e end
    end
    if p3 > 0 or s3 > 0 then
        add("Last 3 months: sold " .. s3 .. " of " .. p3 .. (p3 == 1 and " post" or " posts")
            .. (e3 > 0 and (" \194\183 " .. e3 .. " expired") or ""))
    end
    local life = "Lifetime: sold " .. r.S .. " of " .. r.P
    if r.S > 0 then
        life = life .. " (avg " .. tries(math.floor(r.ST / r.S + 0.5)) .. ")"
        if r.SU > 0 and r.SM > 0 then life = life .. " \194\183 avg " .. money(math.floor(r.SM / r.SU + 0.5)) .. " each" end
    end
    add(life)
    if r.E > 0 or r.C > 0 then add("Expired " .. r.E .. " \194\183 cancelled " .. r.C) end
    if r.R > 0 then
        local since = r.RA > 0 and (" (since " .. dayText(math.floor(r.RA / 86400)) .. ")") or ""
        add(r.S > 0 and ("Now: tried " .. r.R .. "x since the last sale" .. since)
            or ("Now: tried " .. r.R .. "x, no sale yet" .. since))
    end
    -- When it sells: only with enough sales to mean something.
    if r.S >= PL.BEST_AFTER then
        local wd, wn = bestOf(r.ws)
        local hb, hn = bestOf(r.hs)
        local bits = {}
        if wd and wn >= 2 then bits[#bits + 1] = DAY_NAMES[wd] end
        if hb and hn >= 2 then bits[#bits + 1] = BLOCK_NAMES[hb] end
        if #bits > 0 then add("Sells most: " .. table.concat(bits, ", ")) end
    end
    return out
end

----------------------------------------------------------------- Hooks

A:On("AUCTION_SOLD", function(info) PL.Sold(info) end)
if A.Sniper and A.Sniper.OnHoodCall then
    A.Sniper.OnHoodCall("CancelAuction", function(auctionID)
        local ok, err = pcall(PL.Cancelled, auctionID)
        if not ok then A.ReportError(err, "posting history") end
    end)
end

local loginFrame = CreateFrame("Frame")
F.RegisterEvents(loginFrame, "PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function()
    local ok, err = pcall(PL.Prune)
    if not ok then A.ReportError(err, "posting history") end
end)
