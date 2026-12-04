--[[---------------------------------------------------------------------------
    ForeverForge Auction - Usage.lua

    How the addon performs on real clients, so the speed limits in Share.lua
    and the sniper's timings can be tuned from facts as more people use it.

    Kept on your computer: lifetime counters (account-wide, saved at logout
    or /reload) - price sharing, the sniper, searches, full scans. Numbers
    only: no gold, items, bags or other characters.

    Sent only when asked: the addon's author (a character whose first name
    is Walord) can ask on the price-sharing channel. Each copy answers at
    most once every 10 minutes, after a random wait of up to 2 minutes, and
    only a sample of copies answers when the channel is big - so the author
    gets a few dozen whispers, never a flood. Switch it off in Settings »
    Auction » Tooltip & prices ("Answer the author's usage survey").

    The author's characters run the survey by themselves (2-3 minutes after
    login, then every 3 hours); answers are kept 14 days.
    "/ffah stats" shows your own numbers (and, on Walord, asks for a survey);
    "/ffah stats show" (Walord) sums up the answers.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction

local Usage = {}
A.Usage = Usage

local AUTHOR = "walord"        -- first name allowed to ask for a survey
local PROTO = "1"
local REPLY_GAP = 10 * 60      -- one answer per copy per this long
local REPLY_SPREAD = 120       -- answers spread over this many seconds
local SAMPLE_TARGET = 60       -- about this many answers per survey
local PIECE = 200
local COLLECT_FOR = 10 * 60
local AUTO_FIRST = 150         -- the author's survey: this long after login...
local AUTO_EVERY = 3 * 3600    -- ...then this often while online
local KEEP_REPORTS = 14 * 86400

------------------------------------------------------------------ Storage

local function blank()
    return {
        since = time(), sessions = 0,
        share = {}, transfers = { n = 0, pieces = 0, maxPieces = 0, secs = 0, maxSecs = 0 },
        peaks = { peers = 0, members = 0 },
        sniper = { runs = 0, bought = 0, missed = 0, timeouts = 0, answers = 0, answerSum = 0 },
        search = { sent = 0, refreshed = 0, cached = 0, answered = 0, answerTime = 0, timedOut = 0 },
        scans = { n = 0, secs = 0, items = 0 },
        busyOverrides = 0,
    }
end

function Usage.DB()
    local db = A.DB()
    if type(db.usage) ~= "table" then db.usage = blank() end
    local u = db.usage
    for k, v in pairs(blank()) do if u[k] == nil then u[k] = v end end
    return u
end

local function add(into, from)
    for k, v in pairs(from or {}) do
        if type(v) == "number" then into[k] = (into[k] or 0) + v end
    end
end

------------------------------------------------------------------ Counting

A:On("SNIPER_RUN_DONE", function(st)
    local s = Usage.DB().sniper
    s.runs = s.runs + 1
    s.bought = s.bought + (st.bought or 0)
    s.missed = s.missed + (st.missed or 0)
    s.timeouts = s.timeouts + (st.timeouts or 0)
    s.answers = s.answers + (st.answers or 0)
    s.answerSum = s.answerSum + (st.answer or 0)
end)

A:On("SEARCH_STATS", function(st) add(Usage.DB().search, st) end)

A:On("SHARE_TRANSFER", function(pieces, secs)
    local t = Usage.DB().transfers
    t.n = t.n + 1
    t.pieces = t.pieces + (pieces or 0)
    t.secs = t.secs + (secs or 0)
    t.maxPieces = math.max(t.maxPieces, pieces or 0)
    t.maxSecs = math.max(t.maxSecs, secs or 0)
end)

A:On("MARKET_UPDATED", function()
    local s = Usage.DB().scans
    s.n = s.n + 1
    s.secs = s.secs + (A.Market.lastScanSecs or 0)
    s.items = A.Market.lastScanItems or s.items
end)

local function notePeaks()
    local p = Usage.DB().peaks
    p.peers = math.max(p.peers, A.Share.PeersHeard() or 0)
    local m = A.Share:Members()
    if type(m) == "number" then p.members = math.max(p.members, m) end
