--[[---------------------------------------------------------------------------
    ForeverForge Auction - Mail.lua

    Gold waiting in the mailbox, and gold on its way from auctions that have
    sold, for this character and the alts you choose.

    Where the numbers come from:
      - A sale fires AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION with the
        auction's ID, wherever you are. The price comes from the list of your
        auctions this module keeps each time the auction house is open, less
        the 5% house cut: an estimate, marked "~". A listing made since
        that list was read is in it too: every post is noted as it goes
        out, whoever posts it, and paired with the auction the house makes
        for it (Mail.NotePost / Mail.Created - zen__zo 11-15).
      - At a mailbox the numbers become exact: every mail's money, and the
        auction house's "Sale Pending" invoices, which carry the sale price,
        the deposit returned, the cut, and when the money arrives.
      - Each time the auction house hands over your list of auctions (My
        auctions, or opening the auction house), its SOLD rows settle the
        sales on their way (Mail:Reconcile): how many sold, the whole sale
        less the cut, and when the money arrives (the row's own countdown).
        A notice and a SOLD row for the same sale are one sale. A sale the
        notice couldn't price ("?") gets its price there; a sale whose notice
        was missed is added. Parzival 11-15: the two biggest sales showed
        "?", the times were off by minutes, and no quantities.
      - Money you take out of the mailbox is gone from the next read, so the
        totals reset themselves.
    Everything here runs on one clock, time(): My auctions shows the same
    arrival time (the SOLD row's mailAt, set here).
    The mailbox can only be read while you stand at one, so "in the mailbox"
    means what was there at your last visit, plus sales whose hour has
    passed since.

    Each character's record is kept account-wide (under its full name, for
    display only) so an alt's column can be shown from any character.

    Each read also counts the letters by kind (Mail.Group: expired or
    cancelled auctions, won, from your own characters, other) with the
    soonest to go, for the panel's expanded view (Mail:Groups).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local AH = C_AuctionHouse

local Mail = {}
A.Mail = Mail

local DELAY = 3600          -- a sale's money arrives an hour after it
local CUT = 0.05            -- the auction house's share of a sale
local SOLD_NOTE = (Enum and Enum.AuctionHouseNotification and Enum.AuctionHouseNotification.AuctionSold) or 4
-- A sale notice and a SOLD row whose money arrives this close together can
-- be the same sale (the list can show it a few seconds before the notice).
local MATCH = 600

Mail.DELAY, Mail.CUT = DELAY, CUT

--- What a sale brings after the auction house's cut (the deposit you get
--- back comes on top, and only the mailbox's invoice knows it).
function Mail.Net(total)
    total = tonumber(total)
    if not total then return nil end
    return math.floor(total * (1 - CUT) + 0.5)
end

----------------------------------------------------------------- Records

local function root()
    local db = A.DB()
    db.mail = db.mail or {}
    return db.mail
end

--- This character's key, or nil before the name is known.
function Mail.MyKey()
    local key = F.PlayerKey()
    if key:match("^Unknown%-") then return nil end
    return key
end

--- A character's record: { name, mailbox = {...}, seenAt, pending = {...} }.
function Mail:Record(key)
    key = key or self.MyKey()
    if not key then return nil end
    local r = root()[key]
    if type(r) ~= "table" then
        r = { mailbox = {}, pending = {} }
        root()[key] = r
    end
    r.name = r.name or (key:match("^(.-)%-[^%-]*$") or key)
    r.mailbox = r.mailbox or {}
    r.pending = r.pending or {}
    return r
end

--- Every character with a record, current one first, then by name.
function Mail:Characters()
    local mine = self.MyKey()
    local out = {}
    for key, r in pairs(root()) do
        if type(r) == "table" then out[#out + 1] = { key = key, name = r.name or key } end
    end
    table.sort(out, function(a, b)
        if a.key == mine then return true end
        if b.key == mine then return false end
        return a.name < b.name
    end)
    return out
end

--- Alts ticked for their own column (account-wide choice).
function Mail:ShownAlts()
    local db = A.DB()
    db.mailAlts = db.mailAlts or {}
    return db.mailAlts
end

function Mail:SetAltShown(key, on)
    self:ShownAlts()[key] = on and true or nil
    A:Fire("MAIL_CHANGED")
end

function Mail:Forget(key)
    root()[key] = nil
    self:ShownAlts()[key] = nil
    A:Fire("MAIL_CHANGED")
end

----------------------------------------------------------------- Totals

--- Split a record into mailbox and on-the-way totals and lines, with the
--- clock applied: a sale whose hour has passed counts as in the mailbox.
function Mail:Summary(key)
    local r = self:Record(key)
    local now = time()
    local s = { mailbox = 0, coming = 0, mailLines = {}, comingLines = {}, estimated = false, nextIn = nil }
    if not r then return s end
    for _, m in ipairs(r.mailbox) do
        s.mailbox = s.mailbox + (m.amount or 0)
        s.mailLines[#s.mailLines + 1] = { text = m.text, amount = m.amount }
    end
    for _, p in ipairs(r.pending) do
        local left = (p.eta or 0) - now
        local line = { text = p.item or "Auction sale", qty = tonumber(p.qty), amount = p.amount,
            estimate = p.estimate, left = left }
        if left <= 0 then
            s.mailbox = s.mailbox + (p.amount or 0)
            line.arrived = true
            s.mailLines[#s.mailLines + 1] = line
        else
            s.coming = s.coming + (p.amount or 0)
            s.comingLines[#s.comingLines + 1] = line
            if not s.nextIn or left < s.nextIn then s.nextIn = left end
        end
        if p.estimate or not p.amount then s.estimated = true end
    end
    table.sort(s.comingLines, function(a, b) return a.left < b.left end)
    s.seenAt = r.seenAt
    return s
end

--- A sale line's name with how many sold: "Wool Cloth x98" (the name alone
--- when the count isn't known).
function Mail.LineText(l)
    local text = l.text or "Auction sale"
    if l.qty and l.qty > 0 then text = text .. " x" .. l.qty end
    return text
end

--- The same line in two parts for the panel (Parzival 11-17): the item's
--- name (cut with "..." when long) and how many ("x98", or "") - shown
--- whole beside the time.
function Mail.LineParts(l)
    local qty = (l.qty and l.qty > 0) and ("x" .. l.qty) or ""
    return l.text or "Auction sale", qty
end

--- How old a character's mailbox read is, for the panel and settings:
--- "read 3d ago" (red when core calls it stale), nil when never read or
--- the core has no age helpers (older core). Live while you stand at the
--- mailbox (nil for you then).
function Mail:ReadAge(key)
    local r = self:Record(key)
    local t = r and tonumber(r.seenAt)
    local X = F.Alts
    if not (t and X and X.Ago and X.AgeColor) then return nil end
    if key == self.MyKey() and self.atMailbox then return nil end
    local ok, ago = pcall(X.Ago, X, t, true)
    if not ok or type(ago) ~= "string" then return nil end
    local ok2, _, _, _, hex = pcall(X.AgeColor, X, t)
    local text = ago == "now" and "read just now" or ("read " .. ago .. " ago")
    return ((ok2 and type(hex) == "string") and hex or "") .. text .. ((ok2 and hex) and "|r" or "")
end

--- What else is in a character's mailbox, from the core's read of it
--- (items, letters, expiry, sent mail not seen yet): one line, or nil.
--- Nil with an older core, with Alt-aware features off, or for you while
--- you stand at the mailbox (the letters are right there).
function Mail:Contents(key)
    local AM = F.AltMail
    if not (AM and AM.Summary) then return nil end
    if key == self.MyKey() and self.atMailbox then return nil end
    -- Tinted: what expires soon amber (under 3 days) or red (under 1).
    local ok, text = pcall(AM.Summary, AM, key, { color = true })
    if ok and type(text) == "string" and text ~= "" then return text end
    return nil
end

--- At the mailbox: what your alts mailed you, from the core's read of it
--- ("From your alts: 22 items in 3 letters"), or nil.
function Mail:FromAlts()
    local AM = F.AltMail
    local last = AM and type(AM.last) == "table" and AM.last
    if not (last and self.atMailbox) then return nil end
    local n, items = tonumber(last.fromAlts) or 0, tonumber(last.fromAltsItems) or 0
    if n <= 0 then return nil end
    local text = "From your alts: "
    if items > 0 then text = text .. items .. (items == 1 and " item in " or " items in ") end
    return text .. n .. (n == 1 and " letter" or " letters")
end

--- The letters at a character's last mailbox visit, by kind: { { key,
--- label, n, items, exp (the soonest to go, nil when unknown) }, ... } in
--- Mail.GROUPS order, only kinds it had. Empty before 2.0 read it.
function Mail:Groups(key)
    local r = self:Record(key)
    local out = {}
    local g = r and type(r.groups) == "table" and r.groups
    if not g then return out end
    for _, def in ipairs(Mail.GROUPS) do
        local e = g[def[1]]
        if type(e) == "table" and (tonumber(e.n) or 0) > 0 then
            out[#out + 1] = { key = def[1], label = def[2], n = e.n, items = tonumber(e.items) or 0, exp = tonumber(e.exp) }
        end
    end
    return out
end

function Mail:HasAnything(key)
    local r = self:Record(key)
    return r and (#r.mailbox > 0 or #r.pending > 0) or false
end

------------------------------------------------------------ Sale tracking

-- What each of your auctions is listed at, kept from the last time the
-- auction house showed your list, so a sale can be priced later from
-- anywhere.
local function priceCache()
    local c = A.CharDB()
    c.ownedPrices = c.ownedPrices or {}
    return c.ownedPrices
end

-- A sale notice that doesn't say how many sold counts the rest of the
-- stack (Mail notice below). If part of it is still listed the next time
-- your auctions are read, that guess was too high: it comes down to what
-- the list shows sold since (user_rvvrm89477ic347v on CurseForge, 10-07:
-- 25g shown, about 13g in the mail). Only ever down, and only when the
-- list shows some sold - a list that hasn't caught up changes nothing.
local function recount(id, before, still)
    local r = Mail:Record()
    if not r or not before.qty or not before.at then return end
    local soldSince = before.qty - still
    if soldSince < 1 then return end
    local told, guesses = 0, {}
    for _, p in ipairs(r.pending) do
        if p.auctionID == id and p.estimate and (p.soldAt or 0) >= before.at then
            if p.guessQty then guesses[#guesses + 1] = p else told = told + (p.qty or 0) end
        end
    end
    local left = math.max(0, soldSince - told)
    local changed = false
    for _, p in ipairs(guesses) do
        local q = math.min(p.guessQty, left)
        left = left - q
        if q < p.guessQty then
            p.guessQty, p.qty = q, q
            p.amount = math.floor(before.unit * q * (1 - CUT) + 0.5)
            changed = true
        end
    end
    for i = #r.pending, 1, -1 do
        if r.pending[i].guessQty == 0 then table.remove(r.pending, i) end
    end
    if changed then A:Fire("MAIL_CHANGED") end
end
Mail.Recount = recount

A:On("OWNED_CHANGED", function()
    local cache = priceCache()
    local seen = {}
    for _, a in ipairs(A.Owned.list or {}) do
        if not a.sold and a.unit then
            local info = A.KeyInfo(a.key)
            local before = cache[a.auctionID]
            local still = a.quantity or 1
            if before and before.qty and still < before.qty then pcall(recount, a.auctionID, before, still) end
            -- The item and its link too: the sale notice doesn't always
            -- carry a link (ibelox 11-10: the SOLD list showed "?").
            local link = type(a.link) == "string" and a.link or nil
            cache[a.auctionID] = { unit = a.unit, qty = still, at = time(),
                item = info and info.name or nil, commodity = a.commodity,
                itemID = (type(a.key) == "table" and tonumber(a.key.itemID)) or nil, link = link }
        end
        seen[a.auctionID] = true
    end
    -- Forget listings that are gone (sold, cancelled, expired) once they
    -- have been recorded or can no longer be. One that just went up
    -- (Mail.Created) may not be in a list read a moment later: kept a while.
    local t = time()
    for id, e in pairs(cache) do
        if not seen[id] and not e.keep and not (e.posted and t - e.posted < Mail.FRESH_KEEP) then cache[id] = nil end
    end
end)

----------------------------------------------- New listings, as they go up

-- zen__zo 11-15: "most auctions I make, through the Blizzard UI or
-- ForeverForge, end up with a ? in Post Again". A sale was priced and
-- named only from the list of your auctions as of its last read - anything
-- posted since (and under-market posts sell fast) wasn't in it, and the
-- sale notice often has no item link. Now every post is noted as it goes
-- out (ours, Blizzard's window, another addon's: they all call
-- C_AuctionHouse.PostItem / PostCommodity - one hook, Sniper.OnHoodCall),
-- and the auction house's AUCTION_HOUSE_AUCTION_CREATED (the new auction's
-- ID) takes the oldest post waiting: that listing goes in the price list
-- at once, saved with it, so a sale after a /reload is known too.
Mail.POST_LIFE = 10      -- seconds a post waits for its "created" (they come in about a second)
Mail.POST_STALE = 3      -- a post this old with no answer when the next goes out was refused
Mail.FRESH_KEEP = 600    -- a new listing stays priced this long even if a read of your auctions misses it
Mail.posting = {}        -- posts out, oldest first: { itemID, link, item, unit, qty, commodity, auctions, at }

local function itemAt(loc)
    local link, id, name
    local I = C_Item
    if loc and I then
        if I.GetItemLink then
            local ok, l = pcall(I.GetItemLink, loc)
            if ok and type(l) == "string" and l ~= "" then link = l end
        end
        if I.GetItemID then
            local ok, i = pcall(I.GetItemID, loc)
            if ok then id = tonumber(i) end
        end
        if I.GetItemName then
            local ok, n = pcall(I.GetItemName, loc)
            if ok and type(n) == "string" and n ~= "" then name = n end
        end
    end
    if link then
        id = id or tonumber(link:match("|Hitem:(%d+)"))
        name = name or link:match("%[(.-)%]")
    end
    -- Our own post knows its line (Post.busy is set just before the call).
    local b = A.Post and A.Post.busy
    local e = b and b.entry
    if e and GetTime() - (b.at or 0) < 2 and (not id or id == e.itemID) then
        id = id or tonumber(e.itemID)
        link = link or (type(e.link) == "string" and e.link or nil)
        if not name and type(e.name) == "string" and e.name ~= "" and e.name ~= "?" then name = e.name end
    end
    if id and not name then
        local ok, n = pcall(C_Item and C_Item.GetItemNameByID or GetItemInfo, id)
        if ok and type(n) == "string" and n ~= "" then name = n end
    end
    return link, id, name
end

local function prune(t, stale)
    for i = #Mail.posting, 1, -1 do
        local p = Mail.posting[i]
        local age = t - (p.at or t)
        if age > Mail.POST_LIFE or (stale and not p.created and age > Mail.POST_STALE) or (stale and p.created) then
            table.remove(Mail.posting, i)
        end
    end
end

--- A post went out (the hook on C_AuctionHouse's post calls, any window):
--- PostItem(item, duration, quantity, bid, buyout) - `quantity` copies,
--- each its own auction at `buyout` (as Post.lua posts them) - or
--- PostCommodity(item, duration, quantity, unitPrice) - one auction.
--- A Confirm call is the same post the server asked about, not a second.
function Mail.NotePost(fn, loc, dur, quantity, a4, a5)
    local commodity = fn == "PostCommodity" or fn == "ConfirmPostCommodity"
    local unit = tonumber(commodity and a4 or a5)
    quantity = math.max(1, math.floor(tonumber(quantity) or 1))
    local link, id, name = itemAt(loc)
    if not (id or name) then return end
    local t = GetTime()
    local confirm = type(fn) == "string" and fn:find("^Confirm") ~= nil
    -- A new post: one before it still unanswered after POST_STALE s was
    -- refused, and one already answered has had its auctions (a multi-copy
    -- post that got fewer "created" than copies).
    prune(t, not confirm)
    if confirm then
        for i = #Mail.posting, 1, -1 do
            local p = Mail.posting[i]
            if not p.created and p.itemID == id and p.commodity == commodity then
                p.at, p.unit = t, unit or p.unit
                return
            end
        end
    end
    local p = {
        itemID = id, link = link, item = name, unit = unit, commodity = commodity,
        qty = commodity and quantity or 1, auctions = commodity and 1 or quantity, at = t,
    }
    Mail.posting[#Mail.posting + 1] = p
    -- Posting history (Equinox 11-23): its item + suffix and how long it runs.
    local PL = A.PostLog
    if PL and PL.NotePost then
        local ok, err = pcall(PL.NotePost, p, loc, dur)
        if not ok then A.ReportError(err, "posting history") end
    end
end

--- The auction house made the auction (AUCTION_HOUSE_AUCTION_CREATED): it
--- is the oldest post waiting. Into the price list at once - unless a read
--- of your auctions has it already.
function Mail.Created(auctionID)
    local t = GetTime()
    prune(t)
    local p = Mail.posting[1]
    if not p then return false end
    p.created = true
    p.auctions = (p.auctions or 1) - 1
    if p.auctions <= 0 then table.remove(Mail.posting, 1) end
    auctionID = tonumber(auctionID)
    -- Posting history (Equinox 11-23): every auction made, once.
    local PL = A.PostLog
    if PL and PL.Created then
        local ok, err = pcall(PL.Created, p, auctionID)
        if not ok then A.ReportError(err, "posting history") end
    end
    if not auctionID then return false end
    local cache = priceCache()
    if cache[auctionID] then return false end
    local now = time()
    cache[auctionID] = { unit = p.unit, qty = p.qty, at = now, posted = now, item = p.item,
        commodity = p.commodity, itemID = p.itemID, link = p.link }
    return true
end

--- A post refused: it will never be made. AUCTION_HOUSE_POST_ERROR is
--- always a post's; AUCTION_HOUSE_SHOW_ERROR may be a purchase's - only
--- taken as the post's when nothing else went out after it.
local function postRefused(sure)
    local t = GetTime()
    for i, p in ipairs(Mail.posting) do
        if not p.created then
            if sure or ((t - (p.at or 0)) < 5 and (Mail.otherAt or 0) < (p.at or 0)) then table.remove(Mail.posting, i) end
            return
        end
    end
end

if A.Sniper and A.Sniper.OnHoodCall then
    for _, fn in ipairs({ "PostItem", "PostCommodity", "ConfirmPostItem", "ConfirmPostCommodity" }) do
        A.Sniper.OnHoodCall(fn, function(...) Mail.NotePost(fn, ...) end)
    end
    -- What else went out (a SHOW_ERROR may be about it instead).
    for _, fn in ipairs({ "PlaceBid", "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase", "CancelAuction" }) do
        A.Sniper.OnHoodCall(fn, function() Mail.otherAt = GetTime() end)
    end
end
A:On("AUCTION_HOUSE_AUCTION_CREATED", function(auctionID) Mail.Created(auctionID) end)
A:On("AUCTION_HOUSE_POST_ERROR", function() postRefused(true) end)
A:On("AUCTION_HOUSE_SHOW_ERROR", function() postRefused(false) end)

-- Refresh the price list whenever the auction house opens, so sales made
-- later are priced even if My auctions was never looked at.
A:On("OPENED", function()
    C_Timer.After(1.5, function() if A.IsOpen() and A.Owned then A.Owned:Query() end end)
end)

local function itemFromText(text)
    if type(text) ~= "string" then return nil end
    -- "A buyer has been found for your auction of |cff..|Hitem..|h[Linen Cloth]|h|r."
    local name = text:match("%[(.-)%]")
    if name then return name end
    -- Plain text: "... your auction of Linen Cloth." (or " x5").
    name = text:match("[Aa]uction of (.-)%.?%s*$")
    if name then
        name = name:gsub("%s*[xX]%s*%d+$", ""):gsub("%s*%(%d+%)$", "")
        if name ~= "" then return name end
    end
    return nil
end
Mail.ItemFromText = itemFromText

--- An item's ID from its name, when the game knows it.
local function idFromName(name)
    if type(name) ~= "string" or name == "" then return nil end
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get then return nil end
    local ok, id = pcall(get, name)
    return ok and tonumber(id) or nil
end

--- How many sold, when the notice says ("[Soul Dust] x5", "(5)"); nil
--- when it doesn't.
local function soldQty(text)
    if type(text) ~= "string" then return nil end
    local after = text:match(".*%](.*)$") or text
    local n = after:match("[xX]%s*(%d+)") or after:match("%((%d+)%)")
    n = tonumber(n)
    if n and n > 0 then return n end
    return nil
end
Mail.SoldQty = soldQty

--- Whether a pending sale is of this item: true / false, or nil when one
--- side doesn't know its item (a "?" line).
local function sameItem(p, itemID, name)
    if p.itemID and itemID then return p.itemID == itemID end
    if p.item and name then return p.item == name end
    return nil
end

-- A pending line from a mailbox invoice (exact: its money, deposit back
-- and all). Older saves didn't mark them: exact, and never a notice's.
local function isInvoice(p)
    return p.invoice or (p.estimate == false and not p.ownedID and not p.auctionID)
end

local noteFrame = CreateFrame("Frame")
F.RegisterEvents(noteFrame, "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION")
noteFrame:SetScript("OnEvent", function(_, _, note, text, auctionID)
    if note ~= SOLD_NOTE then return end
    local r = Mail:Record()
    if not r then return end
    local cached = auctionID and priceCache()[auctionID]
    -- Not by its auction (a stack that sold in part may come under another
    -- ID): a listing of the same item that still has some left - a
    -- stackable's, or the only one of that item - the newest first.
    if not cached then
        local tLink = type(text) == "string" and text:match("|Hitem:(%d+)")
        local tName = itemFromText(text)
        local tID = tonumber(tLink) or idFromName(tName)
        if tID or tName then
            local best, n = nil, 0
            for _, e in pairs(priceCache()) do
                local same = (tID and e.itemID and e.itemID == tID) or (not (tID and e.itemID) and tName and e.item == tName)
                if same and e.unit and (e.left or e.qty or 1) > 0 then
                    n = n + 1
                    if not best or (e.commodity and not best.commodity)
                        or (e.commodity == best.commodity and (e.at or 0) > (best.at or 0)) then best = e end
                end
            end
            if best and (best.commodity or n == 1) then cached = best end
        end
    end
    local amount, qty, guessQty
    if cached then
        -- A stack can sell a few at a time, one notice per buyer, all with
        -- the same auction. Each notice counts what it says sold, never
        -- more than is left of the listing; when it doesn't say, the rest
        -- of the listing is counted once and later notices add nothing.
        -- (andygoyap on CurseForge, 10-04: every notice counted the whole
        -- stack - 28g "coming" for 3g 71s of shards and dust.) The mailbox
        -- read makes it exact.
        local left = cached.left or cached.qty or 1
        local said = soldQty(text)
        local n = math.min(said or left, left)
        cached.left = left - n
        if n <= 0 then
            A:Fire("MAIL_CHANGED")
            return
        end
        amount = math.floor(cached.unit * n * (1 - CUT) + 0.5)
        qty = n
        -- No count in the notice: a guess the next auction list can lower.
        if not said and n > 1 then guessQty = n end
    end
    -- The item: the notice's link, else the listing's own (kept above),
    -- else found by its name - for the SOLD list's icon and POST AGAIN, and
    -- to tell this sale from others when the auction list is read.
    local link = type(text) == "string" and text:match("(|c%x+|Hitem:.-|h.-|h|r)") or (cached and cached.link) or nil
    local name = (cached and cached.item) or itemFromText(text)
    local itemID = link and tonumber(link:match("|Hitem:(%d+)")) or (cached and cached.itemID) or idFromName(name)
    local now = time()
    -- The auction list already showed this sale as SOLD (it can be there a
    -- few seconds before the notice): it is counted once, from the list.
    local known = false
    for _, p in ipairs(r.pending) do
        if p.fromList and not p.noticed and math.abs((p.eta or 0) - (now + DELAY)) <= MATCH
            and sameItem(p, itemID, name) ~= false then
            p.noticed = true
            known = true
            break
        end
    end
    if not known then
        r.pending[#r.pending + 1] = {
            auctionID = auctionID, item = name, itemID = itemID,
            amount = amount, qty = qty, guessQty = guessQty, estimate = true, soldAt = now, eta = now + DELAY,
        }
    end
    A:Fire("MAIL_CHANGED")
    -- The SOLD list (UI/SoldView.lua, ROOKIE 10-16): one line per sale,
    -- with the item's link and the price it sold at.
    -- (qtyGuess: the count wasn't known - your auctions' SOLD row gives it,
    -- Mail:Reconcile.)
    local said = qty or soldQty(text)
    A:Fire("AUCTION_SOLD", {
        auctionID = auctionID, name = name, link = link,
        itemID = itemID,
        qty = said or 1, qtyGuess = (not said or guessQty) and true or nil, unit = cached and cached.unit or nil,
        commodity = cached and cached.commodity or nil, at = time(),
    })
end)

-- The SOLD list (UI/SoldView.lua - POST AGAIN) learns from the same SOLD
-- rows (zen__zo 11-15: "Which item this was isn't known"): each row fills
-- one line - the one for the same auction (its notice's, via its Mail gold
-- line, or the row's own), else the nearest "?" line in time (an item it
-- doesn't name otherwise; the same count unless the line's was a guess).
-- The line gets the item, its link and name, the price each and the count
-- when they were missing, and remembers its row (ownedID): one row, one
-- line, never twice, and nothing is ever added. True when a line changed.
local function fillSold(sales)
    local SV = A.SoldView
    if not (SV and SV.List) or #sales == 0 then return false end
    local list = SV.List()
    if #list == 0 then return false end
    local taken = {}
    for _, x in ipairs(list) do
        if type(x) == "table" and x.ownedID then taken[x.ownedID] = true end
    end
    local cands = {}
    for si, s in ipairs(sales) do
        local rowID = s.a.auctionID
        if not taken[rowID] then
            local noticeID = s.p and s.p.auctionID
            for xi, x in ipairs(list) do
                if type(x) == "table" and not x.ownedID then
                    local score
                    if x.auctionID and (x.auctionID == noticeID or x.auctionID == rowID) then
                        score = -1
                    elseif s.eta and tonumber(x.at) then
                        if SV.Resolve then pcall(SV.Resolve, x) end
                        local nameOK = not (x.name and s.item) or x.name == s.item
                        local qtyOK = x.qtyGuess or not x.qty or x.qty == s.qty
                        local d = math.abs(tonumber(x.at) - (s.eta - DELAY))
                        if not x.itemID and nameOK and qtyOK and d <= (s.exact and MATCH or DELAY) then
                            score = d + ((x.qty == s.qty) and 0 or DELAY)
                        end
                    end
                    if score then cands[#cands + 1] = { s = s, x = x, score = score, si = si, xi = xi } end
                end
            end
        end
    end
    table.sort(cands, function(m, n)
        if m.score ~= n.score then return m.score < n.score end
        if m.si ~= n.si then return m.si < n.si end
        return m.xi < n.xi
    end)
    local changed, usedS, usedX = false, {}, {}
    local function put(x, k, v)
        if v ~= nil and x[k] ~= v then
            x[k] = v
            changed = true
        end
    end
    for _, m in ipairs(cands) do
        local s, x = m.s, m.x
        if not usedS[s] and not usedX[x] then
            usedS[s], usedX[x] = true, true
            local a = s.a
            put(x, "ownedID", a.auctionID)
            if not x.itemID then put(x, "itemID", s.itemID) end
            if not x.link and type(a.link) == "string" then put(x, "link", a.link) end
            if (not x.name or x.name == "?") and s.item then put(x, "name", s.item) end
            if not x.unit then
                local u = tonumber(a.unit) or (s.total and s.qty and s.qty > 0 and s.total / s.qty) or nil
                if u then put(x, "unit", math.floor(u + 0.5)) end
            end
            if (x.qtyGuess or not x.qty) and s.qty then
                put(x, "qty", s.qty)
                put(x, "qtyGuess", false)
            end
            if x.commodity == nil and a.commodity ~= nil then put(x, "commodity", a.commodity and true or false) end
        end
    end
    return changed
end
Mail.FillSold = fillSold   -- (tests)

--- The SOLD rows of your auction list settle the sales on their way.
--- Called by My auctions (Owned:Rebuild) each time the auction house hands
--- the list over; `full`: the whole list, so a sale gone from it has been
--- mailed. Each SOLD row is one sale, matched to one pending line: the one
--- it matched before, else the closest in arrival time for the same item
--- (a "?" line too). The line takes the row's count, its sale less the cut
--- and, when the row says, its arrival time; a row no line answers is
--- added (its notice was missed). A mailbox invoice keeps its exact money.
--- The row gets the line's arrival time and money back (a.mailAt, a.net,
--- a.netExact), so My auctions shows the same. The SOLD list's lines that
--- didn't know their item get it too (fillSold above; SOLD_CHANGED). True
--- when anything changed.
function Mail:Reconcile(list, full)
    local r = self:Record()
    if not r or type(list) ~= "table" then return false end
    local now = time()
    local changed = false
    local function set(p, k, v)
        if p[k] ~= v then
            p[k] = v
            changed = true
        end
    end
    -- Posting history (Equinox 11-23): a sale its notice missed.
    local PL = A.PostLog
    if PL and PL.SoldRows then
        local ok, err = pcall(PL.SoldRows, list)
        if not ok then A.ReportError(err, "posting history") end
    end
    local sales, byOwned = {}, {}
    for _, a in ipairs(list) do
        if type(a) == "table" and a.sold and a.auctionID then
            local info = type(a.key) == "table" and A.KeyInfo(a.key) or nil
            local name = (info and info.name) or (type(a.link) == "string" and a.link:match("%[(.-)%]")) or nil
            local s = { a = a, item = name, itemID = type(a.key) == "table" and tonumber(a.key.itemID) or nil,
                qty = tonumber(a.quantity), total = tonumber(a.total), eta = tonumber(a.mailAt), exact = a.mailExact }
            s.net = Mail.Net(s.total)
            sales[#sales + 1] = s
            -- Several SOLD rows can share one auction ID: every part sale of
            -- one stackable listing keeps the listing's ID (Parzival 11-15:
            -- one ID per row made each read add the other rows again -
            -- hundreds of "Wool Cloth x25" lines).
            byOwned[a.auctionID] = byOwned[a.auctionID] or {}
            table.insert(byOwned[a.auctionID], s)
        end
    end

    local claimed = {}
    -- Lines matched on an earlier read: still the same sale. One row per
    -- line: the same count and money first.
    for _, p in ipairs(r.pending) do
        local rows = p.ownedID and byOwned[p.ownedID]
        if rows then
            local pick
            for _, s in ipairs(rows) do
                if not s.p and s.qty == tonumber(p.qty) and s.total == tonumber(p.total) then pick = s break end
            end
            if not pick then
                for _, s in ipairs(rows) do
                    if not s.p then pick = s break end
                end
            end
            if pick then
                pick.p = p
                claimed[p] = true
            end
        end
    end
    -- The rest, best pairs first: the same item before a "?" line, the
    -- same count next, then the closest arrival time. Without the row's own
    -- countdown its time is only when it was first seen sold (up to an
    -- hour late), so it may be that far off.
    local cands = {}
    for si, s in ipairs(sales) do
        if not s.p and s.eta then
            local window = s.exact and MATCH or DELAY
            for pi, p in ipairs(r.pending) do
                if not claimed[p] and not p.ownedID then
                    local same = sameItem(p, s.itemID, s.item)
                    local d = math.abs((tonumber(p.eta) or 0) - s.eta)
                    if p.auctionID and p.auctionID == s.a.auctionID then same, d = true, 0 end
                    if same ~= false and d <= window then
                        local score = d + (same and 0 or 4 * DELAY) + ((p.qty and p.qty == s.qty) and 0 or 2 * DELAY)
                        cands[#cands + 1] = { s = s, p = p, score = score, si = si, pi = pi }
                    end
                end
            end
        end
    end
    table.sort(cands, function(x, y)
        if x.score ~= y.score then return x.score < y.score end
        if x.si ~= y.si then return x.si < y.si end
        return x.pi < y.pi
    end)
    for _, m in ipairs(cands) do
        if not m.s.p and not claimed[m.p] then
            m.s.p = m.p
            claimed[m.p] = true
        end
    end

    for _, s in ipairs(sales) do
        local p, a = s.p, s.a
        if p then
            local inv = isInvoice(p)
            if inv then set(p, "invoice", true) end
            -- A notice's line is answered: a later notice is a new sale.
            if not inv and not p.fromList then set(p, "noticed", true) end
            set(p, "ownedID", a.auctionID)
            if s.itemID then set(p, "itemID", s.itemID) end
            if s.item and not p.item then set(p, "item", s.item) end
            if s.qty then set(p, "qty", s.qty) end
            set(p, "guessQty", nil)
            if s.net and not inv then
                set(p, "amount", s.net)
                set(p, "total", s.total)
                set(p, "estimate", false)
            end
            if s.exact then set(p, "eta", s.eta) end
            a.mailAt, a.net, a.netExact = p.eta, p.amount, inv and true or nil
        elseif s.eta and s.eta > (tonumber(r.seenAt) or 0) then
            -- Sold, and no notice was seen (sold while you were offline).
            -- Already past at the last mailbox read: it was in the mail.
            local line = {
                ownedID = a.auctionID, fromList = true, item = s.item, itemID = s.itemID, qty = s.qty,
                amount = s.net, total = s.total, estimate = s.net == nil,
                soldAt = s.eta - DELAY, eta = s.eta,
            }
            r.pending[#r.pending + 1] = line
            s.p, claimed[line] = line, true   -- this row's line (not a copy)
            changed = true
            a.net = s.net
        end
    end
    local okSold, soldChanged = pcall(fillSold, sales)
    if not okSold then A.ReportError(soldChanged, "sold list reconcile")
    elseif soldChanged then
        changed = true
        A:Fire("SOLD_CHANGED")
    end

    if full then
        local listed = {}
        for _, s in ipairs(sales) do listed[s.a.auctionID] = true end
        for i = #r.pending, 1, -1 do
            local p = r.pending[i]
            if not claimed[p] and p.ownedID and listed[p.ownedID] and not isInvoice(p) then
                -- A second line for a sale its row already answers (the
                -- copies the shared-ID bug made): drop it.
                table.remove(r.pending, i)
                changed = true
            elseif not claimed[p] and (p.eta or 0) > now then
                if p.ownedID and not listed[p.ownedID] then
                    -- No longer SOLD in the list: the money has been mailed.
                    p.eta = now
                    changed = true
                elseif not p.ownedID and p.estimate and not isInvoice(p) and now - (tonumber(p.soldAt) or now) >= 60 then
                    -- A notice no SOLD row answers (a second notice for one
                    -- sale): the list is the record. Should it be a sale
                    -- after all, its row brings it back on the next read.
                    table.remove(r.pending, i)
                    changed = true
                end
            end
        end
    end
    if changed then A:Fire("MAIL_CHANGED") end
    return changed
end

---------------------------------------------------------------- Mailbox

-- Server clock hour/minute -> seconds from now (the invoice's arrival time
-- is given as a time of day).
local function secondsUntil(h, m)
    if not (h and m and GetGameTime) then return nil end
    local nh, nm = GetGameTime()
    local d = ((h * 60 + m) - (nh * 60 + nm)) % 1440
    return d * 60
end

-- A subject format ("Auction expired: %s") as a pattern for its start.
local function subjectStart(fmt)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local head = fmt:match("^(.-)%%s") or fmt
    if head == "" then return nil end
    return "^" .. head:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
end

--- Which group a letter goes in, for the panel's expanded view (plan
--- MAIL-09): "expired" (auctions that ended unsold or were cancelled),
--- "won", "alts" (from one of your other characters) or "other".
function Mail.Group(subject, sender, invoiceType)
    if invoiceType == "buyer" then return "won" end
    if type(subject) == "string" and not (issecretvalue and issecretvalue(subject)) then
        for _, g in ipairs({ { "AUCTION_EXPIRED_MAIL_SUBJECT", "expired" }, { "AUCTION_REMOVED_MAIL_SUBJECT", "expired" },
            { "AUCTION_WON_MAIL_SUBJECT", "won" } }) do
            local pat = subjectStart(_G[g[1]])
            if pat and subject:find(pat) then return g[2] end
        end
    end
    local AM = F.AltMail
    if AM and AM.FindRecipient and type(sender) == "string" then
        local ok, key = pcall(AM.FindRecipient, sender)
        if ok and key then return "alts" end
    end
    return "other"
end
Mail.GROUPS = { { "expired", "Expired" }, { "won", "Won" }, { "alts", "From alts" }, { "other", "Other" } }

-- The item a subject names: "Auction expired: Linen Cloth (20)" with its
-- format "Auction expired: %s" -> "Linen Cloth".
local function subjectItem(fmt, subject)
    local head, tail = fmt:match("^(.-)%%s(.*)$")
    if not head then return nil end
    local function esc(x) return (x:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")) end
    local name = subject:match("^" .. esc(head) .. "(.-)" .. esc(tail) .. "$")
    if not name then return nil end
    name = name:gsub("%s*%(%d+%)$", "")
    return name ~= "" and name or nil
end

--- What an auction house letter is about, told apart (Mail.Group lumps
--- expired and cancelled - posting history counts only the expired, the
--- cancel itself is counted when it happens - Equinox 11-23): "expired",
--- "cancelled", "won" or "sold", and the item its subject names; nil for
--- any other letter.
function Mail.LetterKind(subject)
    if type(subject) ~= "string" or (issecretvalue and issecretvalue(subject)) then return nil end
    for _, g in ipairs({ { "AUCTION_EXPIRED_MAIL_SUBJECT", "expired" }, { "AUCTION_REMOVED_MAIL_SUBJECT", "cancelled" },
        { "AUCTION_WON_MAIL_SUBJECT", "won" }, { "AUCTION_SOLD_MAIL_SUBJECT", "sold" } }) do
        local fmt = _G[g[1]]
        local pat = subjectStart(fmt)
        if pat and subject:find(pat) then return g[2], subjectItem(fmt, subject) end
    end
    return nil
end

--- Read the open mailbox into this character's record.
function Mail:ReadInbox()
    local r = self:Record()
    if not r or not GetInboxNumItems then return end
    local now = time()
    local mailbox, invoices, groups = {}, {}, {}
    local n = GetInboxNumItems() or 0
    local expired = {}   -- posting history's expired letters (Equinox 11-23)
    -- What's attached, by item (ibelox 11-13: the sniper's Count alts must
    -- see what's still in the mail - bought items arrive by mail).
    local inbox = {}
    for i = 1, n do
        local _, _, sender, subject, money, _, daysLeft, itemCount = GetInboxHeaderInfo(i)
        if (tonumber(itemCount) or 0) > 0 and GetInboxItem then
            for j = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
                local ok, _, itemID, _, count = pcall(GetInboxItem, i, j)
                if ok and type(itemID) == "number" and not (issecretvalue and issecretvalue(itemID)) then
                    inbox[itemID] = (inbox[itemID] or 0) + (tonumber(count) or 1)
                end
            end
        end
        if money and money > 0 then
            mailbox[#mailbox + 1] = { text = subject or sender or "Mail", amount = money }
        end
        local okType, kind = false, nil
        if GetInboxInvoiceInfo then okType, kind = pcall(GetInboxInvoiceInfo, i) end
        local API = A.API
        if API and API.letters and #API.letters > 0 then
            API.Run(API.letters, i, { sender = sender, subject = subject, money = money, daysLeft = daysLeft,
                itemCount = itemCount, invoice = okType and kind or nil })
        end
        -- An expired auction's letter, for posting history (Equinox 11-23):
        -- its item (the subject's name, the attachment) and when it runs out.
        local lk, lname = Mail.LetterKind(subject)
        if lk == "expired" then
            local lid, llink, lcount
            if (tonumber(itemCount) or 0) > 0 and GetInboxItem then
                local ok, _, iid, _, count = pcall(GetInboxItem, i, 1)
                if ok and type(iid) == "number" and not (issecretvalue and issecretvalue(iid)) then lid, lcount = iid, count end
                if GetInboxItemLink then
                    local okL, l = pcall(GetInboxItemLink, i, 1)
                    if okL and type(l) == "string" and not (issecretvalue and issecretvalue(l)) then llink = l end
                end
            end
            local dl = not (issecretvalue and issecretvalue(daysLeft)) and tonumber(daysLeft) or 0
            expired[#expired + 1] = { subject = subject, exp = now + math.floor(dl * 86400 + 0.5), itemID = lid,
                link = llink, name = lname, count = lcount }
        end
        -- Letters by kind, with the soonest to go (the expanded panel).
        local g = Mail.Group(subject, sender, okType and kind or nil)
        local e = groups[g] or { n = 0, items = 0 }
        groups[g] = e
        e.n = e.n + 1
        e.items = e.items + (tonumber(itemCount) or 0)
        local left = tonumber(daysLeft)
        if left and left > 0 then
            local exp = now + math.floor(left * 86400)
            if not e.exp or exp < e.exp then e.exp = exp end
        end
        if GetInboxInvoiceInfo then
            local ok, invoiceType, itemName, _, bid, _, deposit, consignment, _, etaHour, etaMin, count =
                pcall(GetInboxInvoiceInfo, i)
            if ok and invoiceType == "seller_temp_invoice" then
                local left = secondsUntil(etaHour, etaMin)
                count = tonumber(count)
                invoices[#invoices + 1] = {
                    item = itemName, amount = (bid or 0) + (deposit or 0) - (consignment or 0),
                    qty = (count and count > 0) and count or nil,
                    estimate = false, invoice = true, eta = now + (left or 0),
                }
            end
        end
    end

    -- This character's mail by item, as of now; what the sniper bought
    -- before this read is in it (or taken out) - start counting afresh.
    local c = A.CharDB()
    c.inbox, c.inboxAt, c.incoming = inbox, now, {}

    -- Estimates whose hour has passed are now real mails in the list above.
    -- Estimates still on their way are replaced by an exact invoice for the
    -- same item when there is one.
    local pending = {}
    local used = {}
    for _, inv in ipairs(invoices) do pending[#pending + 1] = inv end
    for _, p in ipairs(r.pending) do
        if (p.eta or 0) > now then
            local matched = false
            for j, inv in ipairs(invoices) do
                if not used[j] and inv.item and inv.item == p.item and (not (inv.qty and p.qty) or inv.qty == p.qty) then
                    used[j] = true
                    matched = true
                    -- Keeps what the auction list told about it (the count,
                    -- its SOLD row), so the next read finds it again.
                    inv.qty = inv.qty or p.qty
                    inv.ownedID, inv.itemID = p.ownedID, p.itemID
                    break
                end
            end
            if not matched and #invoices == 0 then pending[#pending + 1] = p end
        end
    end

    r.mailbox = mailbox
    r.pending = pending
    r.groups = groups
    r.seenAt = now
    local PL = A.PostLog
    if PL and PL.Letters and #expired > 0 then
        local ok, err = pcall(PL.Letters, expired)
        if not ok then A.ReportError(err, "posting history") end
    end
    A:Fire("MAIL_CHANGED")
end

local mailFrame = CreateFrame("Frame")
F.RegisterEvents(mailFrame, "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "PLAYER_LOGIN", "PLAYER_MONEY")
local atMailbox = false
mailFrame:SetScript("OnEvent", function(_, event)
    if event == "MAIL_SHOW" then
        atMailbox = true
        Mail.atMailbox = true
        if CheckInbox then CheckInbox() end
    elseif event == "MAIL_CLOSED" then
        if atMailbox then Mail:ReadInbox() end
        atMailbox = false
        Mail.atMailbox = false
        A:Fire("MAIL_CHANGED")
    elseif event == "MAIL_INBOX_UPDATE" then
        if atMailbox then Mail:ReadInbox() end
    elseif event == "PLAYER_MONEY" then
        -- Taking money fires this before the inbox refreshes; read again.
        if atMailbox then C_Timer.After(0.3, function() if atMailbox then Mail:ReadInbox() end end) end
    elseif event == "PLAYER_LOGIN" then
        local r = Mail:Record()
        if r then r.name = F.CharacterName() or r.name end
        A:Fire("MAIL_CHANGED")
    end
end)

----------------------------------------------------------------- Renames

-- A character's key changed (core FG_ALT_RENAMED: a rename, or core 2.9.8
-- putting a key back on its realm - "Walord Evermorn-" or the surname taken
-- for the realm, "Walord Evermorn-Evermorn" - at login): its record goes
-- with it. Both kept: the newer mailbox read, every sale on its way from
-- both (each was noted under one key only), its column choice.
function Mail.Rename(old, new)
    local all = root()
    if type(old) ~= "string" or type(new) ~= "string" or old == new then return false end
    local from = all[old]
    if type(from) ~= "table" then return false end
    local into = all[new]
    if type(into) ~= "table" then
        all[new] = from
    else
        into.mailbox, into.pending = into.mailbox or {}, into.pending or {}
        if (tonumber(from.seenAt) or 0) > (tonumber(into.seenAt) or 0) then
            into.mailbox, into.groups, into.seenAt = from.mailbox or {}, from.groups, from.seenAt
        end
        for _, p in ipairs(type(from.pending) == "table" and from.pending or {}) do
            into.pending[#into.pending + 1] = p
        end
    end
    all[old] = nil
    all[new].name = new:match("^(.-)%-[^%-]*$") or all[new].name
    local shown = Mail:ShownAlts()
    if shown[old] then shown[new], shown[old] = true, nil end
    return true
end

if F.Registry and F.Registry.On then
    F.Registry:On("FG_ALT_RENAMED", function(old, new)
        if Mail.Rename(old, new) then A:Fire("MAIL_CHANGED") end
    end)
end
