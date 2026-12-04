--[[---------------------------------------------------------------------------
    ForeverForge Auction - Paid.lua

    "You paid": what you spent on an item, so when you sell it later -
    even after it sat in the bank for weeks - you know what you have in it
    (Krowe, 10-05).

    How each purchase is caught:
      - Auction house: the "Auction won" mail. Its invoice says what you
        paid (GetInboxInvoiceInfo, type "buyer"). Taking the item from that
        mail - by hand, Blizzard's window, or any addon's "open all" (they
        all call TakeInboxItem / AutoLootMailItem) - is the moment we know
        which item it was. Bought in Blizzard's auction window or ours, the
        same.
      - Vendors: BuyMerchantItem (ours, Blizzard's, any addon's).

    Telling items apart: every item in your bags has its own ID (its GUID,
    C_Item.GetItemGUID), and it keeps it in the bank and your bags. So two
    of the same sword, one off the AH and one from a vendor, each remember
    their own price. Things that stack can't: two stacks merge into one
    item and one GUID goes away. For those we keep an average of what you
    paid each.

    Kept account-wide (ForeverForgeAuctionDB.paid), a year at most, with
    which character bought it (2.0): bought on another one, "You paid"
    says so.

    A stack's average is over recent purchases only (2.8.11, Parzival and
    Wohee 11-20: it read too high - a launch-week price stayed in it for
    ever, and a pile bought weeks ago drowned a new price out):
      - holding none of it (bags, bank, reagent bank) when one arrives
        starts a fresh average;
      - an average is forgotten 30 days after its last purchase, and one
        begun more than 30 days ago starts afresh with the next purchase.
    Gear keeps its own price (its GUID) for a year.

    A reminder only: nothing prices, buys or posts by it (the tooltip and
    the Posting line's "this price makes" are its only readers). Forget it
    all, or one item: Auction settings, or /ffah paid clear [item].

    Bought for an alt while nothing sets it aside in your bags (2.0,
    A.SetsAside): the note waits for the purchase to land from its
    "Auction won" mail and is tied to that copy; its tooltip then says
    "Bought for <alt>" until you mail it away (Paid:BoughtFor).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction

local Paid = {}
A.Paid = Paid

local KEEP = 365 * 86400   -- forget purchases older than a year
local MAX_ITEMS = 4000     -- and keep at most this many single items
local WAIT = 20            -- seconds a purchase waits to land in the bags
local LATE = 60            -- never matched with what lands after this long
local STACK_LIFE = 30 * 86400   -- a stack's average: recent purchases only

local function store()
    local db = A.DB()
    db.paid = db.paid or {}
    local p = db.paid
    p.items = p.items or {}     -- [guid] = { e = each, s = "ah"/"vendor", t = time, id = itemID, c = buyer }
    p.stacks = p.stacks or {}   -- [itemID] = { e = average each, n = how many it's over, s, t = last purchase, f = first purchase in it, c = the buyer while only one bought, mixed = true after }
    return p
end

--- Does this item stack? nil while the game hasn't loaded its info.
local function stacks(itemID)
    local maxStack = select(8, F.API.GetItemInfo(itemID))
    if not maxStack then return nil end
    return maxStack > 1
end

local function guidAt(bag, slot)
    if not (ItemLocation and C_Item and C_Item.GetItemGUID) then return nil end
    local ok, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
    if not ok or not loc then return nil end
    local ok2, guid = pcall(C_Item.GetItemGUID, loc)
    return ok2 and guid or nil
end

--- Every GUID of this item in your bags, and how many you carry.
local function inBags(itemID)
    local guids, count = {}, 0
    local C = C_Container
    if not C then return guids, count end
    local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for bag = 0, last do
        for slot = 1, (C.GetContainerNumSlots(bag) or 0) do
            if C.GetContainerItemID(bag, slot) == itemID then
                local info = C.GetContainerItemInfo(bag, slot)
                count = count + (info and info.stackCount or 1)
                local g = guidAt(bag, slot)
                if g then guids[g] = true end
            end
        end
    end
    return guids, count
end
Paid.InBags = inBags

--- How many you hold: bags, bank and reagent bank (what the game counts
--- for this character), never fewer than `bags`.
local function held(itemID, bags)
    local n = bags or 0
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    if fn then
        local ok, c = pcall(fn, itemID, true, false, true)
        if ok and type(c) == "number" and c > n then n = c end
    end
    return n
end

------------------------------------------------------------ Recording

local pending = {}   -- purchases on their way into the bags

-- Who bought it (ForeverForge 2.0, plan AH-23): the character's key, so
-- "You paid" can say "bought on Walord" on your other characters.
local function buyer()
    local ok, key = pcall(F.PlayerKey)
    return ok and type(key) == "string" and key or nil
end

local forArrived   -- (Bought for an alt, below)

local function remember(p, gained, newGuids)
    local db = store()
    local now = time()
    local who = buyer()
    local stack = stacks(p.itemID)
    if stack == false then
        -- One price per new item (normally one: the sword you just took).
        local n = 0
        local got = {}
        for g in pairs(newGuids) do
            if not db.items[g] and n < p.qty then
                db.items[g] = { e = p.each, s = p.src, t = now, id = p.itemID, c = who }
                n = n + 1
                got[#got + 1] = g
            end
        end
        if n > 0 and p.src == "ah" then forArrived(p.itemID, got, n, p.each) end
        return n > 0
    end
    -- Stacks (or not known yet): fold into the average - of recent
    -- purchases only (2.8.11). It starts afresh when you held none of it
    -- before this one arrived, when its last purchase is over 30 days old,
    -- or when it began over 30 days ago: old prices never stay in it.
    if gained <= 0 then return false end
    local s = db.stacks[p.itemID]
    local add = math.min(gained, p.qty)
    local fresh = not (s and s.n and s.n > 0 and s.e)
        or (p.held or 0) <= 0
        or now - (s.t or 0) > STACK_LIFE
        or now - (s.f or s.t or 0) > STACK_LIFE
    if not fresh then
        s.e = math.floor((s.e * s.n + p.each * add) / (s.n + add) + 0.5)
        s.n = s.n + add
        -- The average names a buyer only while one character made every
        -- purchase in it (older ones with no buyer saved count as mixed).
        if s.mixed or s.c ~= who then s.mixed, s.c = true, nil end
        s.f = s.f or s.t or now
    else
        s = { e = p.each, n = add, c = who, f = now }
        db.stacks[p.itemID] = s
    end
    s.s, s.t = p.src, now
    if p.src == "ah" then forArrived(p.itemID, nil, add, p.each) end
    return true
end

-- Oldest first (2.8.11): two of one item taken from the mail together
-- land in order, so the first can start a fresh average and the next one
-- joins it. One that never landed (bags full) is dropped after a minute -
-- it used to wait, and the next of that item to turn up (looted, crafted,
-- hours later) took its price.
local function settle()
    local now = GetTime()
    local keep = {}
    for _, p in ipairs(pending) do
        local done = now - p.at > LATE
        if not done then
            local guids, count = inBags(p.itemID)
            local new = {}
            local any = false
            for g in pairs(guids) do
                if not p.before[g] then new[g] = true any = true end
            end
            local gained = count - p.count
            if stacks(p.itemID) == nil and now - p.at <= WAIT then
                -- Gear or a stack? Not known yet: ask, and look again on the
                -- next bag update (stacks and gear are kept differently).
                if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, p.itemID) end
            elseif (any or gained > 0) and remember(p, gained, new) then
                done = true
            elseif now - p.at > WAIT then
                done = true
            end
        end
        if not done then keep[#keep + 1] = p end
    end
    for i = #pending, 1, -1 do pending[i] = nil end
    for i, p in ipairs(keep) do pending[i] = p end
end

--- Is a purchase of this item at this price still on its way in?
local function waiting(itemID, each)
    local now = GetTime()
    local want = math.floor(each + 0.5)
    for _, p in ipairs(pending) do
        if p.itemID == itemID and math.abs(p.each - want) <= 1 and now - p.at <= WAIT then
            return true
        end
    end
    return false
end

--- A purchase is on its way into the bags: `qty` of `itemID` at `each`
--- copper each, from "ah" or "vendor". Look at the bags as they are now,
--- so what arrives can be told from what was there.
function Paid:Expect(itemID, each, qty, src)
    if type(itemID) ~= "number" or not each or each <= 0 then return end
    local before, count = inBags(itemID)
    -- What you hold before it lands (bags, bank, reagent bank), and what
    -- is still on its way in: none of either starts a fresh average.
    local have = held(itemID, count)
    for _, o in ipairs(pending) do
        if o.itemID == itemID then have = have + (o.qty or 1) end
    end
    pending[#pending + 1] = { itemID = itemID, each = math.floor(each + 0.5), qty = math.max(1, qty or 1),
        src = src, before = before, count = count, held = have, at = GetTime() }
end
Paid.Settle = function() return settle() end   -- (tests)

----------------------------------------------------------------- Mail

-- An "Auction won" mail: what was paid, and for how many.
-- The invoice is for the WHOLE mail, and one mail can hold several stacks
-- (31 Copper Ore came as 20 + 11). Taking one attachment at a time (by
-- hand, or an "open all" addon) used to divide the whole price by just
-- that stack: Krowe paid 1s 15c each and "You paid" said 2s 20c (11-09).
-- So the price for one is worked out from everything the mail held, and
-- remembered for its later attachments (the first ones are gone by then).
-- Taking the same attachment twice (a double click, Blizzard's Open All
-- trying again, a take that failed on full bags) counts it once (2.8.11):
-- it used to count it twice, and the mail's last attachment was then
-- priced as if the whole mail's price was for it alone.
local mailEach = {}   -- [mail key] = { each, left, full, at, taken = { [attachment] = true } }

local function mailKey(index, bid, itemName, seller)
    local okH, _, _, sender, subject = pcall(GetInboxHeaderInfo, index)
    return table.concat({ tostring(okH and sender or ""), tostring(okH and subject or ""),
        tostring(itemName or ""), tostring(seller or ""), tostring(bid) }, "\31")
end

local function fromMail(index, attach)
    if type(index) ~= "number" or not GetInboxInvoiceInfo then return end
    local ok, invoiceType, itemName, seller, bid = pcall(GetInboxInvoiceInfo, index)
    if not ok or invoiceType ~= "buyer" or type(bid) ~= "number" or bid <= 0 then return end
    -- Everything still in the mail, and what is being taken now.
    local items, total = {}, 0
    for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
        local ok2, _, itemID, _, count = pcall(GetInboxItem, index, a)
        if ok2 and type(itemID) == "number" then
            count = count or 1
            total = total + count
            if not attach or a == attach then items[#items + 1] = { itemID, count, a } end
        end
    end
    if total <= 0 or #items == 0 then return end
    local key = mailKey(index, bid, itemName, seller)
    local now = GetTime()
    for k, m in pairs(mailEach) do
        if now - m.at > 600 then mailEach[k] = nil end
    end
    local m = mailEach[key]
    -- All of it counted, and the mail holds as much as it first did: a
    -- new mail just like it (the same item, seller and price), not a
    -- second try at its last attachment.
    if m and m.left <= 0 and total >= m.full then m = nil end
    if not m then
        m = { each = bid / total, left = total, full = total, at = now, taken = {} }
        mailEach[key] = m
    end
    for _, it in ipairs(items) do
        if not m.taken[it[3]] then
            m.taken[it[3]] = true
            m.left = m.left - it[2]
            Paid:Expect(it[1], m.each, it[2], "ah")
        elseif not waiting(it[1], m.each) then
            -- Taken again after the first try didn't land: the same price.
            Paid:Expect(it[1], m.each, it[2], "ah")
        end
    end
end
Paid.FromMail = function(index, attach) return fromMail(index, attach) end   -- (tests)

----------------------------------------------------------------- Shops

local function fromShop(index, quantity)
    if type(index) ~= "number" then return end
    local info = F.Vendor and F.Vendor.ItemInfo and F.Vendor.ItemInfo(index)
    local itemID = info and info.itemID or (GetMerchantItemID and GetMerchantItemID(index))
    if not (info and itemID and info.price and info.price > 0) then return end
    local per = info.stackCount or 1
    Paid:Expect(itemID, info.price / per, quantity or per, "vendor")
end

------------------------------------------------------- Shop prices

-- What shops charge for what they sell, seen whenever a shop is open
-- (for crafting costs: thread, vials and flux come from vendors). Each,
-- the cheapest seen; items bought with tokens or honor aren't kept.
local function shopBook()
    local db = A.DB()
    db.shop = db.shop or {}
    return db.shop
end

local function readShop()
    local V = F.Vendor
    local n = GetMerchantNumItems and GetMerchantNumItems() or 0
    if n <= 0 or not (V and V.ItemInfo) then return end
    local book, now = shopBook(), time()
    for i = 1, n do
        local info = V.ItemInfo(i)
        if info and info.itemID and info.price and info.price > 0 and not info.hasExtendedCost then
            local each = math.floor(info.price / math.max(1, info.stackCount or 1) + 0.5)
            local old = book[info.itemID]
            -- Shops differ a little (reputation discounts): keep the cheapest,
            -- but let a price over a month old be replaced.
            if not old or each <= old.e or now - (old.t or 0) > 30 * 86400 then
                book[info.itemID] = { e = each, t = now }
            end
        end
    end
end

--- What a shop sells one for, or nil when no shop you've visited sells it.
function Paid.ShopPrice(itemID)
    local r = type(itemID) == "number" and shopBook()[itemID]
    return r and r.e or nil
end

------------------------------------------------------------- Reading

--- What you paid for one: { each, avg = true for a stack's average (n =
--- how many it's over, f = its first purchase), src, t = when (a stack:
--- its last purchase), c = the buyer's character key (nil for purchases saved before 2.0;
--- a stack: only while one character made every purchase in it) } or nil. `guid` (from the tooltip or
--- bag slot) picks out that very item; without it only a stack's average
--- can be known.
function Paid:For(itemID, guid)
    local db = store()
    if guid then
        local r = db.items[guid]
        if r then return { each = r.e, src = r.s, t = r.t, c = r.c } end
    end
    if type(itemID) ~= "number" then return nil end
    local s = db.stacks[itemID]
    if s and stacks(itemID) ~= false then
        -- Recent purchases only: an average with nothing bought in 30 days
        -- is forgotten (2.8.11).
        if not s.t or time() - s.t > STACK_LIFE then
            db.stacks[itemID] = nil
            return nil
        end
        return { each = s.e, avg = true, n = s.n, src = s.s, t = s.t, f = s.f, c = s.c }
    end
    return nil
end

--- "bought on Walord" when another of your characters made the purchase
--- (plan AH-23), else nil. Plain text unless `colored` (class color).
--- Only with core's alt-aware features on, and only for an included
--- character of your faction (the rest are never named).
function Paid.BoughtOn(p, colored)
    local c = type(p) == "table" and p.c
    if type(c) ~= "string" then return nil end
    local ok, me = pcall(F.PlayerKey)
    if not ok or c == me then return nil end
    if not (A.AltOn and A.AltOn()) then return nil end
    local X = F.Alts
    if X.IsIncluded then
        local okI, inc = pcall(X.IsIncluded, X, c)
        if not okI or not inc then return nil end
    end
    if X.Get then
        local okG, v = pcall(X.Get, X, c)
        if not okG or type(v) ~= "table" then return nil end
        local mine = UnitFactionGroup and UnitFactionGroup("player")
        if mine and v.faction and v.faction ~= mine then return nil end
    end
    local name
    if F.Alts and F.Alts.Name then
        local okName, n = pcall(F.Alts.Name, F.Alts, c, { plain = not colored })
        if okName and type(n) == "string" then name = n end
    end
    name = name or (c:match("^([^%-]+)") or c)
    return "bought on " .. name
end

--- The same for the item at a bag location (the posting list's lines).
function Paid:ForLocation(loc, itemID)
    local guid
    if loc and C_Item and C_Item.GetItemGUID then
        local ok, g = pcall(C_Item.GetItemGUID, loc)
        if ok then guid = g end
    end
    return self:For(itemID, guid)
end

------------------------------------------------------ Bought for an alt

-- What you bought for an alt ("Shopping for", the sniper's "Upgrades for
-- my alts") while nothing sets it aside in your bags (no ForeverForge
-- Bags with alt groupings: A.SetsAside). Core's purchase note
-- (F.Alts:AddIntent) is only for Bags to take: one nobody takes would
-- wait a week and claim the next copy of that item to arrive. So without
-- a taker Auction keeps its own note, which core and Bags never read:
--   - it waits for the purchase to land from its "Auction won" mail (up
--     to 30 days, as long as that mail waits), then
--   - is tied to that very copy: its GUID (gear), or its item ID for as
--     many as arrived (a stack). Only that copy's tooltip names the alt.
--   - Mailing it away ends it; so does the alt itself holding it.
-- forAlt.wait   = { { id, to, src, at, n, each }, ... } oldest first
-- forAlt.items  = [guid]   = { id, to, src, at }
-- forAlt.stacks = [itemID] = { to, src, at, n }
local FOR_LIFE = 30 * 86400
local FOR_MAX = 200

local function forStore()
    local p = store()
    p.forAlt = p.forAlt or {}
    local f = p.forAlt
    f.wait = f.wait or {}
    f.items = f.items or {}
    f.stacks = f.stacks or {}
    return f
end

--- A purchase for `key` went through and nothing sets it aside: wait for
--- it to arrive. `each`: the price paid for one (optional; picks the
--- right purchase when you bought the same item for several characters).
function Paid.NoteBoughtFor(itemID, key, src, qty, each)
    if type(itemID) ~= "number" or type(key) ~= "string" or key == "" then return false end
    local f = forStore()
    f.wait[#f.wait + 1] = { id = itemID, to = key, src = src, at = time(),
        n = math.max(1, tonumber(qty) or 1), each = tonumber(each) }
    while #f.wait > FOR_MAX do table.remove(f.wait, 1) end
    return true
end

-- The waiting note this arrival is: the same price paid first, else the
-- oldest for that item.
local function pickWait(f, itemID, each)
    local first
    for i, w in ipairs(f.wait) do
        if w.id == itemID then
            if each and w.each and math.abs(w.each - each) <= 1 then return i, w end
            first = first or i
        end
    end
    if first then return first, f.wait[first] end
    return nil
end

--- `n` of `itemID` landed from an "Auction won" mail (Paid's own
--- arrival, remember()): `guids` the new copies (gear), nil for a stack.
forArrived = function(itemID, guids, n, each)
    local f = forStore()
    if #f.wait == 0 then return end
    if guids then
        for _, g in ipairs(guids) do
            local i, w = pickWait(f, itemID, each)
            if not i then break end
            f.items[g] = { id = itemID, to = w.to, src = w.src, at = w.at }
            w.n = (w.n or 1) - 1
            if w.n <= 0 then table.remove(f.wait, i) end
        end
        return
    end
    local left = n or 0
    while left > 0 do
        local i, w = pickWait(f, itemID, each)
        if not i then break end
        local take = math.min(left, w.n or 1)
        local s = f.stacks[itemID]
        if s and s.to ~= w.to then
            -- Bought for two characters, merged into one stack: it can't
            -- be told whose is whose, so the tooltip names no one.
            s.mixed, s.n, s.at = true, (s.n or 0) + take, w.at
        elseif s then
            s.n, s.at = (s.n or 0) + take, w.at
        else
            f.stacks[itemID] = { to = w.to, src = w.src, at = w.at, n = take }
        end
        w.n = (w.n or 1) - take
        if w.n <= 0 then table.remove(f.wait, i) end
        left = left - take
    end
end
Paid.ForArrived = function(itemID, guids, n, each) return forArrived(itemID, guids, n, each) end   -- (tests)

--- Who this very copy was bought for: { to (key), src, at } or nil. Gear
--- by its GUID; a stack only with a GUID too (one you hold: never an
--- auction listing or a chat link). A note for the character you're on
--- is used up (it got there).
function Paid:BoughtFor(itemID, guid)
    if type(guid) ~= "string" then return nil end
    local p = store()
    local f = p.forAlt
    if not f then return nil end
    local e = f.items and f.items[guid]
    local stack = false
    if not e and type(itemID) == "number" and f.stacks then
        e = f.stacks[itemID]
        stack = true
        if e and (e.mixed or (e.n or 0) <= 0) then return nil end
    end
    if not e then return nil end
    if e.at and time() - e.at > FOR_LIFE then
        if stack then f.stacks[itemID] = nil else f.items[guid] = nil end
        return nil
    end
    local to = e.to
    local AS = F.AltStore
    if AS and AS.Resolve then
        local ok, r = pcall(AS.Resolve, to)
        if ok and type(r) == "string" then to = r end
    end
    local okMe, me = pcall(F.PlayerKey)
    if okMe and to == me then
        if stack then f.stacks[itemID] = nil else f.items[guid] = nil end
        return nil
    end
    return { to = to, src = e.src, at = e.at }
end

-- Mailing it away ends its note. A letter's attachments are still in the
-- bags (locked) when SendMail is called and gone once the server says
-- MAIL_SEND_SUCCESS: the copies that left are the ones mailed.
local sending
local function noteSending()
    sending = nil
    local f = store().forAlt
    if not (f and GetSendMailItem) then return end
    local ids
    for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
        local ok, _, itemID, _, count = pcall(GetSendMailItem, i)
        if ok and type(itemID) == "number" then
            local tied = f.stacks[itemID] ~= nil
            if not tied then
                for _, e in pairs(f.items) do
                    if e.id == itemID then tied = true break end
                end
            end
            if tied then
                ids = ids or {}
                local s = ids[itemID] or { n = 0 }
                s.n = s.n + (count or 1)
                ids[itemID] = s
            end
        end
    end
    if not ids then return end
    for itemID, s in pairs(ids) do s.before = inBags(itemID) end
    sending = ids
end

-- The bags may catch up a moment after the server's answer: what left
-- them is looked for a second later.
local function gone(ids)
    local f = store().forAlt
    if not f then return end
    for itemID, s in pairs(ids) do
        local now = inBags(itemID)
        for g in pairs(s.before or {}) do
            local e = f.items[g]
            if not now[g] and e and e.id == itemID then f.items[g] = nil end
        end
    end
end

local function mailSent(wait)
    local ids = sending
    sending = nil
    local f = ids and store().forAlt
    if not f then return end
    for itemID, s in pairs(ids) do
        local st = f.stacks[itemID]
        if st then
            st.n = (st.n or 0) - s.n
            if st.n <= 0 then f.stacks[itemID] = nil end
        end
    end
    if wait and C_Timer and C_Timer.After then
        C_Timer.After(1, function() pcall(gone, ids) end)
    else
        gone(ids)
    end
end
Paid.NoteSending, Paid.MailSent = noteSending, mailSent   -- (tests)

-- Old purchases go: a year, and no more than MAX_ITEMS single items.
local function prune()
    local db = store()
    local cutoff = time() - KEEP
    local list = {}
    for g, r in pairs(db.items) do
        if not r.t or r.t < cutoff then db.items[g] = nil else list[#list + 1] = { g, r.t } end
    end
    if #list > MAX_ITEMS then
        table.sort(list, function(a, b) return a[2] < b[2] end)
        for i = 1, #list - MAX_ITEMS do db.items[list[i][1]] = nil end
    end
    -- A stack's average: 30 days after its last purchase (2.8.11).
    local stackCut = time() - STACK_LIFE
    for id, s in pairs(db.stacks) do
        if not s.t or s.t < stackCut then db.stacks[id] = nil end
    end
    -- Bought for an alt: 30 days (an "Auction won" mail is gone by then).
    local f = db.forAlt
    if f then
        local old = time() - FOR_LIFE
        for i = #(f.wait or {}), 1, -1 do
            if not f.wait[i].at or f.wait[i].at < old then table.remove(f.wait, i) end
        end
        for g, e in pairs(f.items or {}) do
            if not e.at or e.at < old then f.items[g] = nil end
        end
        for id, e in pairs(f.stacks or {}) do
            if not e.at or e.at < old then f.stacks[id] = nil end
        end
    end
end
Paid.Prune = prune

------------------------------------------------------------- Forgetting

--- The item ID meant by `text`: an item link, an ID, or a name (one you
--- have a price for, or one the game knows). nil when none.
function Paid.ItemFrom(text)
    if type(text) ~= "string" then return nil end
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local id = tonumber(text:match("[Ii]tem:(%d+)")) or tonumber(text)
    if id then return id end
    local want = text:lower()
    local db = store()
    local function nameOf(itemID)
        local n = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID))
            or (F.API.GetItemInfo(itemID))
        return type(n) == "string" and n:lower() or nil
    end
    for itemID in pairs(db.stacks) do
        if nameOf(itemID) == want then return itemID end
    end
    for _, r in pairs(db.items) do
        if r.id and nameOf(r.id) == want then return r.id end
    end
    if C_Item and C_Item.GetItemInfoInstant then
        local ok, found = pcall(C_Item.GetItemInfoInstant, text)
        if ok and type(found) == "number" then return found end
    end
    return nil
end

--- How many prices are remembered: single items, stack averages.
function Paid.Count()
    local db = store()
    local items, stackN = 0, 0
    for _ in pairs(db.items) do items = items + 1 end
    for _ in pairs(db.stacks) do stackN = stackN + 1 end
    return items, stackN
end

--- Forget what you paid: for one item (`itemID`), or for everything (nil).
--- Who it was bought for (an alt) is kept. Returns how many prices went.
function Paid.Clear(itemID)
    local db = store()
    local n = 0
    for g, r in pairs(db.items) do
        if not itemID or r.id == itemID then db.items[g] = nil n = n + 1 end
    end
    for id in pairs(db.stacks) do
        if not itemID or id == itemID then db.stacks[id] = nil n = n + 1 end
    end
    for i = #pending, 1, -1 do
        if not itemID or pending[i].itemID == itemID then table.remove(pending, i) end
    end
    return n
end

------------------------------------------------------------------ Hooks

local hooked = false
local function hook()
    if hooked then return end
    hooked = true
    if TakeInboxItem then
        hooksecurefunc("TakeInboxItem", function(index, attach)
            pcall(fromMail, index, attach)
        end)
    end
    if AutoLootMailItem then
        hooksecurefunc("AutoLootMailItem", function(index)
            pcall(fromMail, index, nil)
        end)
    end
    if BuyMerchantItem then
        hooksecurefunc("BuyMerchantItem", function(index, quantity)
            pcall(fromShop, index, quantity)
        end)
    end
    if SendMail then
        hooksecurefunc("SendMail", function() pcall(noteSending) end)
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("MERCHANT_SHOW")
ev:RegisterEvent("MERCHANT_UPDATE")
ev:RegisterEvent("MAIL_SEND_SUCCESS")
ev:RegisterEvent("MAIL_FAILED")
ev:SetScript("OnEvent", function(_, event)
    if event == "MAIL_SEND_SUCCESS" then
        pcall(mailSent, true)
    elseif event == "MAIL_FAILED" then
        sending = nil
    elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
        -- A moment later: the item list fills in after the event.
        C_Timer.After(0.5, function() pcall(readShop) end)
    elseif event == "PLAYER_LOGIN" then
        hook()
        pcall(prune)
    elseif #pending > 0 then
        settle()
    end
end)
-- Loaded after login (a /reload loads everything before it, so this is
-- only for a late load).
if IsLoggedIn and IsLoggedIn() then hook() end