end

-- Logout or /reload: fold this session's counters in (the game saves right
-- after this event).
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGOUT")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        local u = Usage.DB()
        u.sessions = u.sessions + 1
        return
    end
    local u = Usage.DB()
    add(u.share, A.Share.stats)
    add(u.search, A.Search.stats)
    u.busyOverrides = u.busyOverrides + (A.throttleForced or 0)
    notePeaks()
end)
C_Timer.NewTicker(300, notePeaks)

------------------------------------------------------------------ Snapshot

--- Lifetime plus this session (not folded in until logout), as short keys.
function Usage.Snapshot()
    local u = Usage.DB()
    local sh = {}
    add(sh, u.share); add(sh, A.Share.stats)
    local q = {}
    add(q, u.search); add(q, A.Search.stats)
    local t, s, sc = u.transfers, u.sniper, u.scans
    local build = select(2, GetBuildInfo and GetBuildInfo())
    local function avg(sum, n, mul) return n > 0 and math.floor(sum / n * (mul or 1) + 0.5) or 0 end
    return {
        av = A.VERSION or "?", cv = F.VERSION or "?", b = build or "?",
        d = math.floor((time() - (u.since or time())) / 86400), se = u.sessions,
        on = A.Get("market.share", true) and 1 or 0,
        an = sh.announced or 0, ah = sh.announcesHeard or 0,
        as = sh.asked or 0, fe = sh.fetched or 0, ff = sh.fetchFailed or 0, bz = sh.busyHeard or 0,
        sv = sh.served or 0, dc = sh.declined or 0, po = sh.piecesOut or 0, pi = sh.piecesIn or 0,
        th = sh.throttled or 0, of = sh.offline or 0, er = sh.sendFailed or 0,
        mg = sh.merged or 0, rf = sh.refused or 0, mu = sh.muted or 0,
        tn = t.n, tp = avg(t.pieces, t.n), tx = t.maxPieces, ts = avg(t.secs, t.n), tm = math.floor(t.maxSecs + 0.5),
        pk = math.max(u.peaks.peers, A.Share.PeersHeard() or 0), mb = u.peaks.members,
        sr = s.runs, sb = s.bought, sm = s.missed, st = s.timeouts, sa = avg(s.answerSum, s.answers, 1000),
        qn = q.sent or 0, qr = q.refreshed or 0, qa = avg(q.answerTime or 0, q.answered or 0, 1000), qt = q.timedOut or 0,
        bo = u.busyOverrides + (A.throttleForced or 0),
        sc = sc.n, ss = avg(sc.secs, sc.n), si = sc.items,
    }
end

local ORDER = { "av", "cv", "b", "d", "se", "on", "an", "ah", "as", "fe", "ff", "bz", "sv", "dc", "po", "pi",
    "th", "of", "er", "mg", "rf", "mu", "tn", "tp", "tx", "ts", "tm", "pk", "mb", "sr", "sb", "sm", "st", "sa",
    "qn", "qr", "qa", "qt", "bo", "sc", "ss", "si" }

