--[[---------------------------------------------------------------------------
    ForeverForge Auction - Share.lua

    Price sharing: every copy of this addon on your ruleset and faction
    keeps every other copy's prices fresh between its own full scans.

    Forever has no realms: a ruleset (Normal, PvP, RP) is one big world in
    layers, and its auction house is one market per faction. So any user's
    scan is good for everyone on the same ruleset and faction. The server
    lets each Blizzard account scan once every 15 minutes; with sharing,
    you get whatever anyone scanned since.

    How it talks (addon messages - invisible, never shown in chat):
      - ANNOUNCE on a hidden channel: "I hold prices from <time>". Tiny,
        and held back when someone already announced data as new in the last
        few minutes - so the channel stays quiet however many users there are.
      - QUERY on the channel, after login with old prices: "anything newer
        than <time>?" Holders answer with an announce (the same hold-back).
      - REQUEST by whisper to one announcer, after a short random wait.
      - DATA by whisper: the prices that changed since yours, packed
        (CBOR, compressed, base64) and cut into ~230-byte pieces, sent a few
        a second.
    Every copy that receives prices can pass them on, so a scan spreads like
    a rumour and nobody serves more than a few people a minute.

    Limits that keep it flat at any scale (per copy):
      - fetches at most once every 10 minutes, and only for prices at least
        5 minutes newer than its own
      - serves at most 6 requests per 10 minutes, 2 at a time
      - announces at most once every 2 minutes
      - paused in combat, instances and chat lockdown
    Trust:
      - the server stamps who sent each message; nobody can pose as another
      - only newer prices replace yours; your own newer scans always win
      - a going rate or lowest price far outside the item's 14-day range
        (your own scans' - 2.8.8) is refused; a sender whose data is mostly
        refused is muted for a week
      - prices only ever feed the tooltips and suggestions: buying and
        posting use live auction house searches

    "/ffah share" shows what it's doing; "/ffah share log" prints each step.

    PRIVACY RULE (ForeverForge 2.0, plan GAP-42) - keep it when changing
    this file: alt data never travels here. Nothing about your characters
    (names, bags, gold, listings, mail, professions - F.Alts, F.AltStore,
    ForeverForgeAltsDB, A.AltAH) is read for or put into these messages.
    Only item prices and scan times go out. Your own characters' data
    travels only over core's signed account whispers (Core/Accounts.lua).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction

local Share = {}
A.Share = Share

Share.CHANNEL = "ForeverForgeAH"
Share.PREFIX = "FFAH"
local PROTO = "1"
-- The packed prices' own version. 2 (Auction 0.11.3): a random-suffix item
-- is priced per suffix only - older copies' full scans filed every suffix
-- under the plain item (Core.lua, "Random suffixes"). 3 (Auction 2.8.7):
-- disenchant corrections are learned from the KIND of material, never
-- from how many came (Market.lua) - only those may count toward raising
-- a value (Market.TakeSharedBand).
local PAYLOAD = 3

local CHUNK = 230              -- base64 characters per piece (255-byte limit)
local CHUNK_GAP = 0.15         -- seconds between pieces (about 7 a second)
local MAX_CHUNKS = 240         -- about 40 KB of prices per transfer at most
local MIN_GAIN = 5 * 60        -- prices must be this much newer to fetch
local FETCH_GAP = 10 * 60      -- at most one fetch per this long
local RETRY_GAP = 60           -- after a failed fetch, before the next try
local SERVE_WINDOW = 10 * 60
local SERVE_MAX = 6            -- requests served per window
local SERVE_AT_ONCE = 2
local ANNOUNCE_GAP = 120       -- our own announces, at least this far apart
local ANNOUNCE_QUIET = 180     -- someone announced as new within this: stay quiet
local ANNOUNCE_EVERY = 5 * 60  -- re-announce fresh prices this often (for newcomers)
local ANNOUNCE_FRESH = 30 * 60 -- only announce prices younger than this
local CANDIDATE_FOR = 5 * 60   -- an announce is worth asking for this long
local SHARE_MAX_AGE = 6 * 3600 -- items older than this are never sent
local SILENCE = 12             -- seconds without a piece: transfer given up
local REQUEST_WAIT = 10        -- seconds for the first piece or "busy"
local MUTE_FOR = 7 * 86400
local BAD_SHARE = 0.15         -- this share of refused prices mutes a sender
local BAD_MIN = 8
-- MONEY SAFETY (2.8.8, audit 11-19): a shared price this far outside your
-- own scans' 14-day range is refused; with no range of yours, any price
-- over MAX_PRICE (100,000g) or count over MAX_QTY is.
local RANGE_X = 4
local MAX_PRICE = 1e9
local MAX_QTY = 1e6

local nonce = tostring(math.random(100000, 999999))

Share.stats = {
    announced = 0, announcesHeard = 0, queried = 0, queriesHeard = 0,
    asked = 0, fetched = 0, fetchFailed = 0, busyHeard = 0,
    itemsIn = 0, merged = 0, refused = 0, muted = 0,
    requests = 0, served = 0, declined = 0, piecesOut = 0, piecesIn = 0,
    throttled = 0, offline = 0, sendFailed = 0, unsolicited = 0,
}
local peers = {}        -- name -> GetTime() last heard
local candidates = {}   -- name -> { target, t (server time), at }
local failed = {}       -- name -> GetTime() of a failed fetch
local whispered = {}    -- name -> GetTime() we last whispered (offline notice filter)
local pending           -- the transfer we're receiving
local outgoing = {}     -- transfers we're sending
local served = {}       -- GetTime() of each request served (window)
local lastAnnounce, lastFetch, lastQuery = -1e9, -1e9, -1e9
local heardBest = { t = 0, at = -1e9 }   -- newest announce heard lately
local announceQueued, fetchQueued
Share.log = false

------------------------------------------------------------------ Helpers

local function serverNow() return (GetServerTime and GetServerTime()) or time() end
local function offset() return serverNow() - time() end
local function toServer(t) return t and (t + offset()) or 0 end
local function toLocal(t) return t - offset() end

local function secret(v) return issecretvalue and issecretvalue(v) or false end

--- "First Surname" without a realm, lower case: who someone is.
local function nameKey(s) return string.lower((tostring(s or ""):gsub("%-.*$", ""))) end

local function say(msg) if Share.log then A.Say("share: " .. msg) end end

local function book() return A.Market.Book() end
local function bookId()
    -- At a neutral auction house both factions share one market: so do
    -- their prices, apart from either faction's (Market.lua).
    local faction = (A.Market.IsNeutral and A.Market.IsNeutral()) and "Neutral"
        or (UnitFactionGroup and UnitFactionGroup("player")) or "?"
    -- Every shard of a ruleset trades in one market (F.RealmGroup, core
    -- 2.1.10); an older core only knows the shard. The same group as your
    -- price book (Market.RealmGroup, 2.8.11): never a blank realm.
    local M = A.Market
    local g = (M and M.RealmGroup) and (M.RealmGroup()) or (F.RealmGroup and F.RealmGroup() or F.RealmKey())
    return tostring(g) .. "-" .. tostring(faction)
end

local function muted(name)
    local m = A.DB().shareMuted
    local u = m and m[nameKey(name)]
    if u and u > time() then return true end
    if u and m then m[nameKey(name)] = nil end
    return false
end

--- The newest full-scan time we hold (local clock), or nil.
function Share.Latest()
    local b = book()
    if b.latestFull then return b.latestFull end
    local best
    for _, e in pairs(b.items) do
        if e.full and (not best or e.full > best) then best = e.full end
    end
    b.latestFull = best
    return best
end

--- Why sharing is paused right now, or nil.
local function pausedWhy()
    if not A.Get("market.share", true) then return "switched off" end
    if InCombatLockdown and InCombatLockdown() then return "in combat" end
    -- (2.8.11) With no realm known, prices could reach another ruleset's.
    local M = A.Market
    if M and M.RealmGroup and M.UNKNOWN_GROUP and M.RealmGroup() == M.UNKNOWN_GROUP then
        return "realm not known yet"
    end
    if IsInInstance then
        local inside = IsInInstance()
        if inside then return "in an instance" end
    end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return "chat lockdown"
    end
    return nil
end
Share.PausedWhy = pausedWhy

local function codec()
    local E = C_EncodingUtil
    if E and E.SerializeCBOR and E.CompressString and E.EncodeBase64 and E.DecodeBase64
        and E.DecompressString and E.DeserializeCBOR then
        return E
    end
end

------------------------------------------------------------------ Channel

function Share:ChannelId()
    local id = GetChannelName and GetChannelName(self.CHANNEL)
    if type(id) == "number" and id > 0 then return id end
end

--- Core's sharing network (Core/Net.lua, core 2.2.0+): whispers that reach
--- every user on the ruleset and faction. The old hidden channel can't carry
--- addon messages on live Forever (the server refuses them), so it is only
--- the fallback for an older core.
local function net()
    local N = F.Net
    if N and N.Broadcast and N.Register then return N end
end
Share.Net = net

--- True when announces and queries can reach anyone.
function Share:Reachable()
    local N = net()
    if N then return N:Ready() end
    return self:ChannelId() ~= nil
end

function Share:Members()
    local N = net()
    if N then return N.PeerCount() end
    if not (GetNumDisplayChannels and GetChannelDisplayInfo) then return nil end
    for i = 1, GetNumDisplayChannels() do
        local name, _, _, _, count = GetChannelDisplayInfo(i)
        if type(name) == "string" and not secret(name) and string.lower(name) == string.lower(self.CHANNEL) then
            return count
        end
    end
end

function Share:Join()
    -- On the network the old channel is only noise: leave it (quietly).
    if net() then
        if self:ChannelId() and LeaveChannelByName then pcall(LeaveChannelByName, self.CHANNEL) end
        return
    end
    if not A.Get("market.share", true) or self:ChannelId() then return end
    if JoinTemporaryChannel then
        JoinTemporaryChannel(self.CHANNEL)
    elseif JoinChannelByName then
        JoinChannelByName(self.CHANNEL)
    end
end

function Share:Leave()
    if self:ChannelId() and LeaveChannelByName then LeaveChannelByName(self.CHANNEL) end
end

function Share:Apply()
    if A.Get("market.share", true) then self:Join() else self:Leave() end
end

------------------------------------------------------------------ Sending

local R = (Enum and Enum.SendAddonMessageResult) or {}
local R_OK = R.Success or 0
local R_THROTTLE, R_CHANNEL_THROTTLE = R.AddonMessageThrottle or 3, R.ChannelThrottle or 8
local R_OFFLINE = R.TargetOffline or 12

--- Send one message. Returns "ok", "throttled", "offline" or "failed".
local function send(payload, kind, target)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return "failed" end
    -- Never whisper something that can't be a player's name (core's check,
    -- Xaladin 11-08: a chat link cut up into a "name").
    local N = F.Net
    if kind == "WHISPER" and N and N.ValidName and not N.ValidName(target) then return "failed" end
    if kind == "WHISPER" then whispered[nameKey(target)] = GetTime() end
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, Share.PREFIX, payload, kind, target)
    if not ok then Share.stats.sendFailed = Share.stats.sendFailed + 1 return "failed" end
    -- Older clients return true/false; this one returns a result code.
    if res == nil or res == true or res == R_OK then return "ok" end
    if res == R_THROTTLE or res == R_CHANNEL_THROTTLE then
        Share.stats.throttled = Share.stats.throttled + 1
        return "throttled"
    end
    if res == R_OFFLINE then Share.stats.offline = Share.stats.offline + 1 return "offline" end
    Share.stats.sendFailed = Share.stats.sendFailed + 1
    return "failed"
end

local function toChannel(payload)
    local N = net()
    if N then
        if N:Broadcast("AH", payload) > 0 then return "ok" end
        return "failed"
    end
    local id = Share:ChannelId()
    if not id then return "failed" end
    return send(payload, "CHANNEL", tostring(id))
end

local function announce()
    local latest = Share.Latest()
    if not latest then return end
    local t = toServer(latest)
    if toChannel(table.concat({ "A", PROTO, bookId(), tostring(t), nonce }, "\t")) == "ok" then
        lastAnnounce = GetTime()
        Share.stats.announced = Share.stats.announced + 1
        say("announced prices from " .. date("%H:%M", latest))
    end
end

--- Announce what we hold, after a random wait, unless someone announced
--- prices at least as new meanwhile (then one announce is enough).
function Share.ScheduleAnnounce(maxWait)
    if announceQueued or pausedWhy() or not Share:Reachable() then return end
    local latest = Share.Latest()
    if not latest or time() - latest > ANNOUNCE_FRESH then return end
    announceQueued = true
    C_Timer.After(1 + math.random() * (maxWait or 8), function()
        announceQueued = false
        if pausedWhy() then return end
        local mine = toServer(Share.Latest())
        if GetTime() - heardBest.at < ANNOUNCE_QUIET and heardBest.t >= mine then return end
        if GetTime() - lastAnnounce < ANNOUNCE_GAP then return end
        announce()
    end)
end

local function query()
    if pausedWhy() or not Share:Reachable() then return end
    if GetTime() - lastQuery < FETCH_GAP then return end
    local latest = Share.Latest()
    if latest and time() - latest < 20 * 60 then return end
    lastQuery = GetTime()
    if toChannel(table.concat({ "Q", PROTO, bookId(), tostring(toServer(latest)), nonce }, "\t")) == "ok" then
        Share.stats.queried = Share.stats.queried + 1
        say("asked around for newer prices")
    end
end
Share.Query = query
Share.ToChannel = toChannel

------------------------------------------------------------------ Serving

--- The prices that changed since `since` (local time), packed and cut.
local function pack(since)
    local E = codec()
    if not E then return nil end
    local cutoff = time() - SHARE_MAX_AGE
    local list = {}
    for key, e in pairs(book().items) do
        local newest = math.max(e.t or 0, e.full or 0)
        if e.low and (e.t or 0) > cutoff and newest > since then
            list[#list + 1] = { key, e.low, e.rate or 0, e.qty or 0, toServer(e.t), e.full and toServer(e.full) or 0 }
        end
    end
    -- Disenchant corrections (items that don't disenchant by their level,
    -- found by someone's disenchant - Market.ItemBand) ride along, so one
    -- user's discovery protects everyone. Only itemID -> band.
    local de, nde = {}, 0
    for id, up in pairs(A.Market.ItemBandsToShare and A.Market.ItemBandsToShare() or {}) do
        if nde < 300 then de[#de + 1] = { id, up } nde = nde + 1 end
    end
    local dv = A.Market.VerifiedToShare and A.Market.VerifiedToShare() or {}
    if #list == 0 and nde == 0 and #dv == 0 then return {} end
    table.sort(list, function(a, b) return a[5] > b[5] end)
    for _ = 1, 4 do
        local ok, packed = pcall(function()
            return E.EncodeBase64(E.CompressString(E.SerializeCBOR({ v = PAYLOAD, book = bookId(), items = list, de = nde > 0 and de or nil, dv = #dv > 0 and dv or nil })))
        end)
        if not ok or not packed then return nil end
        if #packed <= MAX_CHUNKS * CHUNK then
            local pieces = {}
            for i = 1, #packed, CHUNK do pieces[#pieces + 1] = string.sub(packed, i, i + CHUNK - 1) end
            return pieces
        end
        -- Too much: keep the newest half and try again.
        for i = #list, math.floor(#list / 2) + 1, -1 do list[i] = nil end
    end
    return nil
end

local function serve(from, sinceServer)
    local s = Share.stats
    s.requests = s.requests + 1
    local t = GetTime()
    for i = #served, 1, -1 do if t - served[i] > SERVE_WINDOW then table.remove(served, i) end end
    local why = pausedWhy()
    if why or #served >= SERVE_MAX or #outgoing >= SERVE_AT_ONCE or muted(from) then
        s.declined = s.declined + 1
        send(table.concat({ "B", PROTO }, "\t"), "WHISPER", from)
        say("declined " .. from .. " (" .. (why or "busy") .. ")")
        return
    end
    local pieces = pack(toLocal(sinceServer))
    if not pieces then
        s.declined = s.declined + 1
        send(table.concat({ "B", PROTO }, "\t"), "WHISPER", from)
        return
    end
    if #pieces == 0 then
        -- Nothing newer than theirs: say so, so they ask someone else.
        send(table.concat({ "B", PROTO }, "\t"), "WHISPER", from)
        return
    end
    served[#served + 1] = t
    s.served = s.served + 1
    outgoing[#outgoing + 1] = { to = from, id = tostring(math.random(1000, 9999)), pieces = pieces, i = 1 }
    say(string.format("sending %s %d pieces", from, #pieces))
end

-- One piece every CHUNK_GAP, round the transfers.
local turn = 0
local sender = CreateFrame("Frame")
local acc = 0
sender:SetScript("OnUpdate", function(_, elapsed)
    if #outgoing == 0 then return end
    acc = acc + elapsed
    if acc < CHUNK_GAP then return end
    acc = 0
    if pausedWhy() then return end
    turn = turn % #outgoing + 1
    local x = outgoing[turn]
    local n = #x.pieces
    local res = send(table.concat({ "D", PROTO, x.id, tostring(x.i), tostring(n), x.pieces[x.i] }, "\t"), "WHISPER", x.to)
    if res == "ok" then
        Share.stats.piecesOut = Share.stats.piecesOut + 1
        x.i = x.i + 1
        if x.i > n then table.remove(outgoing, turn) end
    elseif res == "throttled" then
        acc = -1   -- wait a second, then the same piece again
    else
        say("stopped sending to " .. x.to .. " (" .. res .. ")")
        table.remove(outgoing, turn)
    end
end)

------------------------------------------------------------------ Fetching

local function fetchFrom(name, c)
    pending = { from = name, target = c.target, asked = GetTime(), last = GetTime(), pieces = {}, got = 0 }
    Share.stats.asked = Share.stats.asked + 1
    local res = send(table.concat({ "R", PROTO, bookId(), tostring(toServer(Share.Latest())) }, "\t"), "WHISPER", c.target)
    if res ~= "ok" then
        pending = nil
        failed[name] = GetTime()
        Share.stats.fetchFailed = Share.stats.fetchFailed + 1
        return
    end
    say("asked " .. c.target .. " for prices from " .. date("%H:%M", toLocal(c.t)))
end

--- The freshest announcer worth asking, or nil.
local function bestCandidate()
    local mine = Share.Latest()
    local mineS = mine and toServer(mine) or 0
    local t = GetTime()
    local bestName, best
    for name, c in pairs(candidates) do
        if t - c.at > CANDIDATE_FOR then
            candidates[name] = nil
        elseif not muted(name) and not (failed[name] and t - failed[name] < RETRY_GAP)
            and c.t > mineS + MIN_GAIN and (not best or c.t > best.t) then
            bestName, best = name, c
        end
    end
    return bestName, best
end

function Share.MaybeFetch()
    if pending or fetchQueued or pausedWhy() then return end
    if GetTime() - lastFetch < FETCH_GAP then return end
    if not bestCandidate() then return end
    fetchQueued = true
    -- A short random wait: when many hear one announce, they don't all ask
    -- at the same moment (and a newer announce may come meanwhile).
    C_Timer.After(1 + math.random() * 4, function()
        fetchQueued = false
        if pending or pausedWhy() then return end
        local name, c = bestCandidate()
        if name then fetchFrom(name, c) end
    end)
end

local function failFetch(why)
    local p = pending
    if not p then return end
    pending = nil
    failed[p.from] = GetTime()
    Share.stats.fetchFailed = Share.stats.fetchFailed + 1
    say("fetch from " .. p.target .. " failed (" .. why .. ")")
    C_Timer.After(2, Share.MaybeFetch)
end

--- Check every price first; a sender whose data is mostly refused is muted
--- and nothing of theirs is used.
local function merge(from, data)
    local s = Share.stats
    if type(data) ~= "table" or data.book ~= bookId() or type(data.items) ~= "table" then
        say("ignored data from " .. from .. " (another market)")
        return false
    end
    local b, nowL = book(), time()
    local good, bad = {}, 0
    local maxT = serverNow() + 300
    local minT = serverNow() - 48 * 3600
    for _, r in ipairs(data.items) do
        local key, low, rate, qty, t, full = r[1], r[2], r[3], r[4], r[5], r[6]
        local ok = type(key) == "string" and #key < 24 and key:match("^%d+[:%d%-]*$")
            and type(low) == "number" and low >= 1 and low <= MAX_PRICE
            and type(rate) == "number" and rate >= 0 and rate <= MAX_PRICE
            and type(qty) == "number" and qty >= 0 and qty <= MAX_QTY
            and type(t) == "number" and t <= maxT and t >= minT
            and type(full) == "number" and full <= maxT
        if ok then
            -- A going rate or lowest price far outside what this item has
            -- done for two weeks in your own scans (Market:Range).
            local lo, hi = A.Market:Range(key)
            if lo and hi then
                if rate > 0 and (rate > hi * RANGE_X or rate < lo / RANGE_X) then ok = false end
                if low > hi * RANGE_X or low < lo / RANGE_X then ok = false end
            end
        end
        if ok then good[#good + 1] = r else bad = bad + 1 end
    end
    s.itemsIn = s.itemsIn + #data.items
    s.refused = s.refused + bad
    if bad >= BAD_MIN and bad > BAD_SHARE * #data.items then
        local m = A.DB().shareMuted or {}
        A.DB().shareMuted = m
        m[nameKey(from)] = nowL + MUTE_FOR
        s.muted = s.muted + 1
        say(string.format("muted %s: %d of %d prices refused", from, bad, #data.items))
        return false
    end
    -- A plain price for an item that comes in suffixes is every suffix
    -- mixed (what copies before payload 2 send): never taken. Not counted
    -- against the sender - their scan did what it could.
    local suffixed = {}
    for _, r in ipairs(good) do
        local id = r[1]:match("^(%d+):%-?%d+$")
        if id then suffixed[tonumber(id)] = true end
    end
    local merged, latest = 0, b.latestFull
    for _, r in ipairs(good) do
        local key, low, rate, qty = r[1], r[2], r[3], r[4]
        local t, full = toLocal(r[5]), r[6] > 0 and toLocal(r[6]) or nil
        local plainId = tonumber(key:match("^(%d+)$"))
        local mixed = plainId and (suffixed[plainId] or (A.HasSuffixes and A.HasSuffixes(plainId)))
        if not mixed then
            local e = b.items[key]
            local changed = false
            if not e or not e.t or t > e.t then
                e = e or {}
                -- MONEY SAFETY (2.8.7): your own price stays apart, so the
                -- sniper still buys by yours (Market.OwnLow, Market:BuyLow).
                if e.low and (e.src == nil or e.src == "Auctionator") then e.oLow, e.oT = e.low, e.t end
                e.low, e.qty, e.t, e.src = low, qty, t, from
                b.items[key] = e
                if A.Market.NoteSuffixKey then A.Market.NoteSuffixKey(b, key) end
                changed = true
            end
            if full and rate > 0 and (not e.full or full > e.full) then
                -- (rsrc: this going rate is shared - your own stays in
                -- cheapRate; the day it notes is marked shared.)
                e.rate, e.full, e.rsrc = rate, full, from
                A.Market.NoteDay(b, key, rate, nil, true)
                if not latest or full > latest then latest = full end
                changed = true
            end
            if changed then merged = merged + 1 end
        end
    end
    b.latestFull = latest
    s.merged = s.merged + merged
    -- Disenchant corrections: each checked against the item's level first
    -- (Market.TakeSharedBand); yours always win, and the sniper never pays
    -- more because of one (Market.UsesSharedBand).
    if type(data.de) == "table" and A.Market.TakeSharedBand then
        local took = 0
        for i, r in ipairs(data.de) do
            if i > 300 then break end
            if type(r) == "table" and A.Market.TakeSharedBand(r[1], r[2], from, data.v) then took = took + 1 end
        end
        if took > 0 then say(string.format("took %d disenchant corrections from %s", took, from)) end
    end
    -- Verified disenchant tables (after the corrections: a verification is
    -- for the band you'd price the item at). One user's word is noted; two
    -- different users agreeing is SHOWN as verified (Market.DEVerified),
    -- but never lets the sniper buy: DE SAFETY counts only your own
    -- disenchants and Classic's records (Market.DEVerifiedForBuy, 2.8.7).
    if type(data.dv) == "table" and A.Market.TakeSharedVerified then
        local took = 0
        for i, r in ipairs(data.dv) do
            if i > 500 then break end
            if type(r) == "table" and A.Market.TakeSharedVerified(r[1], r[2], from) then took = took + 1 end
        end
        if took > 0 then say(string.format("took %d verified disenchant tables from %s", took, from)) end
    end
    say(string.format("got %d prices from %s (%d newer than yours, %d refused)", #data.items, from, merged, bad))
    if merged > 0 then A:Fire("MARKET_SHARED", from, merged) end
    return true
end
Share.Merge, Share.BookId = merge, bookId   -- (tests)

--- Mute a user for a week (nothing of theirs is used) - Market.lua's
--- disenchant learning, when they were proved wrong twice.
function Share.Mute(name, why)
    local m = A.DB().shareMuted or {}
    A.DB().shareMuted = m
    m[nameKey(name)] = time() + MUTE_FOR
    Share.stats.muted = (Share.stats.muted or 0) + 1
    say("muted " .. tostring(name) .. (why and (": " .. why) or ""))
end

local function finishFetch()
    local p = pending
    pending = nil
    local E = codec()
    if not E then return end
    local ok, data = pcall(function()
        return E.DeserializeCBOR(E.DecompressString(E.DecodeBase64(table.concat(p.pieces))))
    end)
    if not ok then
        failed[p.from] = GetTime()
        Share.stats.fetchFailed = Share.stats.fetchFailed + 1
        say("couldn't read the data from " .. p.target)
        return
    end
    Share.stats.fetched = Share.stats.fetched + 1
    A:Fire("SHARE_TRANSFER", p.n or p.got, GetTime() - p.asked)   -- (Usage.lua)
    if not merge(p.target, data) then
        -- Refused (muted, or another market): try someone else soon.
        failed[p.from] = GetTime()
        C_Timer.After(2, Share.MaybeFetch)
        return
    end
    lastFetch = GetTime()
    Share.lastFrom, Share.lastAt = p.target, time()
    -- We hold fresh prices now: others may want them.
    Share.ScheduleAnnounce(15)
end

------------------------------------------------------------------ Receiving

function Share:OnMessage(prefix, text, channel, from)
    if prefix ~= self.PREFIX or secret(text) or secret(from) or type(text) ~= "string" then return end
    if not A.Get("market.share", true) then return end
    local kind, proto, a, b, c, d = string.match(text, "^(%u)\t([^\t]*)\t?([^\t]*)\t?([^\t]*)\t?([^\t]*)\t?(.*)$")
    if not kind or proto ~= PROTO then return end
    local who = nameKey(from)
    local s = self.stats

    if kind == "A" or kind == "Q" then
        if channel ~= "CHANNEL" or c == nonce or a ~= bookId() then return end
        local t = tonumber(b) or 0
        peers[who] = GetTime()
        if kind == "A" then
            s.announcesHeard = s.announcesHeard + 1
            if t >= heardBest.t or GetTime() - heardBest.at > ANNOUNCE_QUIET then
                heardBest.t, heardBest.at = t, GetTime()
            end
            if not muted(from) then
                candidates[who] = { target = from, t = t, at = GetTime() }
                self.MaybeFetch()
            end
        else
            s.queriesHeard = s.queriesHeard + 1
            local mine = self.Latest()
            if mine and toServer(mine) > t + MIN_GAIN then self.ScheduleAnnounce(8) end
        end
    elseif kind == "R" then
        if channel ~= "WHISPER" or a ~= bookId() then return end
        serve(from, tonumber(b) or 0)
    elseif kind == "B" then
        if channel ~= "WHISPER" then return end
        s.busyHeard = s.busyHeard + 1
        if pending and pending.from == who then failFetch("busy") end
    elseif kind == "D" then
        if channel ~= "WHISPER" then return end
        local p = pending
        if not p or p.from ~= who then s.unsolicited = s.unsolicited + 1 return end
        local id, i, n = a, tonumber(b), tonumber(c)
        if not (i and n and n >= 1 and n <= MAX_CHUNKS and i >= 1 and i <= n) then return end
        p.id = p.id or id
        if id ~= p.id then return end
        p.n = p.n or n
        p.last = GetTime()
        if not p.pieces[i] then
            p.pieces[i] = d
            p.got = p.got + 1
            s.piecesIn = s.piecesIn + 1
        end
        if p.got >= p.n then finishFetch() end
    end
end

-- Watchdog: a transfer that went quiet, or a request nobody answered.
C_Timer.NewTicker(1, function()
    local p = pending
    if not p then return end
    local t = GetTime()
    if p.got == 0 and t - p.asked > REQUEST_WAIT then
        failFetch("no answer")
    elseif p.got > 0 and t - p.last > SILENCE then
        failFetch("went quiet")
    end
end)

------------------------------------------------------------------ Status

--- Other users heard in the last hour.
function Share.PeersHeard()
    local t, n = GetTime(), 0
    for _, at in pairs(peers) do if t - at < 3600 then n = n + 1 end end
    return n
end

function Share:Status()
    local s, t = self.stats, GetTime()
    local np = 0
    for name, at in pairs(peers) do
        if t - at < 3600 then np = np + 1 else peers[name] = nil end
    end
    local latest = self.Latest()
    local lines = {}
    local why = pausedWhy()
    local id = self:ChannelId()
    if net() then
        lines[#lines + 1] = string.format("%s; network: %d other users known; %d heard in the last hour (/ff net for more)",
            why and ("paused - " .. why) or "on", self:Members() or 0, np)
    else
        lines[#lines + 1] = string.format("%s; channel %s%s; %d other users heard in the last hour",
            why and ("paused - " .. why) or "on",
            id and ("joined (/" .. id .. ")") or "not joined",
            self:Members() and (", " .. self:Members() .. " members") or "", np)
    end
    lines[#lines + 1] = string.format("your prices: newest scan %s; sharing works %s",
        latest and date("%H:%M", latest) or "none yet",
        codec() and "(packing available)" or "|cffff5555(no packing on this client)|r")
    lines[#lines + 1] = string.format("heard %d announces, %d queries; sent %d announces, %d queries",
        s.announcesHeard, s.queriesHeard, s.announced, s.queried)
    lines[#lines + 1] = string.format("fetched %d of %d asked (%d failed, %d busy) - %d prices in, %d used, %d refused, %d senders muted",
        s.fetched, s.asked, s.fetchFailed, s.busyHeard, s.itemsIn, s.merged, s.refused, s.muted)
    lines[#lines + 1] = string.format("served %d of %d requests (%d declined); pieces %d out, %d in; throttled %d, offline %d, send errors %d",
        s.served, s.requests, s.declined, s.piecesOut, s.piecesIn, s.throttled, s.offline, s.sendFailed)
    if pending then
        lines[#lines + 1] = string.format("receiving from %s: %d of %s pieces", pending.target, pending.got, pending.n or "?")
    end
    if #outgoing > 0 then lines[#lines + 1] = "sending to " .. #outgoing .. " now" end
    if self.lastFrom then
        lines[#lines + 1] = string.format("last fetch: from %s at %s", self.lastFrom, date("%H:%M", self.lastAt))
    end
    return lines
end

------------------------------------------------------------------ Wiring

-- Our channel never shows in chat: join/leave notices or anything typed in it.
local function hideChannel(_, _, _, _, _, _, _, _, _, _, baseName)
    return type(baseName) == "string" and not secret(baseName)
        and string.lower(baseName) == string.lower(Share.CHANNEL)
end

-- "No player named X is currently playing." for someone we just whispered
-- (they logged off between announcing and our request): not shown.
local notFound
local function hideOffline(_, _, msg)
    if type(msg) ~= "string" or secret(msg) then return false end
    if not notFound then
        local fmt = ERR_CHAT_PLAYER_NOT_FOUND_S or "No player named '%s' is currently playing."
        notFound = "^" .. fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
    end
    local name = msg:match(notFound)
    local at = name and whispered[nameKey(name)]
    return at ~= nil and GetTime() - at < 20
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "CHAT_MSG_ADDON", "PLAYER_ENTERING_WORLD" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_ADDON" then
        Share:OnMessage(...)
    else
        -- Join after the game's own channels (and the LFG board's).
        C_Timer.After(10, function() Share:Join() end)
        C_Timer.After(30, query)
    end
end)

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    C_ChatInfo.RegisterAddonMessagePrefix(Share.PREFIX)
end
-- Announces, queries (and the author's survey) arrive over the network as
-- if from the old channel; requests and data stay plain whispers.
if net() then
    net():Register("AH", function(payload, origin)
        Share:OnMessage(Share.PREFIX, payload, "CHANNEL", origin)
        if A.Usage and A.Usage.OnAddon then A.Usage.OnAddon(Share.PREFIX, payload, "CHANNEL", origin) end
    end)
end
do
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
    if add then
        for _, e in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER",
            "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE" }) do
            add(e, hideChannel)
        end
        add("CHAT_MSG_SYSTEM", hideOffline)
    end
end

-- Our own full scan finished: tell the others.
A:On("MARKET_UPDATED", function()
    book().latestFull = A.DB().lastFullScan or time()
    Share.ScheduleAnnounce(5)
end)
-- Opening the auction house with old prices: ask around.
-- (Not when our own scan is about to run: it'll be newer than anyone's.)
A:On("OPENED", function()
    if A.Get("market.autoScan", true) and A.Market:NextScanIn() == 0 then return end
    C_Timer.After(5, query)
end)
A:On("SETTINGS", function(path)
    if path == "market.share" or path == nil then Share:Apply() end
end)

-- Rejoin if the server dropped us; re-announce fresh prices for newcomers.
C_Timer.NewTicker(60, function()
    Share:Join()
    local cutoff = GetTime() - 120
    for name, at in pairs(whispered) do if at < cutoff then whispered[name] = nil end end
    if GetTime() - lastAnnounce > ANNOUNCE_EVERY then Share.ScheduleAnnounce(30) end
    -- Nobody known at login: ask once the network has found someone.
    if Share.stats.queried == 0 then query() end
    Share.MaybeFetch()
end)
