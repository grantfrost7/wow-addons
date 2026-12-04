--[[---------------------------------------------------------------------------
    ForeverForge - Core/Net.lua

    The suite's network: every ForeverForge user on your ruleset and
    faction, across Forever's backend realms (Walord, 11-07).

    Why: addon messages to a custom chat channel are refused on live
    Forever (the server answers NOT_ALLOWED_IN_CHANNEL), so Auction's price
    sharing and the LFG board's relay never reached anyone. What still works:
    joining a channel, reading who is in it - across the backend realms -
    and addon WHISPERS, which reach any of them. Other Forever addons moved
    to the same plan on 11-05 (WoWForeverRace #48, AskAzeroth #142).

    So:
      Peers     whoever is in the channel "ForeverForgeNet" (its member
                list, read at login and every few minutes - all of them run
                ForeverForge), plus anyone who sends us a message, plus the
                names peers introduce now and then. In memory only.
      Broadcast a message for everyone (NET:Broadcast): whispered to a few
                random peers, each passes it on to a few more, a hop limit
                and a seen-list keep each message to about one copy each.
      Whisper   to one peer (NET:Whisper).
    Modules register a channel name ("AH", "LFG") and get what arrives.

    Silent by design: these are addon whispers - never shown in chat - and
    every side effect a player could see is filtered: the game's "No player
    named ... is currently playing" for someone we just whispered, and every
    notice of our channel (joins, leaves, the server's refusals). Nothing is
    ever printed unless debugging is on: /ff net debug on (and off).
    /ff net shows where it stands.

    Paused in dungeons and raids (the server blocks addon whispers there)
    and during chat lockdown; queued messages too old by then are dropped.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local NET = {}
F.Net = NET

NET.PREFIX = "FFNet"
NET.CHANNEL = "ForeverForgeNet"

local FANOUT_ORIGIN = 5        -- peers a new broadcast goes to
local FANOUT_FORWARD = 3       -- peers each copy is passed on to
local TTL = 3                  -- hops after the first
local SEEN_FOR = 15 * 60       -- seconds a message id is remembered
local SEEN_MAX = 3000
local PEER_MAX = 400
local PEER_STALE = 3 * 3600    -- unheard this long: dropped
local MISSES_MAX = 2           -- "not online" this many times in a row: dropped
local GAP = 0.25               -- seconds between our whispers
local QUEUE_MAX = 80
local QUEUE_STALE = 60         -- a queued broadcast older than this is dropped
local ROSTER_EVERY = 5 * 60
local INTRO_EVERY = 10 * 60
local INTRO_NAMES = 8
local MAX_LEN = 255

local peers = {}       -- key -> { name, at (GetTime heard/seen), src, misses }
local handlers = {}    -- channel -> fn(payload, origin, sender)
local seen = {}        -- message id -> GetTime
local nSeen = 0
local queue = {}       -- { target, text, at, gossip }
local sending = false
local whispered = {}   -- key -> GetTime of our last whisper (offline filter)
local partial = {}     -- message id -> { n, got, parts, at } while pieces arrive
local PARTIAL_FOR = 120
local PARTS_MAX = 8
local counter = 0
NET.stats = { sent = 0, got = 0, forwarded = 0, delivered = 0, dropped = 0, offline = 0, refused = 0, roster = 0 }
NET.peers = peers

------------------------------------------------------------------ Debug

local log = {}
NET.log = log

local function debugOn()
    return type(ForeverForgeDB) == "table" and ForeverForgeDB.netDebug and true or false
end
function NET.SetDebug(on)
    if type(ForeverForgeDB) == "table" then ForeverForgeDB.netDebug = on and true or nil end
end

--- A step, kept for /ff net log - and printed only with debugging on.
local function trace(text)
    log[#log + 1] = date("%H:%M:%S") .. "  " .. text
    if #log > 60 then table.remove(log, 1) end
    if debugOn() and F.Print then F.Print("|cff7d8a96net:|r " .. text) end
end
NET.Trace = trace

------------------------------------------------------------------ Names

local function keyOf(name)
    if type(name) ~= "string" or name == "" then return nil end
    if issecretvalue and issecretvalue(name) then return nil end
    local short = name:gsub("%-.*$", ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
    if short == "" then return nil end
    return string.lower(short)
end
NET.KeyOf = keyOf

--- Could this be a player's name? Forever names are a first name and a
--- surname (one space), optionally "-Realm". A chat line's player link cut
--- up ("ie Churro:2178:GUILD:[Chimmie Churro]: getting a taste...") made it
--- into whispers (Xaladin 11-08): never peer with, or whisper, anything
--- with link or chat characters, digits, or more than one space.
local function validName(name)
    if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) then return false end
    local short = name:gsub("%-[^%s]*$", "")
    if #short < 2 or #short > 40 then return false end
    if short:find("[%c%d:%[%]|,;%%\"%(%)<>{}=/!?@#&%*%+]") then return false end
    if short:find("^%s") or short:find("%s$") then return false end
    local _, spaces = short:gsub("%s", "")
    return spaces <= 1
end
NET.ValidName = validName

local function myName()
    return (F.CharacterName and F.CharacterName()) or (UnitName and UnitName("player")) or "?"
end
local function isMe(name) return keyOf(name) == keyOf(myName()) end

local function addPeer(name, src)
    if not validName(name) then trace("not a name, ignored: " .. tostring(name)) return end
    local k = keyOf(name)
    if not k or isMe(name) then return end
    local p = peers[k]
    if p then
        p.at, p.misses = GetTime(), 0
        if src == "msg" then p.src = "msg" end
        return
    end
    -- Full: the oldest goes.
    local n, oldestK, oldestAt = 0, nil, nil
    for pk, pv in pairs(peers) do
        n = n + 1
        if not oldestAt or pv.at < oldestAt then oldestK, oldestAt = pk, pv.at end
    end
    if n >= PEER_MAX and oldestK then peers[oldestK] = nil end
    peers[k] = { name = name:gsub("%-.*$", ""), at = GetTime(), src = src, misses = 0 }
end
NET.AddPeer = addPeer

local function prune()
    local t = GetTime()
    for k, p in pairs(peers) do
        if t - p.at > PEER_STALE then peers[k] = nil end
    end
    for id, p in pairs(partial) do
        if t - p.at > PARTIAL_FOR then partial[id] = nil end
    end
    if nSeen > SEEN_MAX then
        for id, at in pairs(seen) do
            if t - at > SEEN_FOR then seen[id] = nil; nSeen = nSeen - 1 end
        end
    end
end

--- Up to `n` random peers, never one of `skip` (keys).
local function pick(n, skip)
    local list = {}
    for k, p in pairs(peers) do
        if not (skip and skip[k]) then list[#list + 1] = p end
    end
    for i = #list, 2, -1 do
        local j = math.random(i)
        list[i], list[j] = list[j], list[i]
    end
    local out = {}
    for i = 1, math.min(n, #list) do out[i] = list[i] end
    return out
end
NET.Pick = pick

function NET.PeerCount()
    local n = 0
    for _ in pairs(peers) do n = n + 1 end
    return n
end

------------------------------------------------------------------ Sending

local function pausedWhy()
    if IsInInstance and IsInInstance() then return "in an instance" end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return "chat lockdown"
    end
end
NET.PausedWhy = pausedWhy

local R = (Enum and Enum.SendAddonMessageResult) or {}

-- The last few names whispered (/ff net log), for a "No player named"
-- line someone sees.
local lastTo = {}
NET.lastTo = lastTo

local function rawSend(text, target)
    local fn = C_ChatInfo and C_ChatInfo.SendAddonMessage
    if not fn then return false end
    if not validName(target) then trace("not a name, not whispered: " .. tostring(target)) return false end
    local k = keyOf(target)
    if k then whispered[k] = GetTime() end
    local ok, res = pcall(fn, NET.PREFIX, text, "WHISPER", target)
    if not ok then trace("send error to " .. tostring(target)) return false end
    if res == nil or res == true or res == (R.Success or 0) then
        NET.stats.sent = NET.stats.sent + 1
        lastTo[#lastTo + 1] = date("%H:%M:%S") .. " " .. target
        if #lastTo > 15 then table.remove(lastTo, 1) end
        return true
    end
    if res == (R.AddonMessageThrottle or 3) or res == (R.ChannelThrottle or 8) then return "throttled" end
    trace("refused (" .. tostring(res) .. ") to " .. tostring(target))
    return false
end

local pauseWait = false
local function pump()
    if sending or pauseWait then return end
    if pausedWhy() then
        -- Try again later; broadcasts too old by then are dropped.
        pauseWait = true
        C_Timer.After(5, function()
            pauseWait = false
            pump()
        end)
        return
    end
    local item = table.remove(queue, 1)
    while item and item.gossip and GetTime() - item.at > QUEUE_STALE do
        NET.stats.dropped = NET.stats.dropped + 1
        item = table.remove(queue, 1)
    end
    if not item then return end
    sending = true
    local wait = GAP
    -- The game allows about one addon message a second per prefix after a
    -- short burst: when it says wait, wait.
    if rawSend(item.text, item.target) == "throttled" then
        table.insert(queue, 1, item)
        wait = 1
    end
    C_Timer.After(wait, function()
        sending = false
        pump()
    end)
end

local function enqueue(target, text, gossip)
    if #text > MAX_LEN then trace("too long, not sent (" .. #text .. ")") return false end
    if #queue >= QUEUE_MAX then
        table.remove(queue, 1)
        NET.stats.dropped = NET.stats.dropped + 1
    end
    queue[#queue + 1] = { target = target, text = text, at = GetTime(), gossip = gossip }
    pump()
    return true
end

local function newId()
    counter = counter + 1
    return string.format("%x%x", math.random(0, 0xfffff), counter % 4096)
end

--- A payload too long for one message, in pieces that each fit (cut
--- between UTF-8 characters). nil when it would take too many.
local function split(payload, room)
    local parts, i = {}, 1
    while i <= #payload do
        local j = math.min(#payload, i + room - 1)
        -- Never end a piece inside a character.
        while j < #payload and j > i and payload:byte(j + 1) >= 128 and payload:byte(j + 1) < 192 do j = j - 1 end
        parts[#parts + 1] = payload:sub(i, j)
        i = j + 1
        if #parts > PARTS_MAX then return nil end
    end
    return parts
end

--- The messages that carry one broadcast: one "G", or "P" pieces.
local function wrap(channel, id, ttl, origin, payload)
    local text = table.concat({ "G", channel, id, tostring(ttl), origin, payload }, "\t")
    if #text <= MAX_LEN then return { text } end
    local head = table.concat({ "P", channel, id, tostring(ttl), origin }, "\t")
    local parts = split(payload, MAX_LEN - #head - 5)
    if not parts then return nil end
    local out = {}
    for i, part in ipairs(parts) do
        out[i] = head .. "\t" .. i .. "\t" .. #parts .. "\t" .. part
    end
    return out
end
NET.Wrap = wrap

--- Send `payload` to every ForeverForge user listening on `channel`.
--- A long one goes in pieces, put back together on arrival.
--- -> how many peers it went to first (0: nobody known yet).
function NET:Broadcast(channel, payload)
    if type(channel) ~= "string" or type(payload) ~= "string" then return 0 end
    local id = newId()
    seen[id] = GetTime(); nSeen = nSeen + 1
    local texts = wrap(channel, id, TTL, myName(), payload)
    if not texts then trace("too long to send (" .. #payload .. ")") return 0 end
    local to = pick(FANOUT_ORIGIN)
    for _, p in ipairs(to) do
        for _, text in ipairs(texts) do enqueue(p.name, text, true) end
    end
    trace(string.format("broadcast %s to %d peers%s", channel, #to, #texts > 1 and (" in " .. #texts .. " pieces") or ""))
    return #to
end

--- Send `payload` on `channel` to one player.
function NET:Whisper(channel, target, payload)
    if type(target) ~= "string" or type(payload) ~= "string" then return false end
    return enqueue(target, table.concat({ "D", channel, payload }, "\t"), false)
end

--- `fn(payload, origin, sender)` gets what arrives on `channel`.
function NET:Register(channel, fn)
    handlers[channel] = fn
end

--- True when broadcasts can reach anyone right now.
function NET:Ready()
    return next(peers) ~= nil and not pausedWhy()
end

------------------------------------------------------------------ Receiving

local function deliver(channel, payload, origin, sender)
    local fn = handlers[channel]
    if not fn then return end
    NET.stats.delivered = NET.stats.delivered + 1
    local ok, err = pcall(fn, payload, origin, sender)
    if not ok then trace("handler " .. channel .. " error: " .. tostring(err)) end
end

--- A whole broadcast arrived: hand it over and pass it on (all its pieces
--- to the same few peers, so they get it whole too).
local function arrived(channel, id, ttl, origin, payload, sender)
    if isMe(origin) then return end
    -- A sender that can't be a player's name: the message goes no further
    -- (nobody would ever whisper it back).
    if origin ~= "" and not validName(origin) then trace("bad sender name, dropped: " .. tostring(origin)) return end
    if origin ~= "" then addPeer(origin, "origin") end
    deliver(channel, payload, origin ~= "" and origin or sender, sender)
    ttl = tonumber(ttl) or 0
    if ttl <= 0 then return end
    local texts = wrap(channel, id, ttl - 1, origin, payload)
    if not texts then return end
    local skip = { [keyOf(sender) or ""] = true, [keyOf(origin) or ""] = true }
    for _, p in ipairs(pick(FANOUT_FORWARD, skip)) do
        for _, text in ipairs(texts) do enqueue(p.name, text, true) end
        NET.stats.forwarded = NET.stats.forwarded + 1
    end
end

function NET.OnMessage(text, sender)
    if type(text) ~= "string" or (issecretvalue and (issecretvalue(text) or issecretvalue(sender))) then return end
    NET.stats.got = NET.stats.got + 1
    addPeer(sender, "msg")
    local kind = text:sub(1, 1)
    if kind == "G" then
        local channel, id, ttl, origin, payload = text:match("^G\t([^\t]+)\t([^\t]+)\t(%d+)\t([^\t]*)\t(.*)$")
        if not channel or seen[id] then return end
        seen[id] = GetTime(); nSeen = nSeen + 1
        arrived(channel, id, ttl, origin, payload, sender)
    elseif kind == "P" then
        local channel, id, ttl, origin, i, n, part =
            text:match("^P\t([^\t]+)\t([^\t]+)\t(%d+)\t([^\t]*)\t(%d+)\t(%d+)\t(.*)$")
        i, n = tonumber(i), tonumber(n)
        if not channel or seen[id] or not (i and n and n >= 1 and n <= PARTS_MAX and i >= 1 and i <= n) then return end
        local p = partial[id]
        if not p then
            p = { n = n, got = 0, parts = {}, at = GetTime() }
            partial[id] = p
        end
        if p.n ~= n or p.parts[i] then return end
        p.parts[i] = part
        p.got = p.got + 1
        if p.got < n then return end
        partial[id] = nil
        seen[id] = GetTime(); nSeen = nSeen + 1
        arrived(channel, id, ttl, origin, table.concat(p.parts), sender)
    elseif kind == "D" then
        local channel, payload = text:match("^D\t([^\t]+)\t(.*)$")
        if channel then deliver(channel, payload, sender, sender) end
    elseif kind == "I" then
        local n = 0
        for name in string.gmatch(text:sub(3), "[^,]+") do
            addPeer(name, "intro")
            n = n + 1
        end
        trace(string.format("%s introduced %d peers", tostring(sender), n))
    end
end

------------------------------------------------------------------ Peers

--- Introduce a few peers we know to one of them, so the network grows
--- beyond the channel's member list.
local function introduce()
    prune()
    local to = pick(1)[1]
    if not to then return end
    local names = {}
    local len = 2
    for _, p in ipairs(pick(INTRO_NAMES, { [keyOf(to.name)] = true })) do
        if len + #p.name + 1 > MAX_LEN then break end
        names[#names + 1] = p.name
        len = len + #p.name + 1
    end
    if #names > 0 then enqueue(to.name, "I\t" .. table.concat(names, ","), true) end
end

local function channelIndex()
    local id = GetChannelName and GetChannelName(NET.CHANNEL)
    if type(id) == "number" and id > 0 then return id end
end

local function displayIndex()
    if not (GetNumDisplayChannels and GetChannelDisplayInfo) then return nil end
    for i = 1, GetNumDisplayChannels() or 0 do
        local name = GetChannelDisplayInfo(i)
        if type(name) == "string" and not (issecretvalue and issecretvalue(name))
            and string.lower(name) == string.lower(NET.CHANNEL) then
            return i
        end
    end
end

--- Everyone in the channel: all of them run ForeverForge. The game sends
--- the member list for the selected display channel (as the Chat Channels
--- window does); the window's own selection is put back after.
local rosterWaiting = false
local function readRoster()
    local i = displayIndex()
    if not i then return 0 end
    local count = select(5, GetChannelDisplayInfo(i)) or 0
    local n = 0
    for r = 1, count do
        local name = C_ChatInfo and C_ChatInfo.GetChannelRosterInfo and C_ChatInfo.GetChannelRosterInfo(i, r)
        if type(name) == "string" and name ~= "" and not isMe(name) then
            addPeer(name, "channel")
            n = n + 1
        end
    end
    NET.stats.roster = n
    return n
end

--- Is our channel joined and usable? A channel the server refused stays
--- in the list, disabled (GetChannelList's third value per channel).
local function usable()
    local id = channelIndex()
    if not id then return false end
    if GetChannelList then
        local list = { GetChannelList() }
        for k = 1, #list, 3 do
            local name = list[k + 1]
            if type(name) == "string" and not (issecretvalue and issecretvalue(name))
                and string.lower(name) == string.lower(NET.CHANNEL) then
                return not list[k + 2]
            end
        end
    end
    return true
end
NET.Usable = usable

-- The member list is only asked for while our channel is joined and not
-- refused (Woulve 11-13, tested in game): selecting a channel the server
-- refused makes the client ask for it again on every channel list update
-- (each zone change), every ask is refused, and the server ends it with
-- "You're doing that too fast!" - a loop that can survive a /reload.
local function askRoster()
    if NET.refused or not usable() or not NET.ChannelOn() then return end
    local i = displayIndex()
    if not i or not SetSelectedDisplayChannel then return end
    local before = GetSelectedDisplayChannel and GetSelectedDisplayChannel()
    rosterWaiting = true
    pcall(SetSelectedDisplayChannel, i)
    C_Timer.After(3, function()
        if rosterWaiting then
            rosterWaiting = false
            trace("member list: " .. readRoster() .. " peers")
        end
        -- The Chat Channels window keeps what you had selected.
        if before and before ~= i and SetSelectedDisplayChannel then pcall(SetSelectedDisplayChannel, before) end
    end)
end
NET.AskRoster = askRoster

--- "Join the ForeverForge channel" (Settings > Core > General > CHAT; on
--- by default - zagara1, CurseForge 11-24: how to stop auto-joining it).
--- Off: we don't join ForeverForgeNet and leave it if we're in. Whispers
--- from users who already know our name still arrive, but nobody finds us
--- in the channel, so shared auction prices, shops and the LFG relay go
--- mostly quiet for us.
function NET.ChannelOn()
    local C = F.Config
    local s = C and C.GetStore and C:GetStore("core")
    if not s then return true end
    local ok, v = pcall(s.Get, s, "general.netChannel", true)
    return not ok or v ~= false
end

function NET:Leave()
    if channelIndex() and LeaveChannelByName then pcall(LeaveChannelByName, NET.CHANNEL) end
end

function NET:Join()
    if not NET.ChannelOn() then return end
    -- Refused once this session: asking again only feeds the loop above.
    if NET.refused then return end
    if channelIndex() then return end
    if JoinTemporaryChannel then pcall(JoinTemporaryChannel, NET.CHANNEL)
    elseif JoinChannelByName then pcall(JoinChannelByName, NET.CHANNEL) end
end

------------------------------------------------------------------ Silence

-- "No player named X is currently playing." for someone we just whispered:
-- they logged off. Hidden, and they stop being a peer after a second miss.
local notFound
local function hideOffline(_, _, msg)
    if type(msg) ~= "string" or (issecretvalue and issecretvalue(msg)) then return false end
    if not notFound then
        local fmt = _G.ERR_CHAT_PLAYER_NOT_FOUND_S or "No player named '%s' is currently playing."
        notFound = "^" .. fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
    end
    local who = msg:match(notFound)
    local k = who and keyOf(who)
    local at = k and whispered[k]
    if not (at and GetTime() - at < 30) then return false end
    NET.stats.offline = NET.stats.offline + 1
    local p = peers[k]
    if p then
        p.misses = (p.misses or 0) + 1
        if p.misses >= MISSES_MAX then peers[k] = nil end
    end
    return true
end
NET.HideOffline = hideOffline

-- Every line of our channel: joins, leaves, and the server's refusals.
-- (Only the channel-name fields count: someone typing the name in General
-- still shows.)
local function isOurs(v, exact)
    if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then return false end
    v = string.lower(v)
    local ours = string.lower(NET.CHANNEL)
    if exact then return v == ours end
    return string.find(v, ours, 1, true) ~= nil
end
local function hideChannel(_, event, msg, _, _, channelName, _, _, _, _, baseName)
    if not (isOurs(baseName, true) or isOurs(channelName)) then return false end
    if event == "CHAT_MSG_CHANNEL_NOTICE" and msg == "NOT_ALLOWED_IN_CHANNEL" then
        NET.stats.refused = NET.stats.refused + 1
        NET.refused = true
    end
    return true
end
NET.HideChannel = hideChannel

do
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or _G.ChatFrame_AddMessageEventFilter
    if add then
        for _, e in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER",
            "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE" }) do
            pcall(add, e, hideChannel)
        end
        pcall(add, "CHAT_MSG_SYSTEM", hideOffline)
    end
end

------------------------------------------------------------------ Wiring

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "CHAT_MSG_ADDON", "PLAYER_ENTERING_WORLD", "CHANNEL_ROSTER_UPDATE", "GROUP_ROSTER_UPDATE",
    "CHAT_MSG_CHANNEL_NOTICE")
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_ADDON" then
        local prefix, text, chatType, sender = ...
        if prefix == NET.PREFIX and chatType == "WHISPER" then NET.OnMessage(text, sender) end
    elseif event == "CHAT_MSG_CHANNEL_NOTICE" then
        -- The server refused our channel (seen here too, not only in the
        -- chat filter, which needs a chat window showing channel notices).
        local msg, _, _, channelName, _, _, _, _, baseName = ...
        -- (In a fight the notice can be a secret value: never compare it -
        -- J0k3R 11-24.)
        if type(msg) ~= "string" or (issecretvalue and issecretvalue(msg)) then return end
        if msg == "NOT_ALLOWED_IN_CHANNEL" and (isOurs(baseName, true) or isOurs(channelName)) then
            NET.refused = true
        end
    elseif event == "CHANNEL_ROSTER_UPDATE" then
        if rosterWaiting then
            rosterWaiting = false
            trace("member list: " .. readRoster() .. " peers")
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- The setting switched in the settings window: join or leave now.
        if not NET.watching and F.Registry and F.Registry.On then
            NET.watching = true
            F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
                if moduleKey ~= "core" or path ~= "general.netChannel" then return end
                if NET.ChannelOn() then NET:Join() C_Timer.After(5, askRoster) else NET:Leave() end
            end)
        end
        if not NET.ChannelOn() then NET:Leave() return end
        -- After the game's own channels, so ours doesn't take General's number.
        C_Timer.After(8, function() NET:Join() end)
        C_Timer.After(15, askRoster)
    end
end)

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    pcall(C_ChatInfo.RegisterAddonMessagePrefix, NET.PREFIX)
end

if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(ROSTER_EVERY, function() askRoster() end)
    C_Timer.NewTicker(INTRO_EVERY, function() pcall(introduce) end)
end
NET.Introduce = introduce

------------------------------------------------------------------ /ff net

--- /ff net [debug on|off|log]
function NET.Slash(arg)
    arg = string.lower(arg or "")
    if arg == "debug on" then
        NET.SetDebug(true)
        F.Print("net debugging ON - every step prints here. /ff net debug off to stop.")
    elseif arg == "debug off" then
        NET.SetDebug(false)
        F.Print("net debugging off.")
    elseif arg == "log" then
        for _, line in ipairs(log) do F.Print(line) end
        F.Print("net: last whispered: " .. (#lastTo > 0 and table.concat(lastTo, ", ") or "nobody yet"))
    else
        local s = NET.stats
        local why = pausedWhy()
        F.Print(string.format("net: %s; channel %s; %d peers (member list %d); debugging %s",
            why and ("paused - " .. why) or "on",
            not NET.ChannelOn() and "off (Settings: Core > General > CHAT)" or (channelIndex() and "joined" or "not joined"),
            NET.PeerCount(), s.roster, debugOn() and "ON" or "off"))
        F.Print(string.format("net: sent %d, got %d, passed on %d, delivered %d; dropped %d, not online %d, channel refusals %d",
            s.sent, s.got, s.forwarded, s.delivered, s.dropped, s.offline, s.refused))
        F.Print("net: /ff net debug on|off, /ff net log")
    end
end