local function encode(snap)
    local parts = {}
    for _, k in ipairs(ORDER) do
        local v = tostring(snap[k] or 0):gsub("[;=\t]", "")
        parts[#parts + 1] = k .. "=" .. v
    end
    return table.concat(parts, ";")
end

local function decode(text)
    local out = {}
    for k, v in string.gmatch(text or "", "([%a]+)=([^;]*)") do out[k] = tonumber(v) or v end
    return out
end

------------------------------------------------------------------ Survey

local function firstName(name)
    return string.lower((tostring(name or ""):gsub("%-.*$", ""):match("^%s*(%S+)") or ""))
end
local function isAuthor(name) return firstName(name) == AUTHOR end
local function secret(v) return issecretvalue and issecretvalue(v) or false end

local lastReply = -1e9
local answered = {}      -- qid -> true
local myQuery            -- { qid, at }
local incoming = {}      -- sender .. qid -> { n, parts, got }

local function send(payload, kind, target)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return false end
    local ok = pcall(C_ChatInfo.SendAddonMessage, A.Share.PREFIX, payload, kind, target)
    return ok
end

--- Our numbers, in whispers of PIECE characters, to whoever asked.
local function reply(to, qid)
    local text = encode(Usage.Snapshot())
    local n = math.ceil(#text / PIECE)
    for i = 1, n do
        send(table.concat({ "T", PROTO, qid, tostring(i), tostring(n), string.sub(text, (i - 1) * PIECE + 1, i * PIECE) }, "\t"),
            "WHISPER", to)
    end
end

local function onQuery(from, qid, p)
    if not A.Get("share.survey", true) or not A.Get("market.share", true) then return end
    if not isAuthor(from) or answered[qid] then return end
    answered[qid] = true
    if GetTime() - lastReply < REPLY_GAP then return end
    if math.random() > (tonumber(p) or 1) then return end
    lastReply = GetTime()
    C_Timer.After(5 + math.random() * REPLY_SPREAD, function()
        if A.Share.PausedWhy() then return end
        reply(from, qid)
    end)
end

local function onReply(from, qid, i, n, text)
    if not (myQuery and myQuery.qid == qid and GetTime() - myQuery.at < COLLECT_FOR) then return end
    i, n = tonumber(i), tonumber(n)
    if not (i and n and n >= 1 and n <= 4 and i >= 1 and i <= n) then return end
    local key = string.lower(from) .. "\n" .. qid
    local r = incoming[key] or { n = n, parts = {}, got = 0 }
    incoming[key] = r
    if not r.parts[i] then r.parts[i] = text r.got = r.got + 1 end
    if r.got < r.n then return end
    incoming[key] = nil
    local db = A.DB()
    db.usageReports = db.usageReports or {}
    db.usageReports[string.lower((from:gsub("%-.*$", "")))] = { at = time(), data = decode(table.concat(r.parts)) }
    Usage.repliesThisQuery = (Usage.repliesThisQuery or 0) + 1
end

--- One addon message (also called by Share for the network's copies).
function Usage.OnAddon(prefix, text, channel, from)
    if prefix ~= A.Share.PREFIX or type(text) ~= "string" or secret(text) or secret(from) then return end
    local kind, proto, a, b, c, d = string.match(text, "^(%u)\t([^\t]*)\t?([^\t]*)\t?([^\t]*)\t?([^\t]*)\t?(.*)$")
    if proto ~= PROTO then return end
    if kind == "S" and channel == "CHANNEL" then
        onQuery(from, a, b)
    elseif kind == "T" and channel == "WHISPER" then
        onReply(from, a, b, c, d)
    end
end
local listener = CreateFrame("Frame")
listener:RegisterEvent("CHAT_MSG_ADDON")
listener:SetScript("OnEvent", function(_, _, ...) Usage.OnAddon(...) end)

--- Walord only: ask the channel. Returns a message for the chat frame.
function Usage.Ask()
    if not isAuthor(F.CharacterName and F.CharacterName() or UnitName("player")) then
        return "only the addon's author can ask for a survey."
    end
    local id = A.Share:ChannelId()
    if not A.Share:Reachable() then return "nobody to ask yet (is sharing on?)." end
    local members = A.Share:Members()
    local p = (type(members) == "number" and members > SAMPLE_TARGET) and (SAMPLE_TARGET / members) or 1
    local qid = tostring(math.random(10000, 99999))
    myQuery = { qid = qid, at = GetTime() }
    Usage.repliesThisQuery = 0
    local text = table.concat({ "S", PROTO, qid, string.format("%.3f", p) }, "\t")
    if A.Share.Net() then A.Share.ToChannel(text) else send(text, "CHANNEL", tostring(id)) end
    return string.format("survey %s sent to %s members (each answers with chance %.0f%%). Answers arrive over about 2 minutes - then /ffah stats show.",
        qid, members and tostring(members) or "the", p * 100)
end

-- The author's characters run the survey by themselves: a while after login
-- (once the channel is joined), then every few hours. Answers are saved at
-- logout like everything else - nothing to type.
local function autoAsk()
    if not isAuthor(F.CharacterName and F.CharacterName() or UnitName("player")) then return end
    if not A.Get("market.share", true) or A.Share.PausedWhy() or not A.Share:Reachable() then return end
    Usage.lastAuto = time()
    Usage.Ask()
end

local auto = CreateFrame("Frame")
auto:RegisterEvent("PLAYER_LOGIN")
auto:SetScript("OnEvent", function()
    -- Old answers out.
    local reps = A.DB().usageReports
    if reps then
        for k, r in pairs(reps) do
            if type(r) ~= "table" or (r.at or 0) < time() - KEEP_REPORTS then reps[k] = nil end
        end
    end
    C_Timer.After(AUTO_FIRST, autoAsk)
    C_Timer.NewTicker(AUTO_EVERY, autoAsk)
end)

--- Walord: what the answers say (last 24 hours).
function Usage.Report()
    local reps = A.DB().usageReports or {}
    local cutoff = time() - 86400
    local n, versions, sum, max = 0, {}, {}, {}
    for _, r in pairs(reps) do
        if r.at > cutoff and type(r.data) == "table" then
            n = n + 1
            local v = tostring(r.data.av or "?")
            versions[v] = (versions[v] or 0) + 1
            for k, x in pairs(r.data) do
                if type(x) == "number" then
                    sum[k] = (sum[k] or 0) + x
                    max[k] = math.max(max[k] or x, x)
                end
            end
        end
    end
    if n == 0 then return { "no survey answers in the last 24 hours." } end
    local vs = {}
    for v, c in pairs(versions) do vs[#vs + 1] = v .. " x" .. c end
    local function avg(k) return n > 0 and (sum[k] or 0) / n or 0 end
    return {
        string.format("%d answers (this survey: %d). Versions: %s", n, Usage.repliesThisQuery or 0, table.concat(vs, ", ")),
        string.format("sharing: fetched %d, failed %d, busy %d; served %d, declined %d; throttled %d, offline %d, errors %d",
            sum.fe or 0, sum.ff or 0, sum.bz or 0, sum.sv or 0, sum.dc or 0, sum.th or 0, sum.of or 0, sum.er or 0),
        string.format("transfers: avg %.0f pieces / %.0f s, biggest %d pieces, slowest %d s; refused %d, muted %d",
            avg("tp"), avg("ts"), max.tx or 0, max.tm or 0, sum.rf or 0, sum.mu or 0),
        string.format("peak users heard %d, channel members %d", max.pk or 0, max.mb or 0),
        string.format("sniper: %d runs, %d bought, %d missed, %d no answer, avg answer %.0f ms; searches avg %.0f ms, %d no answer",
            sum.sr or 0, sum.sb or 0, sum.sm or 0, sum.st or 0, avg("sa"), avg("qa"), sum.qt or 0),
        string.format("scans: %d, avg %.0f s, %.0f items", sum.sc or 0, avg("ss"), avg("si")),
    }
end

--- Your own numbers, for "/ffah stats".
function Usage.Mine()
    local s = Usage.Snapshot()
    return {
        string.format("since %d days, %d sessions; sharing %s", s.d, s.se, s.on == 1 and "on" or "off"),
        string.format("sharing: fetched %d of %d (failed %d), served %d (declined %d), transfers avg %d pieces / %d s, throttled %d, refused %d",
            s.fe, s.as, s.ff, s.sv, s.dc, s.tp, s.ts, s.th, s.rf),
        string.format("sniper: %d runs, %d bought, %d missed, avg answer %d ms; searches avg %d ms; scans %d (avg %d s)",
            s.sr, s.sb, s.sm, s.sa, s.qa, s.sc, s.ss),
    }
end

Usage.Encode, Usage.Decode = encode, decode
