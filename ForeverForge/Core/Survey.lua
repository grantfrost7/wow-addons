--[[---------------------------------------------------------------------------
    ForeverForge - Core/Survey.lua

    "Mapping Forever" (Walord, 10-06/10-07). While people play, ForeverForge
    notes facts about the game world - quest givers, objectives, rewards,
    drops, vendors, trainers, flight paths (Core/SurveyRecord.lua does the
    noticing). This file keeps those facts and hands them to Walord's
    collector character; cleaned data comes back to everyone in the next
    day's update (generated Lua data files, like Core/NoDisenchant.lua).
    Later it feeds our own quest helper, drop rates in tooltips and a loot
    browser. Nothing from Questie: everything comes from Forever itself.

    DORMANT until S.READY is true: nothing is recorded, sent or shown, and
    the setting isn't on the settings page. "/forge survey dev on" turns it
    on for one account (Walord's own testing, test builds).

    Privacy: facts are world facts only - no player names, character GUIDs,
    player realms or chat. A random per-install token is the only "who"
    (so the same fact from two installs counts as two reporters). Turning
    the setting off stops recording and deletes anything waiting.

    Hub and spoke, no player-to-player sync. A client with something
    waiting whispers (hidden addon message, prefix FFSurvey) a collector of
    its faction ~60 s after login and every ~5 min; the "No player named"
    line for an offline collector is hidden. Records are separated by \030,
    fields by \031, at most 245 bytes a message:

        client     H count proto epoch token core    hello
        collector  G                                 go
        client     B batchId / E eid ... / facts      one batch (stop-and-wait)
        collector  A batchId                         ack: those facts are kept
        collector  S                                 stop (busy / wrong epoch)
        client     D                                 done (nothing left)

    1.5 s between batches; an ack missing for 8 s sends the batch once more
    (same id - the collector re-acks without counting it twice), then the
    session ends; at most 400 batches a session; never in a fight or an
    instance (addon whispers are locked there: result 11).

    Facts carry the id of the "envelope" they were seen under (build,
    hardcore, experience preset, faction, race, class, level, day,
    holidays). A batch sends each envelope once per session before the
    first fact that uses it.

    Storage (ForeverForgeSurveyDB, account-wide):
        epoch       "beta" / "live" - beta data is wiped on the first login
                    on/after launch (GetServerTime() >= S.LAUNCH); beta data
                    is for testing the pipeline only, never shipped
        token       random, made per epoch
        pending     FIFO of fact strings ("eid\031type\031..."), capped
        ph          pending's dedupe hashes, same order (false: a count)
        pset        hash -> true for what's pending
        sent        hash -> day delivered, capped
        tally       counted facts (loot per corpse...) -> "C" facts with
                    the count when a delivery starts
        env         envelopes still referenced by pending facts
        stats       what happened, for /forge survey

        F.Survey.Record(type, fields, perEnvelope)   a fact (deduped)
        F.Survey.Count(type, fields, n)              a counted fact
        F.Survey.Recording()                         record anything now?
        F.Survey.Recent(key)                         seen this key lately?

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local S = {}
F.Survey = S

S.READY = false                  -- flip to ship: notice, setting, recording for everyone
S.PREFIX = "FFSurvey"
S.PROTO = 1
S.LAUNCH = 1793750400            -- 2026-11-04 00:00 UTC: beta data wiped on first login after
-- Before launch: per-realm names (a same-named stranger on another realm
-- would get the hello - harmless, facts only go after a G) and the Horde
-- ones. Ask Walord.
S.COLLECTORS = {
    Alliance = { "Walord Killshot" },
    Horde = {},
}

local PENDING_MAX = 6000
local SENT_MAX = 40000
local SENT_KEEP = 36000          -- trimmed down to this, oldest days first
local MSG_MAX = 245
local FACT_MAX = 200
local GAP = 1.5
local ACK_TIMEOUT = 8
local HELLO_TIMEOUT = 10
local FIRST_TRY = 60
local RETRY = 300
local SESSION_BATCHES = 400
local RS, FS = "\030", "\031"

local DB
local log = {}
S.log = log

local function trace(text)
    log[#log + 1] = date("%H:%M:%S") .. "  " .. text
    if #log > 40 then table.remove(log, 1) end
end
S.Trace = trace

-- This client can hide values from addons ("secret" values): comparing or
-- joining one is an error, so each is checked first.
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

local function store() return F.Config and F.Config:GetStore("core") end

local function now() return GetTime() end

--------------------------------------------------------------- Switches

local function db()
    if DB then return DB end
    if type(ForeverForgeSurveyDB) ~= "table" then ForeverForgeSurveyDB = {} end
    DB = ForeverForgeSurveyDB
    DB.v = 1
    DB.pending = DB.pending or {}
    DB.ph = DB.ph or {}
    DB.pset = DB.pset or {}
    DB.sent = DB.sent or {}
    DB.sentN = DB.sentN or 0
    DB.tally = DB.tally or {}
    DB.env = DB.env or {}
    DB.envN = DB.envN or 0
    DB.stats = DB.stats or {}
    -- pending and ph must line up; if they don't (an old file), rebuild.
    if #DB.ph ~= #DB.pending then
        DB.ph, DB.pset = {}, {}
        for i = 1, #DB.pending do DB.ph[i] = false end
    end
    return DB
end
S.DB = db

--- On for this account? (S.READY, or the dev flag while it isn't.)
function S.Live()
    return S.READY or (db().dev == true)
end

--- The "Help map WoW Forever" setting (account-wide; default on).
function S.Sharing()
    local s = store()
    if not s then return false end
    return s:Get("survey.share", true) ~= false
end

--- Should anything be recorded right now?
function S.Recording()
    return S.ready == true and S.Live() and S.Sharing()
end

local function stat(key, n)
    local st = db().stats
    st[key] = (st[key] or 0) + (n or 1)
end

--------------------------------------------------------------- Time / epoch

local function serverTime()
    local ok, t = pcall(GetServerTime)
    if ok and type(t) == "number" and not secret(t) then return t end
    return time()
end

local function today() return math.floor(serverTime() / 86400) end

function S.Epoch() return serverTime() >= S.LAUNCH and "live" or "beta" end

local function newToken()
    local chars = "abcdefghijklmnopqrstuvwxyz0123456789"
    local t = {}
    for i = 1, 12 do
        local n = math.random(1, #chars)
        t[i] = chars:sub(n, n)
    end
    return table.concat(t)
end

local wipe   -- below (needs the session)

local function checkEpoch()
    local d = db()
    local e = S.Epoch()
    if d.epoch ~= e then
        -- Beta facts never reach launch (new starting zones expected).
        if d.epoch then trace("new epoch " .. tostring(d.epoch) .. " -> " .. e .. ": everything wiped") end
        wipe(true)
        d.epoch = e
        d.token = newToken()
        d.stats = { since = date("%Y-%m-%d") }
    end
    d.token = d.token or newToken()
end

--------------------------------------------------------------- Hashing

-- djb2 over the bytes, 32 bits. Plenty for "have we seen this before".
local function hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return h
end
S.Hash = hash

local function trimSent()
    local d = db()
    if d.sentN <= SENT_MAX then return end
    local days = {}
    for _, day in pairs(d.sent) do days[day] = (days[day] or 0) + 1 end
    local order = {}
    for day in pairs(days) do order[#order + 1] = day end
    table.sort(order)
    local drop, cut = d.sentN - SENT_KEEP, nil
    for _, day in ipairs(order) do
        if drop <= 0 then break end
        drop = drop - days[day]
        cut = day
    end
    if not cut then return end
    local n = 0
    for h, day in pairs(d.sent) do
        if day <= cut then d.sent[h] = nil else n = n + 1 end
    end
    d.sentN = n
end

--------------------------------------------------------------- Envelope

local function value(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or secret(v) then return nil end
    return v
end

-- The second return of a call (UnitRace / UnitClass: the file name, the
-- same in every language).
local function second(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, _, v = pcall(fn, ...)
    if not ok or secret(v) then return nil end
    return v
end

local function holidays()
    if not (C_Calendar and C_DateAndTime and C_Calendar.GetNumDayEvents) then return "" end
    local cur = value(C_DateAndTime.GetCurrentCalendarTime)
    if type(cur) ~= "table" or type(cur.monthDay) ~= "number" then return "" end
    local n = value(C_Calendar.GetNumDayEvents, 0, cur.monthDay)
    if type(n) ~= "number" then return "" end
    local ids = {}
    for i = 1, math.min(n, 20) do
        local e = value(C_Calendar.GetDayEvent, 0, cur.monthDay, i)
        if type(e) == "table" and e.calendarType == "HOLIDAY" and type(e.eventID) == "number" then
            ids[#ids + 1] = e.eventID
        end
    end
    table.sort(ids)
    return table.concat(ids, ",")
end

S.holidays = ""

local function str(v) return (type(v) == "string" or type(v) == "number") and tostring(v) or "" end

-- What a fact was seen under. The second return leaves out the day, so a
-- per-envelope fact (quest offered to this race/class/level) isn't new
-- again every day.
local function envelope()
    local ok, version, build = pcall(GetBuildInfo)
    local b = ""
    if ok and not secret(version) and not secret(build) then b = str(version) .. "." .. str(build) end
    local hc = C_GameRules and value(C_GameRules.IsHardcoreActive)
    local preset = C_GameRules and value(C_GameRules.GetForeverExperiencePreset)
    local parts = {
        b,
        hc and "1" or "0",
        str(preset),
        str(value(UnitFactionGroup, "player")),
        str(second(UnitRace, "player")),
        str(second(UnitClass, "player")),
        str(value(UnitLevel, "player")),
        S.holidays or "",
    }
    local key = table.concat(parts, FS)
    table.insert(parts, 8, tostring(today()))
    return table.concat(parts, FS), key
end
S.Envelope = envelope

-- Asked on every fact, so worked out at most every few seconds (and at
-- once after a level-up or a holiday change).
local envAt, envStr, envKey = -100, nil, nil
local function envNow()
    if not envStr or now() - envAt > 5 then
        envStr, envKey = envelope()
        envAt = now()
    end
    return envStr, envKey
end
local function envDirty() envAt = -100 end

--- The current envelope's id: a new one when anything in it changed.
local function currentEnv()
    local d = db()
    local e, key = envNow()
    if d.envCur and d.envCurStr == e and d.env[d.envCur] then return d.envCur, key end
    d.envN = (d.envN or 0) + 1
    if d.envN > 99999 then d.envN = 1 end
    d.envCur, d.envCurStr = tostring(d.envN), e
    d.env[d.envCur] = e
    return d.envCur, key
end

--------------------------------------------------------------- Recording

local function field(v)
    if v == nil then return "" end
    if secret(v) then return nil end
    local t = type(v)
    if t == "boolean" then return v and "1" or "0" end
    if t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return nil end
        if v == math.floor(v) then
            return math.abs(v) < 2147483647 and string.format("%d", v) or string.format("%.0f", v)
        end
        return (string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", ""))
    end
    if t == "string" then
        -- No separators, no chat escapes.
        return (v:gsub("[%z\001-\031]", ""):gsub("|", "/"))
    end
    return nil
end

local function join(kind, fields)
    local out = { kind }
    for i = 1, (fields.n or #fields) do
        local f = field(fields[i])
        if f == nil then return nil end   -- a secret slipped through: drop the fact
        out[#out + 1] = f
    end
    -- Trailing empty fields cost bytes.
    while #out > 1 and out[#out] == "" do out[#out] = nil end
    return table.concat(out, FS)
end

--- A fact. `kind` is a short type code, `fields` a list (nils allowed with
--- fields.n). Deduped against what's waiting and what was delivered;
--- `perEnvelope` keeps one per envelope instead (quest availability by
--- race/class/level).
function S.Record(kind, fields, perEnvelope)
    if not S.Recording() then return false end
    if type(kind) ~= "string" or kind == "" or kind == "C" or kind == "E" then return false end
    local body = join(kind, fields or {})
    if not body then stat("secretDropped") return false end
    if #body > FACT_MAX then stat("tooLong") return false end
    local d = db()
    local eid, key = currentEnv()
    local h = hash(perEnvelope and (key .. RS .. body) or body)
    if d.pset[h] or d.sent[h] then stat("deduped") return false end
    if #d.pending >= PENDING_MAX then stat("dropped") return false end
    d.pending[#d.pending + 1] = eid .. FS .. body
    d.ph[#d.ph + 1] = h
    d.pset[h] = true
    stat("recorded")
    return true
end

--- A counted fact (drops per corpse, kills...). Waits as a tally and goes
--- out as one "C" fact with the count when a delivery starts.
function S.Count(kind, fields, n)
    if not S.Recording() then return false end
    if type(kind) ~= "string" or kind == "" then return false end
    local body = join(kind, fields or {})
    if not body or #body > FACT_MAX - 8 then return false end
    local t = db().tally
    if not t[body] then
        local size = 0
        for _ in pairs(t) do size = size + 1 if size >= 2000 then stat("dropped") return false end end
    end
    t[body] = (t[body] or 0) + (n or 1)
    return true
end

-- Recently seen keys (corpse GUIDs, nodes...), this session only.
local recent, recentList, RECENT_MAX = {}, {}, 600
function S.Recent(key)
    if key == nil or secret(key) then return true end
    if recent[key] then return true end
    recent[key] = true
    recentList[#recentList + 1] = key
    if #recentList > RECENT_MAX then recent[table.remove(recentList, 1)] = nil end
    return false
end

-- Tallies become "C" facts (not deduped: each delivery is a new count).
local function flushTally()
    local d = db()
    if not next(d.tally) then return end
    local eid = currentEnv()
    for body, n in pairs(d.tally) do
        if #d.pending >= PENDING_MAX then stat("dropped") break end
        d.pending[#d.pending + 1] = eid .. FS .. "C" .. FS .. n .. FS .. body
        d.ph[#d.ph + 1] = false
        d.tally[body] = nil
    end
end

--- Envelopes nothing waiting refers to any more.
local function pruneEnv()
    local d = db()
    local used = {}
    for _, rec in ipairs(d.pending) do used[rec:match("^([^\031]*)") or ""] = true end
    if d.envCur then used[d.envCur] = true end
    for eid in pairs(d.env) do if not used[eid] then d.env[eid] = nil end end
end

--- Facts waiting, and counts waiting.
function S.PendingCount()
    local d = db()
    local n = 0
    for _ in pairs(d.tally) do n = n + 1 end
    return #d.pending, n
end

--------------------------------------------------------------- Sending

-- One delivery at a time.
local sess = { state = "idle" }
S.session = sess
local nextTry = 0
local offline = {}       -- collector key -> GetTime() seen offline
local pinged = {}        -- name key -> GetTime() of our last whisper (filter)

local function keyOf(name)
    if type(name) ~= "string" or secret(name) or name == "" then return nil end
    local short = name:gsub("%-.*$", ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
    if short == "" then return nil end
    return short:lower()
end
S.KeyOf = keyOf

--- Can we whisper now? (Not in a fight or an instance: locked there.)
local function canSend()
    if InCombatLockdown() then return false, "combat" end
    local inInst = value(IsInInstance)
    if inInst then return false, "instance" end
    return true
end

local function collectors()
    local faction = value(UnitFactionGroup, "player")
    return (faction and S.COLLECTORS[faction]) or {}
end

local function isCollector(sender)
    local k = keyOf(sender)
    if not k then return false end
    for _, n in ipairs(collectors()) do if keyOf(n) == k then return true end end
    return false
end

local function resultName(res)
    local E = Enum and Enum.SendAddonMessageResult
    if E then for k, v in pairs(E) do if v == res then return k end end end
    return tostring(res)
end

--- Sends one message. Returns "ok", "throttle", "locked" or "fail".
local function whisper(text, target)
    local api = F.API or {}
    local fn = api.SendAddonMessage or (C_ChatInfo and C_ChatInfo.SendAddonMessage)
    if not fn then return "fail" end
    local k = keyOf(target)
    if k then pinged[k] = now() end
    local ok, res = pcall(fn, S.PREFIX, text, "WHISPER", target)
    if not ok then trace("send error: " .. tostring(res)) return "fail" end
    if secret(res) then return "ok" end
    local E = (Enum and Enum.SendAddonMessageResult) or {}
    if res == nil or res == true or res == (E.Success or 0) then return "ok" end
    if res == (E.AddonMessageThrottle or 3) or res == (E.ChannelThrottle or 8) then return "throttle" end
    if res == (E.AddOnMessageLockdown or 11) then return "locked" end
    trace("send refused: " .. resultName(res))
    return "fail"
end

function S.ResetSession(why)
    if sess.state ~= "idle" then trace("session over: " .. tostring(why)) end
    if sess.timer then sess.timer:Cancel() end
    for k in pairs(sess) do sess[k] = nil end
    sess.state = "idle"
end

local function later(seconds)
    nextTry = now() + (seconds or RETRY)
end

local function finish(why, retryIn)
    S.ResetSession(why)
    pruneEnv()
    later(retryIn)
end

local function arm(seconds, fn)
    if sess.timer then sess.timer:Cancel() end
    sess.timer = C_Timer.NewTimer(seconds, fn)
end

--- Everything waiting goes (turned off, new epoch). `all` also forgets
--- what was delivered (new epoch: launch facts start from nothing).
wipe = function(all)
    local d = db()
    d.pending, d.ph, d.pset, d.tally, d.env = {}, {}, {}, {}, {}
    d.envCur, d.envCurStr = nil, nil
    if all then d.sent, d.sentN = {}, 0 end
    S.ResetSession("wiped")
end

-- Builds the next batch from the front of the queue.
local function buildBatch()
    local d = db()
    sess.batchId = ((sess.batchId or math.random(1, 9000)) % 99999) + 1
    local head = "B" .. FS .. sess.batchId
    local parts, size, n = { head }, #head, 0
    local envs = {}
    for i = 1, #d.pending do
        local rec = d.pending[i]
        local eid = rec:match("^([^\031]*)") or ""
        local add = {}
        if not sess.envSent[eid] and not envs[eid] then
            local e = d.env[eid]
            if e then add[#add + 1] = "E" .. FS .. eid .. FS .. e end
        end
        add[#add + 1] = rec
        local extra = 0
        for _, a in ipairs(add) do extra = extra + 1 + #a end
        if size + extra > MSG_MAX then
            if n == 0 then
                -- Can't ever fit (shouldn't happen: FACT_MAX): drop it.
                table.remove(d.pending, 1)
                local h = table.remove(d.ph, 1)
                if h then d.pset[h] = nil end
                stat("unsendable")
                return buildBatch()
            end
            break
        end
        for _, a in ipairs(add) do parts[#parts + 1] = a end
        size = size + extra
        n = n + 1
        if #add > 1 then envs[eid] = true end
    end
    if n == 0 then return nil end
    sess.batch = { id = sess.batchId, count = n, envs = envs, text = table.concat(parts, RS), tries = 0 }
    return sess.batch
end
S.BuildBatch = buildBatch

local sendNext

local function sendBatch()
    local b = sess.batch
    if not b or sess.state == "idle" then return end
    local allowed, why = canSend()
    if not allowed then
        -- Wait it out a minute; the collector keeps the session that long.
        sess.state = "paused"
        sess.pausedAt = sess.pausedAt or now()
        if now() - sess.pausedAt > 60 then finish("paused too long (" .. why .. ")", 60) return end
        arm(3, sendBatch)
        return
    end
    local r = whisper(b.text, sess.peer)
    if r == "throttle" then arm(3, sendBatch) return end
    if r == "locked" then
        sess.state = "paused"
        sess.pausedAt = sess.pausedAt or now()
        if now() - sess.pausedAt > 60 then finish("locked too long", 60) return end
        arm(5, sendBatch)
        return
    end
    if r ~= "ok" then finish("send failed", RETRY) return end
    sess.pausedAt = nil
    b.tries = b.tries + 1
    sess.state = "wait_ack"
    arm(ACK_TIMEOUT, function()
        if sess.state ~= "wait_ack" or sess.batch ~= b then return end
        stat("ackTimeouts")
        if b.tries < 2 then
            trace("no ack for batch " .. b.id .. " - once more")
            sendBatch()
        else
            finish("no ack for batch " .. b.id .. " twice", RETRY)
        end
    end)
end

sendNext = function()
    if sess.state == "idle" then return end
    if not S.Recording() then
        whisper("D", sess.peer)
        finish("turned off")
        return
    end
    if (sess.batches or 0) >= SESSION_BATCHES then
        whisper("D", sess.peer)
        finish("session batch limit", RETRY)
        return
    end
    sess.batch = nil
    if not buildBatch() then
        whisper("D", sess.peer)
        db().stats.lastDelivery = serverTime()
        finish("all delivered", RETRY)
        return
    end
    sendBatch()
end

local function onAck(id)
    local b = sess.batch
    if sess.state ~= "wait_ack" or not b or tostring(b.id) ~= id then return end
    local d = db()
    local day = today()
    -- The batch is the front of the queue: those go, and are remembered.
    for _ = 1, b.count do
        local rec = table.remove(d.pending, 1)
        local h = table.remove(d.ph, 1)
        if rec and h then
            d.pset[h] = nil
            if not d.sent[h] then d.sentN = d.sentN + 1 end
            d.sent[h] = day
        end
    end
    for eid in pairs(b.envs) do sess.envSent[eid] = true end
    sess.batches = (sess.batches or 0) + 1
    stat("delivered", b.count)
    stat("batches")
    trimSent()
    sess.state = "send"
    arm(GAP, sendNext)
end

--- Start a delivery if one is due. `force`: now, whatever the timer says.
function S.Try(force)
    if not S.ready or sess.state ~= "idle" then return end
    if not S.Recording() then return end
    if not force and now() < nextTry then return end
    local facts, counts = S.PendingCount()
    local count = facts + counts
    if count == 0 then later() return end
    if not canSend() then later(30) return end
    -- First collector not seen offline in the last 5 minutes.
    local peer
    for _, n in ipairs(collectors()) do
        local k = keyOf(n)
        if k and not (offline[k] and now() - offline[k] < RETRY) then peer = n break end
    end
    if not peer then later() return end
    local d = db()
    local hello = table.concat({ "H", count, S.PROTO, d.epoch or S.Epoch(), d.token, F.VERSION or "" }, FS)
    sess.state = "hello"
    sess.peer = peer
    sess.envSent = {}
    local r = whisper(hello, peer)
    if r ~= "ok" then finish("hello not sent (" .. r .. ")", r == "throttle" and 10 or 60) return end
    trace("hello to [" .. peer .. "] with " .. count .. " waiting")
    stat("hellos")
    arm(HELLO_TIMEOUT, function()
        if sess.state == "hello" then finish("no answer from [" .. peer .. "]", RETRY) end
    end)
end

local function onMessage(msg, sender)
    if type(msg) ~= "string" or secret(msg) or sess.state == "idle" then return end
    if keyOf(sender) ~= keyOf(sess.peer) or not isCollector(sender) then return end
    local kind, rest = msg:match("^(%a)\031?(.*)$")
    if kind == "G" and sess.state == "hello" then
        trace("go from [" .. tostring(sess.peer) .. "]")
        stat("sessions")
        -- Counts go out now, as they stand.
        flushTally()
        sess.state = "send"
        sess.batches = 0
        sendNext()
    elseif kind == "A" then
        onAck(rest)
    elseif kind == "S" then
        stat("stopped")
        finish("collector said stop", RETRY)
    end
end
S.OnMessage = onMessage

--------------------------------------------------------------- Switching

local lastShare   -- what S.Sharing() said last time we looked

local function shareChanged()
    local on = S.Sharing()
    if on == lastShare then return end
    lastShare = on
    if on then
        trace("sharing on")
        later(FIRST_TRY)
    else
        if sess.state ~= "idle" and sess.peer then whisper("D", sess.peer) end
        wipe(false)
        trace("sharing off: everything waiting deleted")
    end
end

--- Off (or on) for every character on the account.
function S.SetSharing(on)
    if not F.Config then return end
    S.writingAll = true
    F.Config:Write("core", "survey.share", on and true or false, "all")
    S.writingAll = false
    shareChanged()
end

--- The settings row (only while S.READY: a dormant survey has no setting).
function S.SchemaOption()
    if not S.READY then return nil end
    return {
        key = "survey.share", type = "toggle", default = false,
        name = "Help map WoW Forever",
        desc = "Notes facts about the game world while you play - quest givers, quest objectives and rewards, drops, vendors, trainers, flight paths - and passes them to ForeverForge's collector character with a hidden addon message. The cleaned-up data comes back to everyone in updates (quest help, drop rates, a loot browser). Never your name, your character, your realm, chat or anything about other players. Off deletes anything waiting to be sent. For all your characters.",
        keywords = "survey map mapping data quest helper questie loot drop rates privacy collect share world help",
    }
end

--------------------------------------------------------------- Notice

local function noticeText()
    local M = F.Media
    local a = (M and M.ccRole and M.ccRole("accent")) or "|cff4FD6D2"
    return table.concat({
        "While you play, ForeverForge notes facts about the game world: where quest givers stand, what quests ask for"
            .. " and give, what mobs drop, vendors, trainers and flight paths.",
        "",
        "Every few minutes it passes what's new to ForeverForge's collector character with a hidden addon message"
            .. " (never in a fight or a dungeon). The cleaned-up data comes back to everyone in updates: " .. a
            .. "quest help, drop rates in tooltips, a loot browser|r - made from WoW Forever itself.",
        "",
        a .. "Never recorded:|r your name, your character, your realm, your chat or anything about other players."
            .. " A random number stands in for \"someone\", so the same fact from two players counts twice.",
        "",
        "Turn it off any time: " .. a .. "Core \194\187 Other players \194\187 Help map WoW Forever|r."
            .. " Turning it off deletes anything waiting to be sent.",
    }, "\n")
end

function S.ShowNotice()
    local W, M = F.Widgets, F.Media
    if not (W and W.Window and M) then return end
    if not S.noticeFrame then
        local WIDTH, PAD = 500, 20
        local f = W:Window({
            name = "ForeverForgeSurveyNotice",
            title = "Help map WoW Forever",
            width = WIDTH, height = 330,
            strata = "DIALOG",
            dragBody = true,
            posFormat = "point",
            defaultPos = { "CENTER", "CENTER", 0, 120 },
            scale = { module = "core", path = "general.scale", preset = "settings", inPlace = false },
        })
        local body = M:Label(f, "", "body", 13, M.color.text, "")
        body:SetWidth(WIDTH - PAD * 2)
        body:SetJustifyH("LEFT")
        body:SetJustifyV("TOP")
        body:SetSpacing(3)
        body:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(f:ContentTop() + 12))
        f.body = body
        local ok = W:Button(f, "GOT IT", "primary", 110, 30)
        ok:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 16)
        ok:SetScript("OnClick", function()
            db().noticeSeen = true
            f:Hide()
        end)
        local off = W:Button(f, "TURN OFF", "ghost", 110, 30)
        off:SetPoint("RIGHT", ok, "LEFT", -10, 0)
        off:SetScript("OnClick", function()
            db().noticeSeen = true
            S.SetSharing(false)
            f:Hide()
            F.Print("Help map WoW Forever is off for all your characters (Core \194\187 Other players).")
        end)
        S.noticeFrame = f
    end
    local f = S.noticeFrame
    f.body:SetText(noticeText())
    f:SetHeight(math.ceil(f.body:GetStringHeight() or 220) + f:ContentTop() + 12 + 70)
    f:Show()
    if f.Raise then f:Raise() end
end

-- Once per account, on a login, after the other first-login windows.
local tries = 0
local function tryNotice()
    tries = tries + 1
    if tries > 40 or db().noticeSeen or not (S.Live() and S.Sharing()) then return end
    local busy = InCombatLockdown()
    for _, name in ipairs({ "ForeverForgeSetup", "ForeverForgeSkinNotice", "ForeverForgeBetaEnd" }) do
        local w = _G[name]
        if w and w.IsShown and w:IsShown() then busy = true end
    end
    if busy then C_Timer.After(5, tryNotice) return end
    S.ShowNotice()
end

--------------------------------------------------------------- Status

function S.Status()
    local d = db()
    local st = d.stats
    local facts, counts = S.PendingCount()
    local lines = {}
    lines[#lines + 1] = "Help map WoW Forever: " .. (not S.Live() and "dormant (not released - /forge survey dev on to test)"
        or (S.Sharing() and "ON" or "OFF")) .. ", " .. tostring(d.epoch) .. " data, token " .. tostring(d.token)
    lines[#lines + 1] = string.format("waiting %d facts + %d counts, delivered %d in %d batches (%d sessions), remembered %d",
        facts, counts, st.delivered or 0, st.batches or 0, st.sessions or 0, d.sentN or 0)
    lines[#lines + 1] = string.format("recorded %d, already known %d, full-queue drops %d, secret drops %d, last delivery %s",
        st.recorded or 0, st.deduped or 0, st.dropped or 0, st.secretDropped or 0,
        st.lastDelivery and date("%m-%d %H:%M", st.lastDelivery) or "never")
    local c = collectors()
    lines[#lines + 1] = "collectors for your faction: " .. (#c > 0 and table.concat(c, ", ") or "none")
        .. "; now: " .. sess.state .. (sess.peer and (" with [" .. sess.peer .. "]") or "")
        .. ((sess.state == "idle" and nextTry > now()) and (", next try in " .. math.floor(nextTry - now()) .. " s") or "")
    return lines
end

--- /forge survey [dev on|off | send | log | notice | clear]
function S.Slash(arg)
    arg = (arg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if arg == "dev on" or arg == "dev off" then
        db().dev = (arg == "dev on")
        if db().dev then db().noticeSeen = nil end
        lastShare = nil
        shareChanged()
        F.Print("survey dev flag " .. (db().dev and "ON - recording and delivering on this account (the notice shows at your next login)." or "OFF."))
        if db().dev then later(5) end
        return
    elseif arg == "send" then
        if not S.Recording() then F.Print("survey: not recording (dormant or turned off) - nothing to send.") return end
        if sess.state ~= "idle" then F.Print("survey: already delivering to [" .. tostring(sess.peer) .. "].") return end
        S.Try(true)
        F.Print("survey: " .. (sess.state == "idle" and "nothing sent (see /forge survey log)" or ("hello sent to [" .. tostring(sess.peer) .. "]")))
        return
    elseif arg == "log" then
        F.Print("survey steps:")
        for _, l in ipairs(log) do F.Print("  " .. l) end
        return
    elseif arg == "notice" then
        S.ShowNotice()
        return
    elseif arg == "clear" then
        wipe(false)
        F.Print("survey: everything waiting deleted.")
        return
    end
    for _, l in ipairs(S.Status()) do F.Print(l) end
    F.Print("More: /forge survey log | send | notice | clear | dev on|off")
end

--------------------------------------------------------------- Wiring

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        db()
        checkEpoch()
        S.ready = true
        lastShare = S.Sharing()
        local reg = (F.API and F.API.RegisterAddonMessagePrefix) or (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix)
        if reg then pcall(reg, S.PREFIX) end
        F.RegisterEvents(frame, "CHAT_MSG_ADDON", "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "CALENDAR_UPDATE_EVENT_LIST")
        if F.Registry and F.Registry.On then
            F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path, v)
                if S.writingAll then return end
                if moduleKey == "core" and path == "survey.share" then
                    -- Changed on the settings page: make it every character's.
                    if F.Config then
                        S.writingAll = true
                        pcall(F.Config.Write, F.Config, "core", "survey.share", v, "all")
                        S.writingAll = false
                    end
                    pcall(shareChanged)
                elseif path == nil and (moduleKey == nil or moduleKey == "core") then
                    -- A reset or an import: only acts if the answer changed.
                    pcall(shareChanged)
                end
            end)
        end
        later(FIRST_TRY)
        C_Timer.NewTicker(5, function()
            local ok, err = pcall(S.Try)
            if not ok then trace("error: " .. tostring(err)) end
        end)
        -- Holidays for the envelope: the calendar answers after it's opened.
        if S.Live() and C_Calendar and C_Calendar.OpenCalendar then
            C_Timer.After(10, function() pcall(C_Calendar.OpenCalendar) end)
        end
        -- "No player named X is currently playing." after our hello to an
        -- offline collector: not shown, and that collector is skipped a while.
        local fmt = _G.ERR_CHAT_PLAYER_NOT_FOUND_S
        if type(fmt) == "string" and ChatFrame_AddMessageEventFilter then
            local function esc(x) return (x:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
            local before, after = fmt:match("^(.-)%%s(.*)$")
            local pattern = before and ("^" .. esc(before) .. "(.+)" .. esc(after) .. "$")
            if pattern then
                ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
                    if type(msg) ~= "string" or secret(msg) then return false end
                    local who = msg:match(pattern)
                    local k = who and keyOf(who)
                    local at = k and pinged[k]
                    if not (at and now() - at < 5) then return false end
                    if not offline[k] or now() - offline[k] > 5 then
                        offline[k] = now()
                        trace("[" .. who .. "] is not online")
                        if sess.state ~= "idle" and keyOf(sess.peer) == k then
                            finish("collector offline", 2)
                        end
                    end
                    return true
                end)
            end
        end
    elseif event == "CHAT_MSG_ADDON" then
        local prefix, message, channel, sender = ...
        if prefix ~= S.PREFIX or channel ~= "WHISPER" then return end
        local ok, err = pcall(onMessage, message, sender)
        if not ok then trace("error: " .. tostring(err)) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        local isLogin, isReload = ...
        checkEpoch()
        envDirty()
        if isLogin and not isReload then C_Timer.After(8, tryNotice) end
    elseif event == "PLAYER_LEVEL_UP" then
        envDirty()
    elseif event == "CALENDAR_UPDATE_EVENT_LIST" then
        local ok, h = pcall(holidays)
        if ok and h and h ~= S.holidays then
            S.holidays = h
            envDirty()
        end
    end
end)
