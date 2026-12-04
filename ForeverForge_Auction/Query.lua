--[[---------------------------------------------------------------------------
    ForeverForge Auction - Query.lua

    Everything that talks to the auction house server.

    Browse  - one SendBrowseQuery returns every matching item, grouped, with
              its lowest price and quantity. Instant, not throttled. More
              pages arrive with RequestMoreBrowseResults.
    Search  - the listings of one item (SendSearchQuery), for buying and for
              pricing what you post.
              The server allows 100 of these a minute and silently drops any
              sent while it is busy, which is what makes a careless addon
              slow. They go through a queue that only sends when
              IsThrottledMessageSystemReady() says so.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction

local AH = C_AuctionHouse

local SORT = Enum and Enum.AuctionHouseSortOrder or {}
local SORT_PRICE = SORT.Price or 0
local SORT_NAME = SORT.Name or 1
local SORT_BUYOUT = SORT.Buyout or 4
local SORT_BID = SORT.Bid or 3

A.BROWSE_SORTS = {
    { sortOrder = SORT_PRICE, reverseSort = false },
    { sortOrder = SORT_NAME, reverseSort = false },
}
A.ITEM_SORTS = {
    { sortOrder = SORT_BUYOUT, reverseSort = false },
    { sortOrder = SORT_BID, reverseSort = false },
}
A.COMMODITY_SORTS = {
    { sortOrder = SORT_PRICE, reverseSort = false },
}

---------------------------------------------------------------- Throttle

-- The server's "ready for the next message?" answer. The client can get
-- stuck on "not ready" (a message the server never answered) - and then
-- nothing ever went out again until the auction house was closed: the
-- sniper "stuck" (SkullCandyEdit, DirtyPeaches, 0.6.3). After a moment
-- of "not ready" one message goes through anyway; the worst that
-- does is get dropped, which is handled.
-- BACK-OFF (2.8.13, agreed with Parzival 11-22): the lock opens ~0.73 s
-- after each message, so 2 s of "not ready" was mostly time lost. The first
-- message goes through after STUCK_FIRST (1.2 s). When that one gets no
-- answer either - nothing came back before the next would go, or the server
-- said it dropped a message (AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED) - the
-- next waits 2 s, then 4 s (STUCK_MAX): pushing harder at a server that
-- isn't answering only gets more thrown away. Any normal answer, or the
-- lock really opening, starts again from 1.2 s. (A purchase passes its own
-- longer `wait` and stays out of this.)
A.STUCK_FIRST = 1.2
A.STUCK_MAX = 4
A.stuckWait = A.STUCK_FIRST   -- the wait before the next message goes through anyway
local forcedOut = nil          -- a message let through that nothing has answered yet
-- (A "go" handed out that nothing used - the sniper's look then waited for
-- a real ready after all - isn't a message: only one that went out, seen by
-- A.LockSent in the same moment, counts as unanswered.)
local forcedGo = nil
local notReadySince, lastCheck
--- The next wait after one let through went unanswered: 1.2 -> 2 -> 4.
local function stuckBackOff()
    forcedOut = nil
    local w = A.stuckWait or A.STUCK_FIRST
    A.stuckWait = math.min(A.STUCK_MAX, (w < 2) and 2 or (w * 2))
    A.throttleBackOffs = (A.throttleBackOffs or 0) + 1
end
--- The server answered something (a look, a search, a purchase...) or its
--- lock really opened: back to the first, short wait.
function A.ThrottleAnswered()
    forcedOut = nil
    A.stuckWait = A.STUCK_FIRST
end
--- The server threw a message away: if one we let through is still
--- unanswered, it was likely that one - wait longer next time.
function A.ThrottleDropped()
    if forcedOut then stuckBackOff() end
end
--- Seconds of "not ready" before the next message goes through anyway (no
--- purchase: those pass their own).
function A.ThrottleStuckWait()
    return A.stuckWait or A.STUCK_FIRST
end
-- When the lock last opened, and when a look or search last went out
-- (UNDER THE HOOD's "lock idle", Parzival 11-17: a slow step with the lock
-- open the whole time was ours being late; with it shut, something else had
-- the server). The open time comes from whichever saw it first: the
-- server's ready event, or the ticker below seeing "ready" after "busy"
-- (up to 0.1 s late). Which one it was is kept (A.lockOpenSource "event" /
-- "poll") and counted (A.lockOpens) - Parzival 11-22: how often is the
-- event missing on Forever? Two more counts, no timing involved:
--   late       the event came after our check had seen the open, nothing
--              sent in between;
--   sentFirst  the event came after a message had already gone off our
--              check's "ready" - before the lock was seen shut again (a
--              later event, after "busy" was seen, is the next open's).
local lockOpenAt, lockSentAt, lockSeenShut = nil, nil, false
local pollOpenWaiting = false   -- an open our check recorded; its event hasn't come
local busySinceSend = false     -- "busy" seen since the last message went
A.lockOpenSource = nil
A.lockOpens = { event = 0, poll = 0, late = 0, sentFirst = 0 }
--- A look or search went out now (the hood's hooks call this).
function A.LockSent(t)
    lockSentAt = t or GetTime()
    lockSeenShut = true
    busySinceSend = false
    -- (The message let through past a stuck lock went: now it waits for
    -- its answer - the back-off above.)
    if forcedGo and forcedGo == lockSentAt then forcedOut = forcedGo end
    forcedGo = nil
end
--- Seconds the lock stood open, unused, before a message sent at `t`, and
--- how its open was seen ("event" / "poll"); nil when it isn't known - no
--- open seen since the last message.
function A.LockIdle(t)
    t = t or GetTime()
    if lockOpenAt and lockSentAt and lockOpenAt > lockSentAt and t >= lockOpenAt then
        return t - lockOpenAt, A.lockOpenSource
    end
    return nil
end
--- The lock opened at `t`; `src`: "event" (the server's ready event) or
--- "poll" (our ticker / a check saw "ready" after "busy").
local function lockOpened(t, src)
    src = src or "poll"
    local c = A.lockOpens
    if src == "event" and pollOpenWaiting then
        -- The event for an open our check saw first.
        if not lockSeenShut then
            pollOpenWaiting = false
            c.late = (c.late or 0) + 1
            return
        end
        if lockSentAt and lockOpenAt and lockSentAt >= lockOpenAt and not busySinceSend then
            pollOpenWaiting = false
            c.sentFirst = (c.sentFirst or 0) + 1
            return
        end
        pollOpenWaiting = false   -- ("busy" seen since: this is a new open)
    end
    if lockSeenShut then
        lockSeenShut = false
        lockOpenAt = t
        A.lockOpenSource = src
        c[src] = (c[src] or 0) + 1
        pollOpenWaiting = (src == "poll")
    end
end
A.LockOpened = lockOpened   -- (tests)
--- The event / poll counts start again (UNDER THE HOOD's CLEAR).
function A.ResetLockOpens()
    A.lockOpens = { event = 0, poll = 0, late = 0, sentFirst = 0 }
end

--- @param peek  only watch (the ticker below): never lets one through
--- @param wait  seconds of "busy" before one goes through (default: the
---              back-off above, 1.2 s / 2 s / 4 s; a purchase waits longer
---              - one the server throws away loses the listing)
function A.ThrottleReady(peek, wait)
    if not AH.IsThrottledMessageSystemReady then return true end
    local t = GetTime()
    local gap = lastCheck and (t - lastCheck) or math.huge
    lastCheck = t
    if AH.IsThrottledMessageSystemReady() then
        notReadySince = nil
        lockOpened(t, "poll")
        A.ThrottleAnswered()   -- (the lock really opened)
        return true
    end
    lockSeenShut = true
    busySinceSend = true
    -- Only a busy spell we've been watching counts: a "busy" seen minutes
    -- ago (nobody asked in between) mustn't force the next message through.
    -- (The ticker below watches ten times a second while the auction
    -- house is open, so a real stuck spell is always seen whole.)
    if gap > 1 then notReadySince = nil end
    notReadySince = notReadySince or t
    -- The one let through last time: nothing answered it by the time the
    -- next would go - it timed out. Wait longer this time.
    if forcedOut and t - notReadySince >= A.ThrottleStuckWait() then stuckBackOff() end
    if peek then return false end
    if t - notReadySince >= (wait or A.ThrottleStuckWait()) then
        A.lastForcedWait = t - notReadySince   -- (UNDER THE HOOD: "lock stuck 1.2s")
        notReadySince = t   -- one through, then wait again
        A.throttleForced = (A.throttleForced or 0) + 1
        A.lastForcedAt = t   -- (UNDER THE HOOD marks the message that went: "lock stuck")
        -- (A purchase's own wait stays out of the back-off.)
        if not wait then forcedGo = t else forcedGo = nil end
        return true
    end
    return false
end

--- Seconds the server has said "not ready" for (0 when ready).
function A.ThrottleWait()
    return notReadySince and (GetTime() - notReadySince) or 0
end

-- WHO IS ASKING (UNDER THE HOOD, Parzival round 8): every message to the
-- auction house is logged with the feature that sent it. Our own call
-- sites say who they are around the call - local was = A.From("Market")
-- ... A.From(was) - one assignment, nothing else. A message nobody named
-- is another addon's or Blizzard's own window.
A.hoodFrom = nil
--- Name who sends the next messages; returns who it was before (put it
--- back after the call).
function A.From(who)
    local was = A.hoodFrom
    A.hoodFrom = who
    return was
end

-- THE SERVER'S PACE (Parzival's measurements on WoW Forever, 11-14 and
-- 11-15):
--   - IsThrottledMessageSystemReady is a one-message-at-a-time lock that
--     opens again ~0.69-0.74 s after each message (about 82 a minute) - it
--     IS the pacing. SendBrowseQuery, SearchForItemKeys, SendSearchQuery
--     and the refreshes ALL take it (11-15; the 11-14 notes had the looks
--     outside it);
--   - 100 searches round 16 items at "answered + lock open": 81 a minute,
--     nothing dropped, no slowdown after 20 in a row (the "slower limit
--     after ~20" of 11-14 didn't show). Answers in ~0.23 s (0.14-0.32).
-- So nothing counts "searches a minute" any more (the Market tab paused at
-- 60 for no reason), and the live board's tile searches go at the lock's
-- pace too (round 10). The soft guard: when the server throws a message away
-- (AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED) or its lock stays shut well
-- past its usual 0.73 s, the background searches (the Market tab) rest a
-- moment. Buying is never held by this.
A.STRAIN_REST = 5      -- seconds after a dropped message
A.STRAIN_WAIT = 1.5    -- seconds of "not ready" that count as the slow limit
A.lastDrop = nil
--- Is the server holding us back right now? true and why, or false.
function A.ServerStrained()
    if A.lastDrop and GetTime() - A.lastDrop < A.STRAIN_REST then return true, "dropped" end
    if A.ThrottleWait() >= A.STRAIN_WAIT then return true, "slow" end
    return false
end

--- Is a search-to-purchase chain out - a purchase waiting on the server
--- (any window's), or a search for buying sent and not answered? A look
--- (SearchForItemKeys / a browse) sent meanwhile slows it down by 1.5-2.3 s
--- (Parzival 11-14), so the sniper's and the live board's looks wait.
function A.PurchaseChain()
    local B = A.Buy
    if B and (B.pending ~= nil or (B.IsBusy and B:IsBusy())) then return true end
    local S = A.Sniper
    if S and S.running and (#(S.inflight or {}) > 0 or S.commodity ~= nil or S.posting ~= nil) then return true end
    local Q = A.Search
    -- (A search out longer than its reply wait - 2 s, REPLY_TIMEOUT below -
    -- is given up on: it no longer counts, even before the queue's next
    -- pump takes it off.)
    local t = GetTime()
    for _, f in ipairs(Q and Q.inflight or {}) do
        if f.entry and f.entry.kind == "buy" and t - (f.sent or t) < 2 then return true end
    end
    return false
end

--- BUYING FIRST (Parzival round 9): a purchase on its way (any window's),
--- or a find the running sniper is waiting to buy (or its purchase or post
--- out)? Then nothing but buying talks to the server: the live board's tile
--- searches, the Market tab's, Posting's pricing and the like wait in the
--- search queue (Search:Pump) and nothing new is queued for them; they
--- carry on once the purchase is done or has failed. Every part of it ends
--- by itself (Buy.lua's watchdogs, Sniper.FIND_LIFE).
function A.BuyingNow()
    local B = A.Buy
    -- (A purchase waiting on YOU - its confirm box - isn't with the server.)
    if B and ((B.pending ~= nil and not B.pending.asking) or (B.IsBusy and B:IsBusy())) then return true end
    local S = A.Sniper
    return (S and S.running and S.Buying and S:Buying()) and true or false
end

------------------------------------------------------------------ Browse

local Browse = { results = {}, pending = false, full = true, recorded = 0, seq = 0 }
A.Browse = Browse

local MAX_AUTO_PAGES = 40

--- @param query  AuctionHouseBrowseQuery
--- @param wantAll  keep asking for pages until the server has sent them all
---                 (the suffix filter needs every result)
--- @param owner    "browse" or "snipe": there is one set of browse results,
---                 so each view only reacts to the searches it sent
-- Whose browse search is it? Another addon's (Auctionator scanning the
-- whole house, SkullCandyEdit 11-10) gets the same events, and reading
-- every result so far on each of its pages - then redrawing our own views
-- with them - froze the game for seconds. Our own searches set ourSend
-- around the call; a search anyone else sends marks the results foreign:
-- those are only read for their prices, once things go quiet, in batches.
local ourSend = false
local hookedSend = false
Browse.foreign = false
-- At load, and again when the auction house opens (in case it wasn't
-- there yet).
local function hookSend()
    if hookedSend or not (hooksecurefunc and AH and AH.SendBrowseQuery) then return end
    hookedSend = true
    local function browseSent()
        Browse.foreign = not ourSend
        if Browse.foreign then
            Browse.foreignSeen = 0
            Browse.otherAt = GetTime()   -- the sniper gives way (Sniper.GivingWay)
        end
    end
    hooksecurefunc(AH, "SendBrowseQuery", browseSent)
    -- A look at a list of items answers the same way (the sniper's batch
    -- looks, Parzival 11-14 / Walord - or another addon's).
    if type(AH.SearchForItemKeys) == "function" then hooksecurefunc(AH, "SearchForItemKeys", browseSent) end
    if type(AH.SearchForFavorites) == "function" then hooksecurefunc(AH, "SearchForFavorites", browseSent) end
    -- Posting (ours or another window's) and another addon's item
    -- searches: the sniper gives way to those too.
    local function busy() Browse.otherAt = GetTime() end
    for _, fn in ipairs({ "PostItem", "PostCommodity" }) do
        if type(AH[fn]) == "function" then hooksecurefunc(AH, fn, busy) end
    end
    if type(AH.SendSearchQuery) == "function" then
        hooksecurefunc(AH, "SendSearchQuery", function() if not ourSend and not A.ourSearch then busy() end end)
    end
end
hookSend()
Browse.HookSend = hookSend

--- Who a browse owner is, for UNDER THE HOOD.
local OWNER_FROM = { snipe = "Sniper", browse = "Browse", boardlook = "Live board", watchpick = "Live board",
    market = "Market" }
function Browse.FromOf(owner) return OWNER_FROM[owner or "browse"] or tostring(owner) end

function Browse:Send(query, wantAll, owner)
    if not A.IsOpen() then return end
    query.sorts = query.sorts or A.BROWSE_SORTS
    self.owner = owner or "browse"
    self.pending = true
    self.sentAt = GetTime()
    self.wantAll = wantAll
    self.pages = 0
    self.full = false
    -- A fresh table, never wipe(): the old one may be shared with a view.
    self.results = {}
    self.recorded = 0
    -- A held-back BROWSE_UPDATED from the last search must not fire with
    -- this one's results (see absorb).
    self.seq = (self.seq or 0) + 1
    self.fireHeld = false
    local was = A.From(A.hoodFrom or Browse.FromOf(self.owner))
    ourSend = true
    AH.SendBrowseQuery(query)
    ourSend = false
    A.From(was)
    A:Fire("BROWSE_STARTED")
end

--- A look at a LIST of exact items in one message (the sniper's batch
--- looks, Parzival 11-14 / Walord): C_AuctionHouse.SearchForItemKeys,
--- answered like a browse - one row per item, its lowest price and how
--- many - so it lands in the same results and BROWSE_UPDATED. First page
--- only. Returns true, or false and "closed" / "missing" (the client
--- hasn't got it) / "error" (it threw).
function Browse:SendKeys(keys, owner)
    if not A.IsOpen() then return false, "closed" end
    if not (AH and type(AH.SearchForItemKeys) == "function") then return false, "missing" end
    self.owner = owner or "browse"
    self.pending = true
    self.sentAt = GetTime()   -- (round 9: LookTile's "still answering" waits from it)
    self.wantAll = false
    self.pages = 0
    self.full = false
    self.results = {}
    self.recorded = 0
    self.seq = (self.seq or 0) + 1
    self.fireHeld = false
    -- Ours, even if the hook above isn't on it.
    self.foreign = false
    local was = A.From(A.hoodFrom or Browse.FromOf(self.owner))
    ourSend = true
    local ok = pcall(AH.SearchForItemKeys, keys, A.BROWSE_SORTS)
    ourSend = false
    A.From(was)
    if not ok then
        self.pending = false
        return false, "error"
    end
    self.foreign = false
    A:Fire("BROWSE_STARTED")
    return true
end

--- Your favorites (CurseForge 11-15: "mark items as favourite and search
--- only for your favourites"): the game's own favorites list, the same one
--- Blizzard's auction window stars, answered like a browse. Returns true,
--- or false and "closed" / "missing" / "none" (no favorites) / "error".
function Browse:SendFavorites(owner)
    if not A.IsOpen() then return false, "closed" end
    if not (AH and type(AH.SearchForFavorites) == "function") then return false, "missing" end
    if type(AH.HasFavorites) == "function" then
        local okH, has = pcall(AH.HasFavorites)
        if okH and has == false then return false, "none" end
    end
    self.owner = owner or "browse"
    self.pending = true
    self.sentAt = GetTime()   -- (round 9: LookTile's "still answering" waits from it)
    self.wantAll = false
    self.pages = 0
    self.full = false
    self.results = {}
    self.recorded = 0
    self.seq = (self.seq or 0) + 1
    self.fireHeld = false
    self.foreign = false
    local was = A.From(A.hoodFrom or Browse.FromOf(self.owner))
    ourSend = true
    local ok = pcall(AH.SearchForFavorites, A.BROWSE_SORTS)
    ourSend = false
    A.From(was)
    if not ok then
        self.pending = false
        return false, "error"
    end
    self.foreign = false
    A:Fire("BROWSE_STARTED")
    return true
end

--- Is this item one of your favorites? (nil when the game can't say.)
function A.IsFavorite(key)
    if not (key and AH and type(AH.IsFavoriteItem) == "function") then return nil end
    local ok, v = pcall(AH.IsFavoriteItem, key)
    if ok then return v and true or false end
end

--- Star or unstar an item (the game keeps the list, for every window).
function A.SetFavorite(key, on)
    if not (key and AH and type(AH.SetFavoriteItem) == "function") then return false end
    local was = A.From(A.hoodFrom or "Browse")
    local ok = pcall(AH.SetFavoriteItem, key, on and true or false)
    A.From(was)
    return ok
end

--- Ask for the next page (the list calls this when scrolled near the end).
function Browse:More()
    if self.full or self.requesting or not A.IsOpen() then return end
    if AH.HasFullBrowseResults() then self.full = true return end
    self.requesting = true
    local was = A.From(A.hoodFrom or Browse.FromOf(self.owner))
    ourSend = true
    AH.RequestMoreBrowseResults()
    ourSend = false
    A.From(was)
end

-- While pages stream in by themselves (the suffix filter asks for all of
-- them), each one used to redraw the list and walk every result so far -
-- work that grew with every page. Now BROWSE_UPDATED fires at most this
-- often while more pages are on the way; the last page always fires at once.
local FIRE_GAP = 0.2
local lastFire = 0

local function fire()
    Browse.fireHeld = false
    lastFire = GetTime()
    A:Fire("BROWSE_UPDATED", Browse.results, Browse.full)
end

local function absorb(added)
    Browse.results = AH.GetBrowseResults() or {}
    Browse.full = AH.HasFullBrowseResults()
    Browse.pending = false
    Browse.requesting = false

    -- Each page comes back as every result so far: only the ones not seen
    -- yet are priced. (A fresh answer, not an added page, starts over.)
    local results = Browse.results
    if not added or Browse.recorded > #results then Browse.recorded = 0 end
    for i = Browse.recorded + 1, #results do
        local r = results[i]
        local key = r.itemKey
        if key and key.itemID and r.minPrice and r.minPrice > 0 then
            A.Prices:Record(A.PriceKey(key.itemID, key.itemSuffix), r.minPrice)
        end
    end
    Browse.recorded = #results

    local more = false
    if Browse.wantAll and not Browse.full and Browse.pages < MAX_AUTO_PAGES then
        Browse.pages = Browse.pages + 1
        Browse.requesting = true
        local was = A.From(Browse.FromOf(Browse.owner))
        AH.RequestMoreBrowseResults()
        A.From(was)
        more = true
    end
    -- Only auto-paging is held back: a single answer (the Sniper's looks,
    -- a page asked for by scrolling) fires straight away, as always.
    local wait = FIRE_GAP - (GetTime() - lastFire)
    if not more or wait <= 0 then
        fire()
    elseif not Browse.fireHeld then
        -- Held: fires when the gap is up with whatever has arrived by
        -- then, unless the next page or a new search got there first.
        Browse.fireHeld = true
        local seq = Browse.seq
        C_Timer.After(wait, function()
            if Browse.fireHeld and Browse.seq == seq and A.IsOpen() then fire() end
        end)
    end
end

---------------------------------------------------------------- Search queue

local Search = { queue = {}, queued = {}, inflight = {}, freshSent = {} }
-- A fresh search's results event this soon after it went out is the game's
-- own cache (a refresh fires one at once - Parzival's round 8 measurements),
-- not the server's answer: it isn't passed on and doesn't end the wait.
Search.FRESH_MIN = 0.1
A.Search = Search

--- What the searches did (shown by "/ffah sniper"; the sniper resets it on GO).
function Search:ResetStats()
    if self.stats then A:Fire("SEARCH_STATS", self.stats) end   -- (Usage.lua)
    self.stats = { sent = 0, refreshed = 0, cached = 0, answered = 0, answerTime = 0, timedOut = 0 }
end
Search:ResetStats()

-- A reply normally lands in well under a second. One that never comes (the
-- server dropped it) is given up after this long and reported, so nothing
-- waits on it forever.
local REPLY_TIMEOUT = 2
-- How many searches may be out at once. The server's own throttle
-- (IsThrottledMessageSystemReady) still has the final say; this only stops
-- us flooding it while it says yes.
local MAX_INFLIGHT = 4

--- Queue a listings search for one item.
--- @param key       ItemKey
--- @param kind      "buy" (browsing), "sell" (pricing a bag item), "own"
---                  (your listings' undercut checks), "board" (a LIVE
---                  BOARD tile's right-click / hold / LOOP, after the buys:
---                  Sniper.SearchTile) or "market" (the
---                  Market tab's live price ladders, Parzival 11-13 /
---                  Walord - only while that tab is on screen, within its
---                  own budget: Market/MarketTab.lua). All send the same
---                  search Blizzard's own windows use.
--- @param urgent    jump the queue (the player just clicked this item)
--- @param retries   how many times this one was resent after a drop
--- @param from      who asks (UNDER THE HOOD); default: A.hoodFrom, else
---                  the kind's usual window
--- @param opts      optional { fresh = true }: only the server's answer
---                  counts - what the game already holds for the item is
---                  known to be out of date (the sniper's re-check after
---                  "the price went up", Sniper.Recheck), so it isn't
---                  handed on first, and an answer that comes at once (the
---                  refresh's local cache event) isn't taken for the reply.
local KIND_FROM = { buy = "Browse", board = "Live board", market = "Market", sell = "Posting",
    own = "My auctions", range = "Browse" }
function Search:Request(key, kind, urgent, retries, from, opts)
    if not key then return end
    kind = kind or "buy"
    from = from or A.hoodFrom or KIND_FROM[kind] or kind
    local fresh = type(opts) == "table" and opts.fresh and true or nil
    local id = kind .. A.KeyId(key)
    if self.queued[id] then
        for i, e in ipairs(self.queue) do
            if e.id == id then
                if fresh then e.fresh = true end
                if urgent then table.remove(self.queue, i); table.insert(self.queue, 1, e) end
                break
            end
        end
        return
    end
    local entry = { id = id, key = key, kind = kind, retries = retries, from = from, fresh = fresh }
    self.queued[id] = true
    if urgent then
        table.insert(self.queue, 1, entry)
    elseif kind == "board" then
        -- A LIVE BOARD tile's own search (right-click, hold, LOOP -
        -- Parzival 11-15): after the sniper's buy searches, before pricing.
        local at = #self.queue + 1
        for i, e in ipairs(self.queue) do
            if e.kind ~= "buy" and e.kind ~= "board" then at = i break end
        end
        table.insert(self.queue, at, entry)
    elseif kind == "buy" then
        -- Buying before pricing: a find waits behind no undercut checks.
        local at = #self.queue + 1
        for i, e in ipairs(self.queue) do
            if e.kind ~= "buy" then at = i break end
        end
        table.insert(self.queue, at, entry)
    else
        table.insert(self.queue, entry)
    end
    self:Pump()
end

function Search:Clear()
    wipe(self.queue)
    wipe(self.queued)
    wipe(self.inflight)
    wipe(self.freshSent)
end

--- A fresh search's (Request opts.fresh) results event that came too soon
--- to be the server's answer: true = ignore it. A later one clears the mark.
function Search:EarlyFresh(itemID)
    local t = itemID and self.freshSent[itemID]
    if not t then return false end
    if GetTime() - t < Search.FRESH_MIN then return true end
    self.freshSent[itemID] = nil
    return false
end

--- Forget the queued (not yet sent) searches of one kind: the Market tab's
--- when you leave it, so none go out after (Parzival 11-13 / Walord).
--- Searches already out still answer. Returns how many were dropped.
function Search:Drop(kind)
    local n = 0
    for i = #self.queue, 1, -1 do
        local e = self.queue[i]
        if e.kind == kind then
            table.remove(self.queue, i)
            self.queued[e.id] = nil
            n = n + 1
        end
    end
    return n
end

--- Is a search of this kind for this key queued or out? (Browse's
--- look-ups ask a line again only when its search is neither - 2.8.15.)
function Search:Has(kind, key)
    if not key then return false end
    local id = kind .. A.KeyId(key)
    if self.queued[id] then return true end
    for _, s in ipairs(self.inflight) do
        if s.entry.id == id then return true end
    end
    return false
end

--- Forget one queued (not yet sent) search: Browse's look-up for a line
--- another answer already filled (2.8.15). One already out still answers.
function Search:Unqueue(kind, key)
    if not key then return false end
    local id = kind .. A.KeyId(key)
    if not self.queued[id] then return false end
    for i, e in ipairs(self.queue) do
        if e.id == id then table.remove(self.queue, i) break end
    end
    self.queued[id] = nil
    return true
end

--- Searches queued or out. @param kind  only this kind ("buy", "sell", "own", "market")
function Search:Pending(kind)
    if not kind then return #self.queue + #self.inflight end
    local n = 0
    for _, e in ipairs(self.queue) do if e.kind == kind then n = n + 1 end end
    for _, s in ipairs(self.inflight) do if s.entry.kind == kind then n = n + 1 end end
    return n
end

--- The first queued search that may go now (Search.defer: one that waits,
--- like your listings' undercut checks while the sniper runs).
-- While buying (A.BuyingNow), only searches for buying ("buy") may go:
-- a tile's, the Market tab's or Posting's search sent on top of a purchase
-- slows it down (Parzival round 9).
-- Round 10: a search for buying anywhere in the queue goes before every
-- other kind - one put at the front (a dropped search sent again, the
-- Market tab's look after a purchase) no longer goes ahead of it.
local function nextIndex(self)
    local first
    for i, e in ipairs(self.queue) do
        if not (self.defer and self.defer(e)) then
            if e.kind == "buy" then return i end
            first = first or i
        end
    end
    if first and not A.BuyingNow() then return first end
end

--- Will this queued search go out when the server is ready - or is it put
--- off (Search.defer: your listings' undercut checks while GO runs)? A
--- put-off search must never stand in for another window's search of the
--- same item: its answer doesn't come until GO stops (round 9 stall).
function Search:Deferred(entry)
    return (self.defer and self.defer(entry)) and true or false
end

local function isCommodity(key)
    local info = A.KeyInfo(key)
    if info then return info.isCommodity end
    local raw = AH.GetItemKeyInfo(key)
    return raw and raw.isCommodity
end

--- Give up on searches that never got an answer.
local function expire()
    local now = GetTime()
    for i = #Search.inflight, 1, -1 do
        local s = Search.inflight[i]
        if now - s.sent >= REPLY_TIMEOUT then
            table.remove(Search.inflight, i)
            Search.stats.timedOut = Search.stats.timedOut + 1
            A:Fire("SEARCH_TIMEOUT", s.entry.key, s.entry.kind)
        end
    end
end

--- Send as many queued searches as the server will take right now. Earlier
--- versions waited for each answer before sending the next; sending while
--- the throttle says "ready" is several times faster on a long list.
function Search:Pump()
    if not A.IsOpen() then return end
    -- Searches out with no answer are given up on even while the queue is
    -- held (Parzival 11-15: one lost while the sniper held its searches for
    -- a find stayed "out" until the hold ended).
    expire()
    -- The sniper holds searches while a purchase is out, so the purchase
    -- gets the server's whole attention.
    if self.hold and self.hold() then return end
    while nextIndex(self) and #self.inflight < MAX_INFLIGHT do
        -- (Listings read at once below may have given the sniper something
        -- to buy: then the rest wait, as above.)
        if self.hold and self.hold() then return end
        if not A.ThrottleReady() then return end
        local entry = table.remove(self.queue, nextIndex(self))
        self.queued[entry.id] = nil

        -- SendSearchQuery for buying and pricing alike: it is what
        -- Blizzard's sell window uses. (SendSellSearchQuery, which looked
        -- made for pricing, never answers on this client.) Own listings come
        -- back separately, so "the cheapest one is yours" is known.
        --
        -- An item the game already has listings for is REFRESHED, as
        -- Blizzard's own window does: a second SendSearchQuery for it never
        -- answers until the auction house is closed. The sniper sat on
        -- "searches waiting" after GO again (the user, 0.6.4).
        local key = entry.key
        local was = A.From(entry.from)
        -- (A fresh search's answer must be the server's: one that comes at
        -- once is the game's own cache - see the results events below.)
        if entry.fresh and key.itemID then Search.freshSent[key.itemID] = GetTime() end
        local okHas, has = pcall(AH.HasSearchResults or function() return false end, key)
        if okHas and has and AH.RefreshItemSearchResults then
            local commodity = isCommodity(key)
            -- A refresh can take a few seconds to answer (the user, 0.6.5
            -- test). For buying, what the game already holds is used right
            -- away - before the refresh, which may clear it - and the fresh
            -- answer replaces it when it comes. (A listing gone since then
            -- just fails once and is skipped.) Pricing waits for the fresh one,
            -- and so does a fresh search (what the game holds is out of date).
            if entry.kind == "buy" and not entry.fresh then
                self.stats.cached = self.stats.cached + 1
                if commodity then A:Fire("COMMODITY_RESULTS", key.itemID) else A:Fire("ITEM_RESULTS", key) end
            end
            if commodity then
                AH.RefreshCommoditySearchResults(key.itemID)
            else
                AH.RefreshItemSearchResults(key)
            end
            self.stats.refreshed = self.stats.refreshed + 1
        else
            A.ourSearch = true
            pcall(AH.SendSearchQuery, key, isCommodity(key) and A.COMMODITY_SORTS or A.ITEM_SORTS, true)
            A.ourSearch = false
            self.stats.sent = self.stats.sent + 1
        end
        A.From(was)
        table.insert(self.inflight, { entry = entry, sent = GetTime() })
    end
end

--- An answer arrived: stop waiting on the searches it answers.
local function replied(itemID, key)
    local hit = false
    local function take(i)
        local st = Search.stats
        st.answered = st.answered + 1
        st.answerTime = st.answerTime + (GetTime() - Search.inflight[i].sent)
        table.remove(Search.inflight, i)
        hit = true
    end
    for i = #Search.inflight, 1, -1 do
        local k = Search.inflight[i].entry.key
        if (key and A.KeyId(k) == A.KeyId(key)) or (not key and k.itemID == itemID) then take(i) end
    end
    -- A reply without a suffix answers a search of any suffix of the item
    -- (Equinox 11-23: "of the Monkey" was searched, the answer came for the
    -- plain item, the search timed out and BUY kept asking to check again).
    -- The oldest such search is the one answered.
    if not hit and key and (key.itemSuffix or 0) == 0 then
        for i = 1, #Search.inflight do
            local k = Search.inflight[i].entry.key
            if k and k.itemID == key.itemID and (k.itemSuffix or 0) ~= 0 then take(i) break end
        end
    end
    Search:Pump()
end
Search.Replied = replied   -- (tests)

----------------------------------------------- Other addons' searches

-- Read once it has been quiet a moment (a scan sends page after page),
-- then only the results not read yet, a batch a frame.
local FOREIGN_QUIET = 1.0
local FOREIGN_BATCH = 400
local foreignTimer = false

local function foreignStep()
    if not (A.open and Browse.foreign) then foreignTimer = false return end
    local results = AH.GetBrowseResults and AH.GetBrowseResults() or {}
    local seen = Browse.foreignSeen or 0
    if seen > #results then seen = 0 end
    local last = math.min(#results, seen + FOREIGN_BATCH)
    if last > seen then
        for i = seen + 1, last do
            local r = results[i]
            local key = r and r.itemKey
            if key and key.itemID and r.minPrice and r.minPrice > 0 then
                A.Prices:Record(A.PriceKey(key.itemID, key.itemSuffix), r.minPrice)
            end
        end
        A:Fire("BROWSE_SEEN", results, seen + 1, last)
        Browse.foreignSeen = last
    end
    if last < #results then
        C_Timer.After(0, foreignStep)
    else
        foreignTimer = false
    end
end

function Browse.AbsorbForeign()
    if foreignTimer then
        Browse.foreignAt = GetTime()
        return
    end
    foreignTimer = true
    Browse.foreignAt = GetTime()
    local function wait()
        if GetTime() - (Browse.foreignAt or 0) < FOREIGN_QUIET then
            C_Timer.After(0.25, wait)
            return
        end
        foreignStep()
    end
    C_Timer.After(FOREIGN_QUIET, wait)
end

------------------------------------------------------------------ Events

A.open = false
function A.IsOpen() return A.open end

local ev = CreateFrame("Frame")
F.RegisterEvents(ev,
    "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
    "AUCTION_HOUSE_BROWSE_FAILURE",
    "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED",
    "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED",
    "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
    "ITEM_KEY_ITEM_INFO_RECEIVED", "GET_ITEM_INFO_RECEIVED",
    "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE",
    "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
    "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_SHOW_ERROR",
    "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_POST_WARNING", "AUCTION_HOUSE_POST_ERROR",
    "AUCTION_MULTISELL_START", "AUCTION_MULTISELL_UPDATE", "AUCTION_MULTISELL_FAILURE",
    "OWNED_AUCTIONS_UPDATED", "AUCTION_CANCELED",
    "PLAYER_MONEY", "BAG_UPDATE_DELAYED")

-- The server answering a message (not counting the game's own copy of a
-- search - see Search:EarlyFresh below): the stuck-lock back-off starts
-- again from its first, short wait (A.ThrottleAnswered).
local ANSWERS = {
    AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = true, AUCTION_HOUSE_BROWSE_RESULTS_ADDED = true,
    AUCTION_HOUSE_BROWSE_FAILURE = true,
    COMMODITY_PRICE_UPDATED = true, COMMODITY_PRICE_UNAVAILABLE = true,
    COMMODITY_PURCHASE_SUCCEEDED = true, COMMODITY_PURCHASE_FAILED = true,
    AUCTION_HOUSE_PURCHASE_COMPLETED = true, AUCTION_HOUSE_SHOW_ERROR = true,
    AUCTION_HOUSE_AUCTION_CREATED = true, AUCTION_HOUSE_POST_ERROR = true,
    OWNED_AUCTIONS_UPDATED = true, AUCTION_CANCELED = true,
}
A.THROTTLE_ANSWERS = ANSWERS   -- (tests)

ev:SetScript("OnEvent", function(_, event, ...)
    if ANSWERS[event] then A.ThrottleAnswered() end
    if event == "AUCTION_HOUSE_SHOW" then
        A.open = true
        A.ThrottleAnswered()   -- (a new visit starts with the short wait)
        if A.Market and A.Market.Opened then pcall(A.Market.Opened) end
        hookSend()
        A:Fire("OPENED")
    elseif event == "AUCTION_HOUSE_CLOSED" then
        A.open = false
        if A.Market and A.Market.Closed then pcall(A.Market.Closed) end
        Browse.foreign = false
        Search:Clear()
        Browse.pending = false
        Browse.requesting = false
        Browse.fireHeld = false
        A:Fire("CLOSED")
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        if Browse.foreign then Browse.AbsorbForeign() else absorb(event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED") end
    elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
        Browse.pending = false
        Browse.requesting = false
        A:Fire("BROWSE_FAILED")
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
        local key = ...
        if type(key) == "table" and Search:EarlyFresh(key.itemID) then return end
        A.ThrottleAnswered()
        A:Fire("ITEM_RESULTS", key)
        replied(key and key.itemID, key)
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
        local itemID = ...
        if Search:EarlyFresh(itemID) then return end
        A.ThrottleAnswered()
        A:Fire("COMMODITY_RESULTS", itemID)
        replied(itemID, nil)
    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        notReadySince = nil
        lockOpened(GetTime(), "event")   -- (the event is the moment it opened)
        A.ThrottleAnswered()   -- (a real "ready": the back-off starts again)
        Search:Pump()
        -- (The live board's tile searches go the moment it opens - after
        -- the queue's, so a search for buying is first - round 10.)
        A:Fire("THROTTLE_READY")
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
        -- The server threw a message away. The event doesn't say which: it
        -- may have been a browse or a purchase, not a search. Only a search
        -- sent a moment ago is resent, and at most twice - resending on
        -- every drop could go round for ever while the server is busy,
        -- holding the sniper's looking (0.6.3). Anything else times out.
        A.lastDrop = GetTime()   -- (A.ServerStrained: the background searches rest)
        A.ThrottleDropped()      -- (one let through past a stuck lock: the next waits longer)
        local last = Search.inflight[#Search.inflight]
        -- (Round 10: looks take the same lock - a look of ours sent after
        -- that search is the likelier one dropped; sending the search again
        -- would make it two of that item back to back. One already answered
        -- wasn't the one.)
        if last and Browse.pending and (Browse.sentAt or 0) > last.sent then last = nil end
        if last and GetTime() - last.sent < 2 and (last.entry.retries or 0) < 2 then
            table.remove(Search.inflight)
            Search:Request(last.entry.key, last.entry.kind, true, (last.entry.retries or 0) + 1, last.entry.from)
        end
    elseif event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
        local itemID = ...
        A.ForgetKeyInfo(itemID)
        A:Fire("ITEM_INFO", itemID)
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        -- An item's own data (a listing's name, stats, tooltip) arrived:
        -- Browse's looked-up lines that waited on it are worked out again
        -- (2.8.15, SkullCandyEdit 11-24). Only while the auction house is open.
        if A.open then A:Fire("ITEM_DATA", (...)) end
    else
        A:Fire(event, ...)
    end
end)

-- Keeps the queue moving when no event nudges it (a reply timed out).
local ticker = 0
ev:SetScript("OnUpdate", function(_, elapsed)
    ticker = ticker + elapsed
    if ticker < 0.1 then return end
    ticker = 0
    if A.open then A.ThrottleReady(true) end
    if A.open and (#Search.queue > 0 or #Search.inflight > 0) then Search:Pump() end
end)
