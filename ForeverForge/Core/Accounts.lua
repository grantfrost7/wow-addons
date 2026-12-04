--[[---------------------------------------------------------------------------
    ForeverForge - Core/Accounts.lua

    Your characters on your OTHER WoW accounts, in the item tooltips and the
    gold list next to this account's (Core/Inventory.lua draws them):

        Walord Smith [Account 2]: 20 (+40 bank)

    WoW keeps each account's saved settings in its own folder, so one
    account can't read another's. Two ways across:

      LINK + SYNC: link two accounts once with a code, while a character of
        each is online. From then on, whenever characters of both are online
        at the same time, they swap their records over addon whispers
        (invisible, never shown in chat).
      COPY / PASTE: a line of text with this account's records, pasted on
        the other account. Pasting again updates it.

    Saved account-wide, ForeverForgeDB.accounts =
        { id = this account's id, oldIds = { ids it had before },
          links = { [their id] = { name, secret, chars = { [playerKey] =
              record as in Core/Inventory.lua }, updated, via, linked,
              seenAs, seen, broken } } }

    Addon whispers don't cross factions, so linking and syncing need a
    character of the same faction on each side. Copy/paste works across.

    How linking goes (A shows the code, B types it):
      A: LINK ANOTHER ACCOUNT makes a code (6 characters, 10 minutes).
      B: ENTER A LINK CODE, "Walord Icyhot K7M2QX": whispers A  L code idB
      A: right code -> both keep a shared secret:  K code idA secret
         (wrong code 5 times and it's cancelled; with no code showing,
         nothing answers L at all)
      L, K and N go ahead of anything else waiting to be sent, and B still
      takes a K that comes a little after it said "no answer".
    How syncing goes (every message after linking carries the secret;
    anything else is ignored):
      at login each side whispers HELLO to the other account's characters
      on this realm, same faction first (the one online answers; "No player
      named ..." for the others is hidden). Then each says which of the
      other's characters it holds (a short hash of each) and gets back only
      the ones that changed, plus the full list of names, so deleted
      characters go too. Changes while both stay online go across once a
      minute. A HELLO for a link the other side doesn't have gets a short
      "unknown" back (U), so this side can say to link again; UNLINK tells
      the other side too (X), when one of its characters is online.
    Anything longer than one message goes in ~200-byte pieces, at most 8
    messages and about 1200 bytes a second, and a received copy is only
    used once every piece has arrived. A piece that fails drops the rest
    of its transfer, and the next minute's check sends it all again.

    Details (sync v2, ForeverForge 2.0 "alt-aware"): besides the counts,
    each character's gear, level, free bag space, professions, mailbox
    counts, auctions, recipe summary and macro names - every part with the
    age of its own read, so the other account shows "gear 2d" honestly.
    Nothing new on the wire but two payload kinds inside the same D pieces
    (the message kinds and the "1" stay as they are, so a 1.x core drops
    them unread):
        C2H<tier>;key~sec/hash,...    what this side holds of the other's
                                      parts (tier c = core, f = full)
        C2D;key~sec~stamps~data;...   parts that changed ("-": gone)
        T2;key~counts hash~stamp~bags stamp~seen~sec/hash/stamps,...
                                      only the stamps: fresher ages for
                                      parts the other side already holds
    Each part has its own hash, so only what changed goes; a stamp only
    counts where the other side holds the same data (never a fresh age on
    old data). A big roster goes over several transfers. A 1.x core never
    says C2H, so it is never sent parts. Two tiers: core (accounts.
    syncDetails, on by default) and full (accounts.syncFull, both sides
    opt in: reputation, open quests, known recipes). Never sent:
    completed quests, letters, macro text, item names, the recipe catalog.
    Received parts are kept in ForeverForgeAltsDB.linked[account id][key]
    = { h = { [part] = hash }, rec = <record as in Core/AltStore.lua> }
    and handed to Core/Alts.lua with ACC:Characters() (row.sections).
    COPY MY CHARACTERS makes a v2 line ("FFACCT2", compressed with
    C_EncodingUtil when the game has it); 1.x lines still paste.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local ACC = {}
F.Accounts = ACC

local PREFIX = "FFAcct"
local PROTO = "1"              -- never changes: 1.x cores must keep talking
local PASTE_HEADER = "FFACCT1"
local PASTE_HEADER2 = "FFACCT2"

-- No 0/O or 1/I: the code is read off one screen and typed on another.
local CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
local ID_CHARS = "abcdefghijkmnpqrstuvwxyz23456789"
local CODE_LEN = 6
local CODE_LIFE = 10 * 60      -- seconds a link code works
local CODE_TRIES = 5           -- wrong codes before it's cancelled
local LINK_WAIT = 15           -- seconds for the other account to answer
local LATE_OK = 90             -- seconds a late answer to a link still counts
local ANSWER_GAP = 60          -- seconds between "no" answers to one sender

local PIECE = 200              -- payload characters per message (255-byte limit)
local MAX_PIECES = 400         -- about 80 KB per transfer at most
local GAP = 0.125              -- at most 8 messages a second...
local CPS = 1200               -- ...and about this many bytes a second
local HELLO_MAX = 20           -- characters pinged per linked account
local HIDE_FOR = 10            -- seconds a ping's "No player named" is hidden
local PUSH_EVERY = 60          -- seconds between checks for changes to send
local SILENCE = 30             -- seconds without a piece: transfer dropped
local QUIET_PING = 100         -- seconds without a word before we check they're still on
local ONLINE_FOR = 180         -- seconds without a word: not online any more
local QUEUE_MAX = 200          -- messages waiting, at most (one big transfer may go over)
local MAX_CHARS = 200          -- characters per account, at most
local NAME_MAX = 24            -- letters in an account's name

-- Details (sync v2).
local SECTION_PIECES = 100     -- pieces per transfer of parts (about 20 KB); more goes in the next one
local SECTION_NEXT = 2         -- seconds before the next transfer of a big roster
local SECTION_MAX = 32         -- parts per character, at most
local SECTION_NAME_MAX = 24    -- letters in a part's name
local CODEC_DEPTH = 8          -- tables inside tables, at most
local CODEC_NODES = 6000       -- values in one part, at most
local CODEC_TEXT = 512         -- letters in one text value, at most
local STAMP_SKEW = 300         -- seconds a stamp may be ahead of this clock

------------------------------------------------------------------ Helpers

local function isSecret(v) return issecretvalue and issecretvalue(v) or false end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

--- "First Surname" without a realm, lower case: who someone is.
local function nameKey(s) return string.lower((tostring(s or ""):gsub("%-.*$", ""))) end

--- "First Surname" as typed: no realm, single spaces.
local function cleanName(s)
    s = tostring(s or ""):gsub("%-.*$", ""):gsub("%s+", " ")
    return (s:match("^%s*(.-)%s*$"))
end

local function randomString(len, chars)
    local out = {}
    for i = 1, len do
        local n = math.random(1, #chars)
        out[i] = chars:sub(n, n)
    end
    return table.concat(out)
end

--- A short hash of a string, as 8 hex digits (djb2).
local function hashOf(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + string.byte(s, i)) % 4294967296 end
    return string.format("%08x", h)
end

-- Fields can't hold the separators (; , : ~), |, which edit boxes refuse,
-- or control characters, tabs included.
local function esc(s)
    return (tostring(s or ""):gsub("[%%;,:~|%c]", function(c)
        return string.format("%%%02X", string.byte(c))
    end))
end

--- Decoded text never keeps a |: what comes from a paste or a whisper
--- mustn't put color, texture or link codes into a tooltip.
local function unesc(s)
    s = tostring(s or ""):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
    return (s:gsub("|", ""))
end

--- Every piece between `sep`s, empty ones included. `sep` is one plain
--- character that isn't magic in a pattern.
local function split(s, sep)
    local out = {}
    for piece in string.gmatch(s .. sep, "(.-)" .. sep) do out[#out + 1] = piece end
    return out
end

local function say(msg) F.Print(msg) end

------------------------------------------------------------------ Session

-- Kept only while logged in.
local queue = {}       -- { text, to, quiet, link, tid, id, sent, failed }: link messages first, then oldest first
local whispered = {}   -- nameKey -> GetTime() of our last quiet whisper
local online = {}      -- account id -> { name, at }: their character online now, last heard from at
local theyHave = {}    -- account id -> { [our key] = hash } they hold
local pushing = {}     -- account id -> transfer id of the changes on their way to it
local resend = {}      -- account id -> a transfer to it failed: say what we hold again
local incoming = {}    -- "name/transfer" -> { n, got, pieces, from, last }
local announce = {}    -- account id -> say so in chat when its data arrives
local answered = {}    -- nameKey -> GetTime() of our last "no" to them (N, U)
local helloTo = {}     -- nameKey -> { id, at }: whom we last said HELLO to, as which account
-- account id -> what a 2.0 core on the other side said it holds of our
-- characters' details: { tier ("c"/"f"), have = { [key] = { [part] = hash } },
-- stamps = { [key] = hash of the stamps last sent }, pushing, pushingT
-- (transfer ids on their way) }. Only accounts that asked (C2H).
local peers2 = {}
local detailsWere      -- were details (sync v2) on at the last look? nil: not looked yet
local pendingCode      -- the code this account showed: { code, secret, expires, tries }
local linkAsk          -- the code this account typed: { name, code, closed }

--- Forget everything this session knows about the account, and drop what
--- was still waiting to go to it.
local function forget(id)
    online[id], theyHave[id], pushing[id], resend[id], announce[id], peers2[id] = nil, nil, nil, nil, nil, nil
    for i = #queue, 1, -1 do
        if queue[i].id == id then table.remove(queue, i) end
    end
end

--- The account's id changed: what this session knows moves with it.
local function moveSession(old, id)
    online[id], theyHave[id], pushing[id], resend[id], announce[id], peers2[id] =
        online[old], theyHave[old], pushing[old], resend[old], announce[old], peers2[old]
    online[old], theyHave[old], pushing[old], resend[old], announce[old], peers2[old] = nil, nil, nil, nil, nil, nil
    for _, m in ipairs(queue) do
        if m.id == old then m.id = id end
    end
end

------------------------------------------------------------------ Storage

local function coreStore() return F.Config:GetStore("core") end
local function syncOn() return coreStore():Get("accounts.sync", true) and true or false end

--- Details go across and are used (sync v2): accounts.syncDetails, under
--- the "Alt-aware features" switch. Off: counts only, as in 1.x.
local function detailsOn()
    if coreStore():Get("accounts.syncDetails", true) == false then return false end
    local A = F.Alts
    if A and A.Enabled and call(A.Enabled, A) == false then return false end
    return true
end

--- The full tier too (reputation, open quests, known recipes): opt-in.
local function fullOn() return detailsOn() and coreStore():Get("accounts.syncFull", false) == true end

-------------------------------------------------- Linked details (sync v2)

-- ForeverForgeAltsDB.linked[account id][key] = { h = { [part] = hash },
-- rec = { at = {}, est = {}, seen, <parts> } }: what a linked account's
-- 2.0 core sent of its characters. Only through Core/AltStore.lua's DB();
-- nil before the alt data has loaded.

local function linkedDB(create)
    local AS = F.AltStore
    local d = AS and AS.DB and call(AS.DB)
    if type(d) ~= "table" then return nil end
    if type(d.linked) ~= "table" then
        if not create then return nil end
        d.linked = {}
    end
    return d.linked
end

--- One account's received details: { [key] = { h, rec } }, or nil.
local function linkedOf(id, create)
    local all = linkedDB(create)
    if not all or type(id) ~= "string" then return nil end
    local t = all[id]
    if type(t) ~= "table" then
        if not create then return nil end
        t = {}
        all[id] = t
    end
    return t
end

--- One character's slot in it, made when `create`.
local function slotOf(store, key, create)
    local s = store[key]
    if type(s) ~= "table" or type(s.h) ~= "table" or type(s.rec) ~= "table" then
        if not create then return nil end
        s = { h = {}, rec = {} }
        store[key] = s
    end
    if type(s.rec.at) ~= "table" then s.rec.at = {} end
    if type(s.rec.est) ~= "table" then s.rec.est = {} end
    return s
end

local function dropLinked(id)
    local all = linkedDB(false)
    if all and id then all[id] = nil end
end

--- An account's entry moved to a new id: its details go with it (unless
--- the new id already has some).
local function moveLinked(old, id)
    local all = linkedDB(false)
    if not all or old == id then return end
    if all[old] ~= nil and all[id] == nil then all[id] = all[old] end
    all[old] = nil
end

--- Only the characters the account still has (`keep` = { [key] = true }).
local function pruneLinked(id, keep)
    local store = linkedOf(id, false)
    if not store then return end
    for key in pairs(store) do
        if not keep[key] then store[key] = nil end
    end
end

--- ForeverForgeDB.accounts, made on first use (nil before the saved
--- settings load). Never kept: the settings can arrive late.
local function accountsDB()
    if type(ForeverForgeDB) ~= "table" then return nil end
    local a = ForeverForgeDB.accounts
    if type(a) ~= "table" then
        a = {}
        ForeverForgeDB.accounts = a
    end
    if type(a.links) ~= "table" then a.links = {} end
    if type(a.id) ~= "string" or not a.id:match("^%w+$") then a.id = randomString(8, ID_CHARS) end
    if a.oldIds ~= nil and type(a.oldIds) ~= "table" then a.oldIds = nil end
    return a
end

--- Is `id` this account's, now or before it got a new one?
local function isMe(a, id)
    if type(id) ~= "string" or id == "" then return false end
    if id == a.id then return true end
    for _, old in ipairs(type(a.oldIds) == "table" and a.oldIds or {}) do
        if old == id then return true end
    end
    return false
end

--- Is `who` (a character on this realm) one of the entry's characters?
local function holdsName(l, who)
    local k, realm = nameKey(who), F.RealmKey()
    for key, r in pairs(type(l.chars) == "table" and l.chars or {}) do
        if type(r) == "table" and (r.realm == nil or F.SameRealm(r.realm, realm))
            and nameKey(type(r.name) == "string" and r.name or key) == k then
            return true
        end
    end
    return false
end

--- Does the entry hold any of these characters (player keys)?
local function holdsKeys(l, keys)
    if type(l.chars) ~= "table" then return false end
    for _, key in ipairs(keys) do
        if l.chars[key] then return true end
    end
    return false
end

--- Another entry with the same characters (`owns(entry)`): the same
--- account, under the id it had before (its settings were reset, or it
--- got a new id). Returns its id and entry, or nil.
local function sameAccount(id, owns)
    local a = accountsDB()
    for other, o in pairs(a and a.links or {}) do
        if other ~= id and type(o) == "table" and owns(o) then return other, o end
    end
end

--- `l` (the entry for `id`) takes the place of any entry with the same
--- characters, so an account is never listed twice. A new entry keeps
--- the old one's name, and its characters and link until fresh ones come.
local function replaceOld(id, l, owns)
    local a = accountsDB()
    if not a then return end
    while true do
        local other, o = sameAccount(id, owns)
        if not other then return end
        if l.updated == nil and next(l.chars) == nil then
            l.name, l.chars, l.updated = o.name, type(o.chars) == "table" and o.chars or {}, o.updated
            if not l.secret then l.secret, l.linked, l.via, l.broken = o.secret, o.linked, o.via, o.broken end
            -- Its details too, while fresh ones are on their way.
            moveLinked(other, id)
        else
            dropLinked(other)
        end
        a.links[other] = nil
        forget(other)
    end
end

--- This account's own records (Core/Inventory.lua).
local function ownRecords()
    local d = type(ForeverForgeDB) == "table" and ForeverForgeDB.inventory
    return type(d) == "table" and d or {}
end

--- "Account 2", "Account 3"...: the first one no link is called yet.
local function nextName()
    local a = accountsDB()
    local used = {}
    for _, l in pairs(a and a.links or {}) do
        if type(l) == "table" and type(l.name) == "string" then used[string.lower(l.name)] = true end
    end
    local n = 2
    while used["account " .. n] do n = n + 1 end
    return "Account " .. n
end

--- The link for `id`, made when it's new.
local function linkOf(id)
    local a = accountsDB()
    if not a then return nil end
    local l = a.links[id]
    if type(l) ~= "table" then
        l = { name = nextName(), chars = {} }
        a.links[id] = l
    end
    if type(l.chars) ~= "table" then l.chars = {} end
    return l
end

--- The link for `id` when `sec` is its secret; nil for anything else.
local function linkFor(id, sec)
    local a = accountsDB()
    local l = a and type(id) == "string" and a.links[id]
    if type(l) ~= "table" or type(l.secret) ~= "string" or l.secret == "" or l.secret ~= sec then return nil end
    if type(l.chars) ~= "table" then l.chars = {} end
    return l
end

-- At login: details kept for an account that's no longer linked go.
local function pruneOrphans()
    local a, all = accountsDB(), linkedDB(false)
    if not a or not all then return end
    for id in pairs(all) do
        if type(a.links[id]) ~= "table" then all[id] = nil end
    end
end

--- Redraw Core » Upgrades if it's the page showing.
local function refreshSettings()
    local S = F.Settings
    if S and S.frame and S.frame:IsShown() and S.currentModule == "core"
        and S.currentCategory == "upgrades" and S.BuildPane then
        pcall(S.BuildPane, S, true)
    end
end

-------------------------------------------------------------------- Codec

-- A record is one line: key~name~realm~faction~class~money~bankStamp~
-- bags~bank~stamp, with bags and bank as "itemID:count,..." in itemID
-- order. Its hash leaves out the stamp (it changes with every count, even
-- when nothing else did), so an unchanged character is never sent again.

local function num(v)
    if type(v) ~= "number" or v ~= v or math.abs(v) >= 1e15 then return "" end
    return string.format("%d", math.floor(v))
end

local function packCounts(t)
    local ids = {}
    if type(t) == "table" then
        for id, n in pairs(t) do
            if type(id) == "number" and type(n) == "number" and n >= 1 then ids[#ids + 1] = id end
        end
    end
    table.sort(ids)
    local out = {}
    for i, id in ipairs(ids) do out[i] = num(id) .. ":" .. num(t[id]) end
    return table.concat(out, ",")
end

local function unpackCounts(s)
    local out = {}
    for id, n in string.gmatch(s or "", "(%d+):(%d+)") do
        id, n = tonumber(id), tonumber(n)
        if id and n and n >= 1 and n < 1e7 then out[id] = n end
    end
    return out
end

--- The record's line and its hash.
local function packRecord(key, r)
    local core = table.concat({ esc(key), esc(r.name), esc(r.realm), esc(r.faction), esc(r.class),
        num(r.money), num(r.bankStamp), packCounts(r.bags), packCounts(r.bank) }, "~")
    return core .. "~" .. num(r.stamp), hashOf(core)
end

local function unpackRecord(s)
    local f = split(s, "~")
    if #f ~= 10 then return nil end
    local key = unesc(f[1])
    if key == "" or #key > 80 then return nil end
    local function text(v)
        v = unesc(v)
        if v == "" or #v > 60 then return nil end
        return v
    end
    return key, {
        name = text(f[2]), realm = text(f[3]), faction = text(f[4]), class = text(f[5]),
        money = tonumber(f[6]), bankStamp = tonumber(f[7]),
        bags = unpackCounts(f[8]), bank = unpackCounts(f[9]), stamp = tonumber(f[10]),
    }
end

--- This account's records packed: { { key, packed, hash }, ... } by key.
local function ownPacked()
    local list = {}
    for key, r in pairs(ownRecords()) do
        if type(key) == "string" and type(r) == "table" then
            local packed, h = packRecord(key, r)
            list[#list + 1] = { key = key, packed = packed, hash = h }
        end
    end
    table.sort(list, function(x, y) return x.key < y.key end)
    return list
end

--- "R" + every character's key + the records `only(entry)` picks (all
--- when nil), ";" between them. Returns it and how many records it holds.
local function recordsPayload(list, only)
    local keys, recs = {}, {}
    for i, e in ipairs(list) do
        keys[i] = esc(e.key)
        if not only or only(e) then recs[#recs + 1] = e.packed end
    end
    local out = "R" .. table.concat(keys, ",")
    if #recs > 0 then out = out .. ";" .. table.concat(recs, ";") end
    return out, #recs
end

--- keys, { [key] = record } - or nil when anything in it is damaged.
local function parseRecords(payload)
    if type(payload) ~= "string" or payload:sub(1, 1) ~= "R" then return nil end
    local parts = split(payload:sub(2), ";")
    local keys = {}
    for _, k in ipairs(split(parts[1] or "", ",")) do
        if k ~= "" then keys[#keys + 1] = unesc(k) end
    end
    if #keys > MAX_CHARS then return nil end
    local recs = {}
    for i = 2, #parts do
        local key, r = unpackRecord(parts[i])
        if not key then return nil end
        recs[key] = r
    end
    return keys, recs
end

-- The linked accounts changed (characters, a link gone, a new name, new
-- details): core's alt lists (Core/Alts.lua) rebuild at once instead of on
-- their next look. Every window showing alts redraws on it, so: never in a
-- fight (once it's over instead), and fresher ages alone (a T2, about once
-- a minute while the other account plays) at most once per STAMPS_EVERY.
local STAMPS_EVERY = 120
local linkedLast = -STAMPS_EVERY   -- GetTime() of the last broadcast
local linkedDue                    -- a broadcast waiting: its token
local linkedAfterFight = false

local function broadcastLinked()
    linkedDue = nil
    if InCombatLockdown and InCombatLockdown() then
        linkedAfterFight = true
        return
    end
    linkedAfterFight = false
    linkedLast = GetTime()
    if F.Registry and F.Registry.Broadcast then F.Registry:Broadcast("FG_ALTS_CHANGED", nil, "linked") end
end

--- `stampsOnly`: only ages moved - it may wait a little.
local function linkedChanged(stampsOnly)
    if InCombatLockdown and InCombatLockdown() then
        linkedAfterFight = true
        return
    end
    if not stampsOnly then
        broadcastLinked()
        return
    end
    if linkedDue then return end
    local left = linkedLast + STAMPS_EVERY - GetTime()
    if left <= 0 or not (C_Timer and C_Timer.After) then
        broadcastLinked()
        return
    end
    local token = {}
    linkedDue = token
    C_Timer.After(left, function()
        if linkedDue == token then broadcastLinked() end
    end)
end

do
    local fight = CreateFrame("Frame")
    fight:RegisterEvent("PLAYER_REGEN_ENABLED")
    fight:SetScript("OnEvent", function()
        if linkedAfterFight then broadcastLinked() end
    end)
end

--- The account's characters become exactly `keys`: new records where
--- sent, the ones already held where not. An entry under another id with
--- any of the same characters is this account too: it goes.
--- `quiet`: the caller says so itself (a paste brings details after it).
local function applyRecords(id, l, keys, recs, quiet)
    replaceOld(id, l, function(o) return holdsKeys(o, keys) end)
    local old, new = l.chars or {}, {}
    for _, key in ipairs(keys) do new[key] = recs[key] or old[key] end
    l.chars = new
    l.updated = (F.Now and F.Now() or time())
    -- A character the account no longer has: its details go too.
    pruneLinked(id, new)
    if not quiet then linkedChanged() end
end

--- "S" + "key:hash" for every character of theirs we hold.
local function holdingsPayload(l)
    local parts = {}
    for key, r in pairs(l.chars or {}) do
        if type(key) == "string" and type(r) == "table" then
            local _, h = packRecord(key, r)
            parts[#parts + 1] = esc(key) .. ":" .. h
        end
    end
    table.sort(parts)
    return "S" .. table.concat(parts, ",")
end

local function parseHoldings(payload)
    local have = {}
    for pair in string.gmatch(payload:sub(2), "[^,]+") do
        local k, h = pair:match("^(.*):(%x+)$")
        if k then have[unesc(k)] = h end
    end
    return have
end

------------------------------------------------- Details codec (sync v2)

-- One part's data is a value written as text: "s" text, "n" number, "t" /
-- "f", or "{" items "}" - each item a value (the next in a list) or
-- key=value, "," between them. Keys go in a fixed order, so the same data
-- always gives the same text, and so the same hash. Text can't hold the
-- separators (; ~ , { } =), |, % or control characters.

local function cesc(s)
    return (s:gsub("[%%;~,{}=|%c]", function(c) return string.format("%%%02X", string.byte(c)) end))
end

local function keyOrder(x, y)
    local tx, ty = type(x), type(y)
    if tx ~= ty then return tx == "number" end
    return x < y
end

--- Write `v` onto `out`; false when it can't be written (a function, a
--- table too deep, a text too long, more values than `budget.n`...): left
--- out. The same limits the reading side keeps (decodeAt), so what is sent
--- is never refused there.
local function encodeInto(v, out, depth, budget)
    budget.n = budget.n - 1
    if budget.n < 0 then return false end
    local t = type(v)
    if t == "string" then
        local e = cesc(v)
        if #e > CODEC_TEXT * 3 then return false end
        out[#out + 1] = "s" .. e
    elseif t == "number" then
        if v ~= v or math.abs(v) >= 1e15 then return false end
        out[#out + 1] = (v == math.floor(v)) and string.format("n%.0f", v) or string.format("n%.17g", v)
    elseif t == "boolean" then
        out[#out + 1] = v and "t" or "f"
    elseif t == "table" then
        if depth >= CODEC_DEPTH then return false end
        local parts, n = {}, 0
        while v[n + 1] ~= nil do
            local sub = {}
            if encodeInto(v[n + 1], sub, depth + 1, budget) == false then break end
            n = n + 1
            parts[n] = table.concat(sub)
        end
        local keys = {}
        for k in pairs(v) do
            local tk = type(k)
            if tk == "string" or (tk == "number" and k == k and not (k >= 1 and k <= n and k == math.floor(k))) then
                keys[#keys + 1] = k
            end
        end
        table.sort(keys, keyOrder)
        for _, k in ipairs(keys) do
            local kk, vv = {}, {}
            if encodeInto(k, kk, depth + 1, budget) ~= false and encodeInto(v[k], vv, depth + 1, budget) ~= false then
                parts[#parts + 1] = table.concat(kk) .. "=" .. table.concat(vv)
            end
        end
        out[#out + 1] = "{" .. table.concat(parts, ",") .. "}"
    else
        return false
    end
    return true
end

--- A value as text, or nil.
local function encode(v)
    local out = {}
    if encodeInto(v, out, 0, { n = CODEC_NODES }) == false then return nil end
    return table.concat(out)
end

--- Decoded text never keeps a | (as unesc).
local function cunesc(s)
    s = s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
    return (s:gsub("|", ""))
end

--- The value at `pos` and where the next thing starts; nil, nil when the
--- text is damaged or too big (`budget.n` values at most).
local function decodeAt(s, pos, depth, budget)
    budget.n = budget.n - 1
    if budget.n < 0 then return nil, nil end
    local c = string.sub(s, pos, pos)
    if c == "{" then
        if depth >= CODEC_DEPTH then return nil, nil end
        local t, n = {}, 0
        pos = pos + 1
        if string.sub(s, pos, pos) == "}" then return t, pos + 1 end
        while true do
            local v, after = decodeAt(s, pos, depth + 1, budget)
            if not after then return nil, nil end
            pos = after
            local d = string.sub(s, pos, pos)
            if d == "=" then
                local tk = type(v)
                if tk ~= "string" and tk ~= "number" then return nil, nil end
                local x, after2 = decodeAt(s, pos + 1, depth + 1, budget)
                if not after2 then return nil, nil end
                t[v] = x
                pos = after2
                d = string.sub(s, pos, pos)
            else
                n = n + 1
                t[n] = v
            end
            if d == "}" then return t, pos + 1 end
            if d ~= "," then return nil, nil end
            pos = pos + 1
        end
    elseif c == "s" or c == "n" then
        local stop = string.find(s, "[,{}=]", pos + 1) or (#s + 1)
        local raw = string.sub(s, pos + 1, stop - 1)
        if c == "n" then
            local x = tonumber(raw)
            if not x or x ~= x or math.abs(x) >= 1e15 then return nil, nil end
            return x, stop
        end
        if #raw > CODEC_TEXT * 3 then return nil, nil end
        return cunesc(raw), stop
    elseif c == "t" then
        return true, pos + 1
    elseif c == "f" then
        return false, pos + 1
    end
    return nil, nil
end

--- The value in a text, or nil when it's damaged.
local function decode(s)
    if type(s) ~= "string" or s == "" then return nil end
    local v, after = decodeAt(s, 1, 0, { n = CODEC_NODES })
    if not after or after ~= #s + 1 then return nil end
    return v
end

------------------------------------------------- Details parts (sync v2)

-- What goes across of each character, part by part, in this order. tier
-- "full": only when both accounts turned accounts.syncFull on. stamps: the
-- at.X names (Core/AltStore.lua) that say how old the part is. kind: what
-- a received part must be. A module's own part (F.Alts:RegisterSection
-- with sync = true or "full", and optional encode/decode) goes too.

-- Never sent, whatever a module asks: completed quests, letters, macro
-- text, item names, the recipe catalog, settings-like lists.
local NEVER = {
    pending = true, letters = true, done = true, itemNames = true, namesLocale = true, catalog = true,
    recipes2 = true, requests = true, intents = true, noSuggest = true, probe = true, accountBank = true,
    linked = true,
}

-- The level, XP, ruleset and skills part: these fields of the record.
-- guid: who the character is, whatever its name (a rename, a reset
-- account id) - kept with the details, never shown.
local META_FIELDS = {
    race = "string", level = "number", xp = "number", xpMax = "number", rested = "number",
    resting = "boolean", logoutAt = "number", rules = "table", prof = "number", stats = "table",
    guid = "string",
}

local MAIL_KEEP = { "items", "money", "cod", "letters", "total", "partial" }
local AH_KEEP = { "id", "q", "u", "exp", "est", "s", "x" }   -- x = suffix (Auction 2.8.10)
local AH_MAX = 60              -- as many as ForeverForge Auction saves (MyAuctions MAX_SAVED)

local function pick(t, keep)
    if type(t) ~= "table" then return nil end
    local out, any = {}, false
    for _, k in ipairs(keep) do
        if t[k] ~= nil then out[k], any = t[k], true end
    end
    return any and out or nil
end

local function buildMeta(r, key)
    local v, any = {}, false
    for f, kind in pairs(META_FIELDS) do
        if f ~= "stats" and type(r[f]) == kind then v[f], any = r[f], true end
    end
    -- The three stats it ranks gear by (Core/AltCapture.lua keeps them with
    -- its settings): what the other account's upgrade arrows need.
    local AS = F.AltStore
    local m = AS and AS.Meta and call(AS.Meta, key)
    local st = type(m) == "table" and type(m.stats) == "table" and m.stats or nil
    if st and (st.s1 or st.s2 or st.s3) then v.stats, any = { s1 = st.s1, s2 = st.s2, s3 = st.s3 }, true end
    return any and v or nil
end

-- Professions without each line's own read time (it moves at every
-- login): the part's stamp stands in for it on the other side.
local function buildProfs(r)
    if type(r.profs) ~= "table" then return nil end
    local out, any = {}, false
    for line, p in pairs(r.profs) do
        if type(p) == "table" then out[line], any = { s = p.s, m = p.m, n = p.n }, true end
    end
    return any and out or nil
end

local function buildAH(r)
    if type(r.ah) ~= "table" then return nil end
    local out = {}
    for _, e in ipairs(r.ah) do
        if #out >= AH_MAX then break end
        local x = pick(e, AH_KEEP)
        if x then out[#out + 1] = x end
    end
    return out
end

-- Long "a,b,c" lists (known recipes, reputation) go as a list, one value
-- each: as one text they'd soon pass a text value's limit (CODEC_TEXT).
-- The receiving side joins them back, so the record keeps its shape.

--- "id,id,..." -> { id, id, ... }.
local function idList(s)
    if type(s) ~= "string" then return nil end
    local out = {}
    for x in string.gmatch(s, "%d+") do out[#out + 1] = tonumber(x) end
    return out
end

--- { id, id, ... } -> "id,id,...", only whole numbers; nil when not a list.
local function idText(t)
    if type(t) ~= "table" then return nil end
    local out = {}
    for _, x in ipairs(t) do
        if type(x) == "number" and x >= 0 and x < 1e10 and x == math.floor(x) then out[#out + 1] = string.format("%d", x) end
    end
    return table.concat(out, ",")
end

-- Recipe summary: skill per profession; the learned list only in full.
local function buildRecipes(r, _, full)
    if type(r.recipes) ~= "table" then return nil end
    local out, any = {}, false
    for line, p in pairs(r.recipes) do
        if type(p) == "table" then
            out[line] = { s = p.s, m = p.m, at = p.at, n = p.n, learned = full and idList(p.learned) or nil }
            any = true
        end
    end
    return any and out or nil
end

--- A received recipe summary: the learned lists as text again, and only
--- while this side has the full tier on.
local function takeRecipes(v)
    local full = fullOn()
    for _, p in pairs(v) do
        if type(p) == "table" then p.learned = full and idText(p.learned) or nil end
    end
    return v
end

-- Reputation ("id:reaction:cur:max,..." - Core/AutoQuest.lua's) as a list.
local function buildRep(r)
    if type(r.rep) ~= "string" then return nil end
    local out = {}
    for e in string.gmatch(r.rep, "[^,]+") do out[#out + 1] = e end
    return out
end

local function takeRep(v)
    local out = {}
    for _, e in ipairs(v) do
        if type(e) == "string" and e:match("^%d+:%-?%d+:%-?%d+:%-?%d+$") then out[#out + 1] = e end
    end
    return table.concat(out, ",")
end

-- Macro names and icons; never their text.
local function buildMacros(r)
    local m = r.macros
    if type(m) ~= "table" or type(m.list) ~= "table" then return nil end
    local list = {}
    for _, e in ipairs(m.list) do
        if type(e) == "table" and type(e.n) == "string" then list[#list + 1] = { n = e.n, i = e.i } end
    end
    return { v = m.v, list = list }
end

-- Open quests and the quest items carried; never which ones are done.
local function buildQuests(r)
    local q = r.quests
    if type(q) ~= "table" then return nil end
    local log = type(q.log) == "table" and q.log or nil
    local starts = type(q.starts) == "table" and q.starts or nil
    if not log and not starts then return nil end
    return { log = log, starts = starts }
end

local PARTS = {
    { name = "meta", kind = "table", stamps = { "xp", "rules", "prof", "level" }, build = buildMeta },
    { name = "free", kind = "table", stamps = { "free", "bankFree" } },
    { name = "equip", kind = "table", stamps = { "equip" } },
    { name = "gear", kind = "table", stamps = { "gear" } },
    { name = "profs", kind = "table", stamps = { "profs" }, build = buildProfs, innerAt = true },
    { name = "mail", kind = "table", stamps = { "mail" }, build = function(r) return pick(r.mail, MAIL_KEEP) end },
    { name = "ah", kind = "table", stamps = { "ah" }, build = buildAH },
    { name = "recipes", kind = "table", stamps = { "recipes" }, build = buildRecipes, take = takeRecipes },
    { name = "macros", kind = "table", stamps = { "macros" }, build = buildMacros },
    { name = "rep", kind = "table", tier = "full", stamps = { "rep" }, build = buildRep, take = takeRep },
    { name = "quests", kind = "table", tier = "full", stamps = { "quests" }, build = buildQuests },
}
local BUILTIN = {}
for _, p in ipairs(PARTS) do
    BUILTIN[p.name] = p
    p.allowed = {}
    for _, s in ipairs(p.stamps) do p.allowed[s] = true end
end

local function validPart(name)
    if type(name) ~= "string" or #name > SECTION_NAME_MAX or not name:match("^%a[%w_]*$") then return false end
    if NEVER[name] then return false end
    if BUILTIN[name] then return true end
    local AS = F.AltStore
    return not (AS and type(AS.RESERVED) == "table" and AS.RESERVED[name])
end

--- The stamp names a part may carry.
local function allowedStamps(name)
    local p = BUILTIN[name]
    return p and p.allowed or { [name] = true }
end

--- "full" for a part of the full tier (built in, or a module's registered
--- with sync = "full"), else nil.
local function partTier(name)
    local p = BUILTIN[name]
    if p then return p.tier end
    local A = F.Alts
    local spec = A and A.Section and call(A.Section, A, name)
    return (type(spec) == "table" and spec.sync == "full") and "full" or nil
end

--- Did a module register this section with sync = false (keep it on this
--- account)? A module's own part then never goes, nor a built-in part
--- sent as it is saved (free, equip, gear). Built-in parts with their own
--- builder send only their safe fields: "macros" goes as names and icons,
--- never macro text.
local function keptHere(name)
    local A = F.Alts
    local spec = A and A.Section and call(A.Section, A, name)
    return type(spec) == "table" and spec.sync == false
end

--- A module's parts on this record that ask to be sent, by name (never
--- one registered with sync = false).
local function moduleParts(r)
    local out = {}
    local A = F.Alts
    if not (A and A.Section) then return out end
    for k in pairs(r) do
        if type(k) == "string" and not BUILTIN[k] and validPart(k) then
            local spec = call(A.Section, A, k)
            if type(spec) == "table" and (spec.sync == true or spec.sync == "core" or spec.sync == "full") then
                out[#out + 1] = { name = k, tier = spec.sync == "full" and "full" or nil, stamps = { k }, module = spec }
            end
        end
    end
    table.sort(out, function(x, y) return x.name < y.name end)
    return out
end

local function stampNum(v)
    if type(v) ~= "number" or v ~= v or v < 0 or v >= 1e12 then return nil end
    return string.format("%.0f", math.floor(v))
end

--- A received stamp, never ahead of this clock.
local function clampStamp(t)
    local now = F.Now and F.Now() or time()
    if t > now + STAMP_SKEW then return now end
    return t
end

--- "xp:1790000000.rules:1790000000.level:e" - a part's stamps (e: an
--- estimate).
local function packStamps(r, names)
    local out = {}
    local at = type(r.at) == "table" and r.at or {}
    local est = type(r.est) == "table" and r.est or {}
    for _, name in ipairs(names) do
        local t = stampNum(at[name])
        if t or est[name] then out[#out + 1] = name .. ":" .. (est[name] and "e" or "") .. (t or "") end
    end
    return table.concat(out, ".")
end

--- { [name] = { at, est } } from that text, only the `allowed` names.
local function unpackStamps(s, allowed)
    local out = {}
    for name, e, t in string.gmatch(s or "", "(%a[%w_]*):(e?)(%d*)") do
        if allowed[name] then out[name] = { at = tonumber(t), est = e == "e" } end
    end
    return out
end

--- Each of this account's characters with its parts, the most recently
--- played first: { { key, v1 (counts hash), stamp, bagsStamp, bagsEst,
--- seen, parts = { { name, data, hash, stamps } } } }. `full`: the full
--- tier too.
local function ownParts(full)
    local AS = F.AltStore
    local recs = ownRecords()
    local out = {}
    for _, e in ipairs(ownPacked()) do
        local ir = recs[e.key]
        local c = { key = e.key, v1 = e.hash, stamp = ir.stamp, bagsStamp = ir.bagsStamp, bagsEst = ir.bagsEst, parts = {} }
        local r = AS and AS.Char and call(AS.Char, e.key)
        if type(r) == "table" then
            c.seen = r.seen
            local specs = {}
            for _, p in ipairs(PARTS) do specs[#specs + 1] = p end
            for _, p in ipairs(moduleParts(r)) do specs[#specs + 1] = p end
            for _, p in ipairs(specs) do
                if p.tier ~= "full" or full then
                    local value
                    if p.module then
                        value = r[p.name]
                        if type(p.module.encode) == "function" then value = call(p.module.encode, value) end
                    elseif p.build then
                        value = call(p.build, r, e.key, full)
                    elseif not keptHere(p.name) then
                        value = r[p.name]
                    end
                    if p.kind and type(value) ~= p.kind then value = nil end
                    local data = value ~= nil and encode(value) or nil
                    if data then
                        c.parts[#c.parts + 1] = { name = p.name, data = data, hash = hashOf(data), stamps = packStamps(r, p.stamps) }
                    end
                end
            end
        end
        out[#out + 1] = c
    end
    table.sort(out, function(x, y)
        local tx, ty = x.seen or x.stamp or 0, y.seen or y.stamp or 0
        if tx ~= ty then return tx > ty end
        return x.key < y.key
    end)
    return out
end

--- key~part~stamps~data, or key~part~~- for a part that's gone.
local function partEntry(key, p) return esc(key) .. "~" .. p.name .. "~" .. p.stamps .. "~" .. p.data end
local function goneEntry(key, name) return esc(key) .. "~" .. name .. "~~-" end

--- key~counts hash~stamp~bags stamp~seen~part/hash/stamps,... The counts'
--- stamps only when the other side holds these counts (`countsHeld`), a
--- part's only when it holds that part's data (`held` = { [part] = hash }):
--- a fresh age never lands on old data. `coarse`: "last seen" to
--- SEEN_STEP only - what decides whether the entry goes again (it moves at
--- every read while that character plays; minutes don't matter there).
local SEEN_STEP = 300
local function stampEntry(c, held, countsHeld, coarse)
    local counts = countsHeld and c.v1 or ""
    local stamp, bags = "", ""
    if counts ~= "" then
        stamp = stampNum(c.stamp) or ""
        local b = stampNum(c.bagsStamp)
        if b then bags = (c.bagsEst and "e" or "") .. b end
    end
    local parts = {}
    for _, p in ipairs(c.parts) do
        if held and held[p.name] == p.hash and p.stamps ~= "" then
            parts[#parts + 1] = p.name .. "/" .. p.hash .. "/" .. p.stamps
        end
    end
    local seen = c.seen
    if coarse and type(seen) == "number" then seen = seen - seen % SEEN_STEP end
    return table.concat({ esc(c.key), counts, stamp, bags, stampNum(seen) or "", table.concat(parts, ",") }, "~")
end

--- "C2H" + tier + ";" + what this side holds of the account's details
--- (asks for what changed).
local function partsHoldingsPayload(id)
    local parts = {}
    for key, s in pairs(linkedOf(id, false) or {}) do
        if type(key) == "string" and type(s) == "table" and type(s.h) == "table" then
            local hs = {}
            for name, h in pairs(s.h) do hs[#hs + 1] = name .. "/" .. h end
            table.sort(hs)
            parts[#parts + 1] = esc(key) .. "~" .. table.concat(hs, ",")
        end
    end
    table.sort(parts)
    return "C2H" .. (fullOn() and "f" or "c") .. ";" .. table.concat(parts, ";")
end

--- tier, { [key] = { [part] = hash } } - or nil.
local function parsePartsHoldings(payload)
    local tier = payload:sub(4, 4)
    if (tier ~= "c" and tier ~= "f") or payload:sub(5, 5) ~= ";" then return nil end
    local have, n = {}, 0
    for entry in string.gmatch(payload:sub(6), "[^;]+") do
        local k, list = entry:match("^([^~]*)~(.*)$")
        if k and k ~= "" and n < MAX_CHARS then
            local hs = {}
            for name, h in string.gmatch(list, "(%a[%w_]*)/(%x+)") do hs[name] = h end
            have[unesc(k)] = hs
            n = n + 1
        end
    end
    return tier, have
end

-- Receiving.

local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

--- A part's stamps from its text: `newerOnly` (a T) moves a stamp only
--- forward; otherwise (new data) they become exactly these.
local function setStamps(rec, name, text, newerOnly)
    local allowed = allowedStamps(name)
    local got = unpackStamps(text, allowed)
    local moved = false
    if not newerOnly then
        for s in pairs(allowed) do rec.at[s], rec.est[s] = nil, nil end
    end
    for s, v in pairs(got) do
        local t = v.at and clampStamp(v.at)
        if not newerOnly or (t and (rec.at[s] == nil or t > rec.at[s])) then
            rec.at[s], rec.est[s] = t, v.est or nil
            moved = true
        end
    end
    -- Each profession line's own read is the part's.
    local p = BUILTIN[name]
    if p and p.innerAt and type(rec[name]) == "table" then
        for _, e in pairs(rec[name]) do
            if type(e) == "table" then e.at = rec.at[name] end
        end
    end
    return moved
end

local function clearPart(slot, name)
    local rec = slot.rec
    if name == "meta" then
        for f in pairs(META_FIELDS) do rec[f] = nil end
    else
        rec[name] = nil
    end
    for s in pairs(allowedStamps(name)) do rec.at[s], rec.est[s] = nil, nil end
    slot.h[name] = nil
end

--- Store a received part; false when it isn't what that part must be.
local function setPart(slot, name, value)
    local rec = slot.rec
    if name == "meta" then
        if type(value) ~= "table" then return false end
        for f, kind in pairs(META_FIELDS) do
            local x = value[f]
            rec[f] = (type(x) == kind) and x or nil
        end
        return true
    end
    local p = BUILTIN[name]
    if p then
        if p.kind and type(value) ~= p.kind then return false end
        if p.take then
            value = call(p.take, value)
            if value == nil then return false end
        end
    else
        local A = F.Alts
        local spec = A and A.Section and call(A.Section, A, name)
        if type(spec) == "table" and type(spec.decode) == "function" then
            value = call(spec.decode, value)
            if value == nil then return false end
        end
    end
    rec[name] = value
    return true
end

--- Apply a C2D body (after "C2D;"): how many parts changed. A damaged
--- entry is skipped, never the whole transfer. A full-tier part while
--- this side has the full tier off is skipped too (one still on its way
--- after it was switched off).
local function applyParts(id, body)
    local store = linkedOf(id, true)
    if not store or type(body) ~= "string" then return 0 end
    local chars, n = count(store), 0
    local guids = {}
    local full = fullOn()
    for entry in string.gmatch(body, "[^;]+") do
        local f = split(entry, "~")
        if #f == 4 then
            local key, name = unesc(f[1]), f[2]
            if key ~= "" and #key <= 80 and validPart(name) and (full or f[4] == "-" or partTier(name) ~= "full") then
                local slot = slotOf(store, key, false)
                if f[4] == "-" then
                    if slot and slot.h[name] then
                        clearPart(slot, name)
                        n = n + 1
                    end
                else
                    if not slot and chars < MAX_CHARS then
                        slot = slotOf(store, key, true)
                        chars = chars + 1
                    end
                    if slot and (slot.h[name] or count(slot.h) < SECTION_MAX) then
                        local value = decode(f[4])
                        if value ~= nil and setPart(slot, name, value) then
                            slot.h[name] = hashOf(f[4])
                            setStamps(slot.rec, name, f[3], false)
                            n = n + 1
                            if name == "meta" and type(slot.rec.guid) == "string" then guids[#guids + 1] = slot.rec end
                        end
                    end
                end
            end
        end
    end
    -- A character another linked entry holds under the same GUID: that
    -- entry is this account too (a reset id, a renamed character).
    if #guids > 0 then
        local a = accountsDB()
        local l = a and a.links[id]
        if type(l) == "table" then
            local all = linkedDB(false) or {}
            -- After launch only a character read since launch counts: a
            -- fresh realm can hand a new character the GUID of a beta one
            -- still in another link's old details.
            local AS = F.AltStore
            local launch = AS and AS.Launch and AS.Epoch and AS.Epoch() == "live" and AS.Launch() or nil
            local function fresh(rec)
                if not launch then return true end
                local newest = math.max(tonumber(rec.seen) or 0, tonumber(rec.stamp) or 0)
                for _, t in pairs(type(rec.at) == "table" and rec.at or {}) do
                    if type(t) == "number" and t > newest then newest = t end
                end
                return newest >= launch
            end
            -- (Both sides: an old beta character coming in says nothing either.)
            local want, any = {}, false
            for _, rec in ipairs(guids) do
                if fresh(rec) then want[rec.guid], any = true, true end
            end
            if not any then return n end
            replaceOld(id, l, function(o)
                for other, entry in pairs(a.links) do
                    if entry == o then
                        for _, sl in pairs(type(all[other]) == "table" and all[other] or {}) do
                            if type(sl) == "table" and type(sl.rec) == "table" and want[sl.rec.guid] and fresh(sl.rec) then return true end
                        end
                    end
                end
                return false
            end)
        end
    end
    return n
end

--- Apply a T2 body (after "T2;"): how many stamps moved. Only where this
--- side holds the same data (the counts' hash, each part's hash).
local function applyStamps(id, l, body)
    local store = linkedOf(id, true)
    if not store or type(body) ~= "string" then return 0 end
    local n = 0
    for entry in string.gmatch(body, "[^;]+") do
        local f = split(entry, "~")
        if #f == 6 then
            local key = unesc(f[1])
            local r = type(l.chars) == "table" and l.chars[key]
            if type(r) == "table" and f[2] ~= "" then
                local _, h = packRecord(key, r)
                if h == f[2] then
                    -- The counts' stamps aren't in their hash: only a T moves them.
                    local t = tonumber(f[3])
                    if t then
                        t = clampStamp(t)
                        if type(r.stamp) ~= "number" or t > r.stamp then
                            r.stamp = t
                            n = n + 1
                        end
                    end
                    local e, b = f[4]:match("^(e?)(%d+)$")
                    b = tonumber(b)
                    if b then
                        b = clampStamp(b)
                        if type(r.bagsStamp) ~= "number" or b > r.bagsStamp or (b == r.bagsStamp and r.bagsEst and e == "") then
                            r.bagsStamp, r.bagsEst = b, (e == "e") or nil
                            n = n + 1
                        end
                    end
                end
            end
            local slot = slotOf(store, key, type(r) == "table" or store[key] ~= nil)
            if slot then
                local seen = tonumber(f[5])
                if seen then
                    seen = clampStamp(seen)
                    if type(slot.rec.seen) ~= "number" or seen > slot.rec.seen then
                        slot.rec.seen = seen
                        n = n + 1
                    end
                end
                for item in string.gmatch(f[6], "[^,]+") do
                    local name, ph, st = item:match("^(%a[%w_]*)/(%x+)/(.*)$")
                    if name and slot.h[name] == ph and setStamps(slot.rec, name, st, true) then n = n + 1 end
                end
            end
        end
    end
    return n
end

------------------------------------------------------------------ Sending

local R = (Enum and Enum.SendAddonMessageResult) or {}
local R_OK = R.Success or 0
local R_THROTTLE, R_CHANNEL_THROTTLE = R.AddonMessageThrottle or 3, R.ChannelThrottle or 8
-- The game holding addon messages for a moment (entering an instance):
-- it goes again, like a throttled one.
local R_LOCKDOWN = R.AddOnMessageLockdown or 11
local R_OFFLINE = R.TargetOffline or 12

local wait = 0
-- Transfer ids count up from a random start: two transfers never share
-- one, so their pieces can't be mixed.
local nextTid = math.random(1000, 9999)

local function lockdown()
    return C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() and true or false
end

--- Send one whisper now: "ok", "throttled", "offline" or "failed".
local function sendNow(m)
    local api = C_ChatInfo
    if not (api and api.SendAddonMessage) then return "failed" end
    if m.quiet then whispered[nameKey(m.to)] = GetTime() end
    local ok, res = pcall(api.SendAddonMessage, PREFIX, m.text, "WHISPER", m.to)
    if not ok then return "failed" end
    -- Older clients return true/false; this one a result code.
    if res == nil or res == true or res == R_OK then return "ok" end
    if res == R_THROTTLE or res == R_CHANNEL_THROTTLE or res == R_LOCKDOWN then return "throttled" end
    if res == R_OFFLINE then return "offline" end
    return "failed"
end

--- A transfer that can't arrive whole any more: the rest of its pieces
--- go, and the next check sends that account everything again.
--- Details (m.details): parts or stamps (what was in it was never marked as
--- theirs, so the next check sends it again - the counts are untouched), or
--- "ask" (our C2H: the next check says what we hold again).
local function dropTransfer(m)
    for i = #queue, 1, -1 do
        if queue[i].tid == m.tid then table.remove(queue, i) end
    end
    if not m.id then return end
    if m.details then
        local p = peers2[m.id]
        if p then
            if p.pushing == m.tid then p.pushing = nil end
            if p.pushingT == m.tid then p.pushingT = nil end
        end
        if m.details == "ask" then resend[m.id] = true end
        return
    end
    if pushing[m.id] == m.tid then pushing[m.id] = nil end
    theyHave[m.id] = {}
    resend[m.id] = true
end

--- Too much waiting: the oldest messages go - never a link message, the
--- transfer going out now, or the one `keep` just queued (a big transfer
--- may go over the limit on its own).
local function trim(keep)
    if #queue <= QUEUE_MAX then return end
    local going = queue[1] and queue[1].tid
    local i = 1
    while #queue > QUEUE_MAX and i <= #queue do
        local m = queue[i]
        if m.link or (m.tid and (m.tid == keep or m.tid == going)) then
            i = i + 1
        elseif m.tid then
            dropTransfer(m)
        else
            table.remove(queue, i)
        end
    end
end

--- `quiet`: the game's "No player named ..." for it is hidden (pings and
--- data; a link request's isn't - it's the answer). `opts`: link (goes
--- ahead of everything but other link messages: a link mustn't wait
--- behind a transfer), tid and id (a piece of a transfer to that
--- account), sent() and failed(result) (called once it went, or didn't).
local function enqueue(text, to, quiet, opts)
    local m = opts or {}
    m.text, m.to, m.quiet = text, to, quiet
    if m.link then
        local at = 1
        while queue[at] and queue[at].link do at = at + 1 end
        table.insert(queue, at, m)
    else
        queue[#queue + 1] = m
    end
    if not m.tid then trim() end
end

--- Their character logged off (or never was on): forget it's online and
--- drop what was still waiting to go to it.
local function wentOffline(name)
    local k = nameKey(name)
    for id, o in pairs(online) do
        if nameKey(o.name) == k then online[id], theyHave[id], pushing[id], peers2[id] = nil, nil, nil, nil end
    end
    for i = #queue, 1, -1 do
        local m = queue[i]
        if nameKey(m.to) == k then
            table.remove(queue, i)
            if m.id and m.tid and pushing[m.id] == m.tid then pushing[m.id] = nil end
            if m.failed then m.failed("offline") end
        end
    end
end

-- One message at a time, no faster than GAP and CPS allow. Held while the
-- game locks chat; a throttled message waits a second and goes again.
local pump = CreateFrame("Frame")
pump:SetScript("OnUpdate", function(_, elapsed)
    if #queue == 0 then return end
    wait = wait - elapsed
    if wait > 0 then return end
    if lockdown() then wait = 1 return end
    local m = queue[1]
    local res = sendNow(m)
    if res == "throttled" then wait = 1 return end
    table.remove(queue, 1)
    wait = math.max(GAP, (#m.text + 40) / CPS)
    if res == "ok" then
        if m.sent then m.sent() end
        return
    end
    if m.tid then dropTransfer(m) end
    if res == "offline" then wentOffline(m.to) end
    if m.failed then m.failed(res) end
end)

--- A payload to their character `to` (account `id`), in pieces. `done()`
--- is called once the last piece has gone. `details`: a details transfer
--- (sync v2: "parts" or "ask"), see dropTransfer. Returns the transfer's
--- id, or nil when it's too big.
local function sendPayload(to, id, l, payload, done, details)
    local a = accountsDB()
    local n = math.max(1, math.ceil(#payload / PIECE))
    if not a or n > MAX_PIECES then return nil end
    nextTid = nextTid + 1
    local tid = nextTid
    for i = 1, n do
        enqueue(table.concat({ "D", PROTO, a.id, l.secret, tostring(tid), tostring(i), tostring(n),
            payload:sub((i - 1) * PIECE + 1, i * PIECE) }, "\t"), to, true,
            { tid = tid, id = id, sent = i == n and done or nil, details = details })
    end
    trim(tid)
    return tid
end

--- HELLO to their character `to`. `reply`: "1" a first one (answered with
--- "0", and each side says what it holds), "0" that answer, "2" checking
--- they're still on (answered with "3", nothing else).
local function sendHello(id, l, to, reply)
    local a = accountsDB()
    if not a then return end
    -- The ids this account had before go too, so the other side moves its
    -- entry for us to the new one.
    local old = type(a.oldIds) == "table" and table.concat(a.oldIds, ",") or ""
    enqueue(table.concat({ "H", PROTO, a.id, id, l.secret, reply, old }, "\t"), to, true, {
        id = id,
        sent = function() helloTo[nameKey(to)] = { id = id, at = GetTime() } end,
    })
end

local function markOnline(id, who)
    online[id] = { name = who, at = GetTime() }
    local a = accountsDB()
    local l = a and a.links[id]
    if type(l) == "table" then
        l.seenAs, l.seen = who, (F.Now and F.Now() or time())
        -- It answered with the secret: the link works after all.
        if l.broken then
            l.broken = nil
            refreshSettings()
        end
    end
end

-- Details (sync v2), below: called once counts have gone, so their stamps follow.
local pushParts

--- Send them what changed since what they said they hold. `always`: send
--- the list of names even when nothing changed (it answers their holdings,
--- so they know they're up to date). One transfer at a time: what's on
--- its way already counts.
local function pushChanges(id, always)
    local a = accountsDB()
    local l = a and a.links[id]
    local o, have = online[id], theyHave[id]
    if not (type(l) == "table" and l.secret and o and have) or pushing[id] or not syncOn() then return end
    local list = ownPacked()
    local mine, changed = {}, false
    for _, e in ipairs(list) do
        mine[e.key] = e.hash
        if have[e.key] ~= e.hash then changed = true end
    end
    for key in pairs(have) do
        if not mine[key] then changed = true end
    end
    if not changed and not always then return end
    local payload = recordsPayload(list, function(e) return have[e.key] ~= e.hash end)
    -- They hold it once the last piece has gone, not before: if a piece
    -- fails, the next check sends it all again.
    local tid
    tid = sendPayload(o.name, id, l, payload, function()
        if pushing[id] == tid then
            pushing[id] = nil
            theyHave[id] = mine
            -- They hold these counts now: the bag stamps can follow (T2).
            if peers2[id] then pushParts(id) end
        end
    end)
    pushing[id] = tid
end

--- Details (sync v2): ask a 2.0 core on the other side for what changed,
--- saying what this side holds. A 1.x core drops it unread.
local function askParts(to, id, l)
    if detailsOn() then sendPayload(to, id, l, partsHoldingsPayload(id), nil, "ask") end
end

--- Send a 2.0 core what changed in our characters' details since what it
--- said it holds: the stamps that moved (T2), then the parts (C2D), each
--- transfer at most SECTION_PIECES pieces. What doesn't fit goes in the
--- next transfer, a moment after this one. Only to accounts that asked.
--- Never more than the queue has room for (QUEUE_MAX): a full queue drops
--- its oldest transfer, so details wait their turn instead.
function pushParts(id)
    local p = peers2[id]
    local a = accountsDB()
    local l = a and a.links[id]
    local o = online[id]
    if not (p and type(p.have) == "table" and type(l) == "table" and type(l.secret) == "string" and o) then return end
    if not syncOn() or not detailsOn() then return end
    -- The counts first: once they've gone, this is called again (their
    -- stamps can follow then).
    if pushing[id] then return end
    -- Reading every character's parts is the heavy part: never in a fight
    -- (the next minute's check does it).
    if InCombatLockdown and InCombatLockdown() then return end
    -- Something on its way: look again once it has gone.
    if p.pushing or p.pushingT then p.again = true end
    if p.pushing and p.pushingT then return end
    -- Room left in the queue, in pieces (the next minute's check sends
    -- what doesn't fit now).
    local room = math.min(SECTION_PIECES, QUEUE_MAX - #queue)
    if room < 2 then return end
    local own = ownParts(fullOn() and p.tier == "f")
    local held = theyHave[id] or {}

    if not p.pushingT then
        local budget = room * PIECE - 8
        local list, sigs, size, more = {}, {}, 3, false
        for _, c in ipairs(own) do
            local countsHeld = held[c.key] == c.v1
            local sig = hashOf(stampEntry(c, p.have[c.key], countsHeld, true))
            if p.stamps[c.key] ~= sig then
                local e = stampEntry(c, p.have[c.key], countsHeld)
                if size + #e + 1 <= budget then
                    list[#list + 1], sigs[c.key], size = e, sig, size + #e + 1
                else
                    more = true
                end
            end
        end
        if #list > 0 then
            local payload = "T2;" .. table.concat(list, ";")
            local tid
            tid = sendPayload(o.name, id, l, payload, function()
                local q = peers2[id]
                if q and q.pushingT == tid then
                    q.pushingT = nil
                    for k, s in pairs(sigs) do q.stamps[k] = s end
                    if q.again or more then
                        q.again = nil
                        pushParts(id)
                    end
                end
            end, "parts")
            if tid then
                p.pushingT = tid
                room = room - math.ceil(#payload / PIECE)
            end
        end
    end

    if p.pushing then return end
    -- No room for parts now: once the stamps have gone.
    if room < 2 then
        if p.pushingT then p.again = true end
        return
    end
    local budget = room * PIECE - 8
    local list, sent, size, more = {}, {}, 4, false
    local function add(e, key, name, hash)
        if size + #e + 1 > budget then
            more = true
            return
        end
        list[#list + 1] = e
        sent[#sent + 1] = { key, name, hash }
        size = size + #e + 1
    end
    for _, c in ipairs(own) do
        local theirs = p.have[c.key] or {}
        local mine = {}
        for _, part in ipairs(c.parts) do
            mine[part.name] = true
            if theirs[part.name] ~= part.hash then
                local e = partEntry(c.key, part)
                -- A part too big for any transfer is never sent.
                if #e + 5 <= SECTION_PIECES * PIECE - 8 then add(e, c.key, part.name, part.hash) end
            end
        end
        for name in pairs(theirs) do
            if not mine[name] then add(goneEntry(c.key, name), c.key, name, false) end
        end
    end
    if #list == 0 then
        -- Nothing fitted the room left: once the stamps have gone.
        if more and p.pushingT then p.again = true end
        return
    end
    local tid
    tid = sendPayload(o.name, id, l, "C2D;" .. table.concat(list, ";"), function()
        local q = peers2[id]
        if not (q and q.pushing == tid) then return end
        q.pushing = nil
        for _, s in ipairs(sent) do
            local h = q.have[s[1]] or {}
            q.have[s[1]] = h
            h[s[2]] = s[3] or nil
        end
        -- A big roster: the rest goes next, after a moment.
        if more and C_Timer and C_Timer.After then
            C_Timer.After(SECTION_NEXT, function() pushParts(id) end)
        elseif q.again then
            q.again = nil
            pushParts(id)
        end
    end, "parts")
    p.pushing = tid
end

--- HELLO to the account's characters on this realm: the last one seen
--- online first, then this faction's (addon whispers don't cross
--- factions), then the rest, each the most recently played first. Only
--- full "First Surname" names: a bare first name is an old record, and
--- may be someone else's by now. Nor a character last online 60 days
--- ago or more: the HELLO carries the link's secret, and a name left that
--- long may have been deleted and taken by another player. (It still
--- answers when it says HELLO itself.) Returns how many.
local function helloAccount(id, l)
    if type(l.secret) ~= "string" or l.secret == "" then return 0 end
    local realm = F.RealmKey()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    -- (60 days as a plain number: this file is at Lua 5.1's limit of 200
    -- file-level locals.)
    local cutoff = (F.Now and F.Now() or time()) - 60 * 86400
    local function recent(t) return type(t) ~= "number" or t >= cutoff end
    local names, seen = {}, {}
    local function add(n)
        if type(n) == "string" and n:match("%S+ %S+") and not seen[nameKey(n)] and #names < HELLO_MAX then
            seen[nameKey(n)] = true
            names[#names + 1] = n
        end
    end
    if recent(l.seen) then add(l.seenAs) end
    local list = {}
    for _, r in pairs(l.chars or {}) do
        if type(r) == "table" and type(r.name) == "string" and (r.realm == nil or F.SameRealm(r.realm, realm))
            and recent(r.stamp) then
            list[#list + 1] = r
        end
    end
    local function ours(r) return (not faction or r.faction == nil or r.faction == faction) and 1 or 0 end
    table.sort(list, function(x, y)
        if ours(x) ~= ours(y) then return ours(x) > ours(y) end
        return (x.stamp or 0) > (y.stamp or 0)
    end)
    for _, r in ipairs(list) do add(r.name) end
    for _, n in ipairs(names) do sendHello(id, l, n, "1") end
    return #names
end

----------------------------------------------------------------- Receiving

local function onPayload(id, l, who, payload)
    local kind = payload:sub(1, 1)
    if kind == "S" then
        theyHave[id] = parseHoldings(payload)
        pushChanges(id, true)
    elseif kind == "R" then
        local keys, recs = parseRecords(payload)
        if not keys then return end
        applyRecords(id, l, keys, recs)
        l.via = "sync"
        if announce[id] then
            announce[id] = nil
            local n = 0
            for _ in pairs(l.chars) do n = n + 1 end
            say(string.format("%s is up to date: %d character%s, from %s.", l.name or "the other account",
                n, n == 1 and "" or "s", who))
        end
        refreshSettings()
    elseif kind == "C" then
        -- Details (sync v2). A 1.x core has no branch for C or T: it drops
        -- them, and never asks (C2H), so it's never sent any.
        if not detailsOn() then return end
        local op = payload:sub(2, 3)
        if op == "2H" then
            local tier, have = parsePartsHoldings(payload)
            if not tier then return end
            -- What they hold now; a transfer already on its way still counts.
            local old = peers2[id]
            peers2[id] = { tier = tier, have = have, stamps = {},
                pushing = old and old.pushing, pushingT = old and old.pushingT }
            pushParts(id)
        elseif op == "2D" and payload:sub(4, 4) == ";" then
            if applyParts(id, payload:sub(5)) > 0 then
                l.updated = (F.Now and F.Now() or time())
                linkedChanged()
            end
        end
    elseif kind == "T" then
        if not detailsOn() or payload:sub(2, 3) ~= "2;" then return end
        if applyStamps(id, l, payload:sub(4)) > 0 then linkedChanged(true) end
    elseif kind == "M" then
        -- A module's shared list (ACC:RegisterShare, below).
        if ACC.OnSharePayload then ACC.OnSharePayload(id, payload) end
    end
end

local function onPiece(who, p)
    if not syncOn() then return end
    local id, tid, i, n, piece = p[3], p[5], tonumber(p[6]), tonumber(p[7]), p[8]
    local l = linkFor(id, p[4])
    if not l or not piece or piece == "" or not (i and n and n >= 1 and n <= MAX_PIECES and i >= 1 and i <= n) then
        return
    end
    markOnline(id, who)
    local now = GetTime()
    for k, x in pairs(incoming) do
        if now - x.last > SILENCE then incoming[k] = nil end
    end
    local slot = nameKey(who) .. "/" .. tostring(tid)
    local x = incoming[slot]
    if not x then
        x = { n = n, got = 0, pieces = {}, from = id }
        incoming[slot] = x
    end
    if x.n ~= n or x.from ~= id then return end
    x.last = now
    if not x.pieces[i] then
        x.pieces[i] = piece
        x.got = x.got + 1
    end
    if x.got >= x.n then
        incoming[slot] = nil
        onPayload(id, l, who, table.concat(x.pieces))
    end
end

--- At most one "no" a minute to anyone (N, U): nobody can make this
--- character whisper them over and over.
local function mayAnswer(who)
    local k, now = nameKey(who), GetTime()
    if answered[k] and now - answered[k] < ANSWER_GAP then return false end
    answered[k] = now
    return true
end

--- A HELLO from an id we don't know, with the ids that account had before
--- (it got a new one): our entry under the old id moves to the new one -
--- when the secret matches and the sender is one of its characters.
local function migrate(a, who, id, olds, sec)
    if type(olds) ~= "string" or type(id) ~= "string" or not id:match("^%w+$") or #id > 16 or a.links[id] then
        return nil
    end
    for old in string.gmatch(olds, "%w+") do
        local o = linkFor(old, sec)
        if o and (next(o.chars) == nil or holdsName(o, who)) then
            a.links[id], a.links[old] = o, nil
            moveSession(old, id)
            moveLinked(old, id)
            return o
        end
    end
    return nil
end

local function onHello(who, p)
    if not syncOn() then return end
    local a = accountsDB()
    if not a then return end
    local id, reply = p[3], p[6]
    local l = isMe(a, p[4]) and (linkFor(id, p[5]) or migrate(a, who, id, p[7], p[5]))
    if not l then
        -- A link this account doesn't have (its settings were reset, it
        -- unlinked, or that name is someone else's now): say so, so the
        -- other side can tell the user to link again. Not while we wait
        -- for that character's answer to a link: its HELLO can come
        -- before the late answer does.
        local to = tostring(p[4] or "")
        local ask = linkAsk
        if ask and nameKey(ask.name) == nameKey(who) and (not ask.closed or GetTime() - ask.closed <= LATE_OK) then
            return
        end
        if type(id) == "string" and id:match("^%w+$") and #id <= 16 and to:match("^%w+$") and #to <= 16
            and mayAnswer(who) then
            -- With a hash of the secret it came with, so the other side
            -- knows which of its links this is about.
            enqueue(table.concat({ "U", PROTO, to, id, hashOf(tostring(p[5] or "")) }, "\t"), who, true)
        end
        return
    end
    markOnline(id, who)
    if reply == "2" then
        sendHello(id, l, who, "3")
    elseif reply ~= "3" then
        -- Their first HELLO gets one back, so they know who's online here.
        if reply == "1" then sendHello(id, l, who, "0") end
        sendPayload(who, id, l, holdingsPayload(l))
        askParts(who, id, l)
    end
end

--- "Unknown" from a character we just said HELLO to: the other side
--- doesn't have this link any more. Marked, and said once.
local function onUnknown(who, p)
    local a = accountsDB()
    local k = nameKey(who)
    local h = helloTo[k]
    if not a or not h or GetTime() - h.at > 60 or h.id ~= p[3] or not isMe(a, p[4]) then return end
    helloTo[k] = nil
    -- Another of its characters online with the secret outweighs this one
    -- (a name someone else has now).
    local o = online[h.id]
    if o and nameKey(o.name) ~= k then return end
    -- A HELLO sent before the two linked again (an older secret) says
    -- nothing about the new link.
    local l = a.links[h.id]
    if type(l) ~= "table" or type(l.secret) ~= "string" or hashOf(l.secret) ~= p[5] or l.broken then return end
    l.broken = true
    online[h.id], theyHave[h.id] = nil, nil
    say(string.format("%s doesn't know the link to this account any more (its ForeverForge settings were reset, or it was unlinked there). To keep %s up to date, link the two accounts again.",
        who, l.name or "it"))
    refreshSettings()
end

local function onLinkRequest(who, code, id)
    local a = accountsDB()
    if not a or type(id) ~= "string" or not id:match("^%w+$") or #id > 16 then return end
    local p = pendingCode
    -- No code showing: no answer at all.
    if not p or GetTime() > p.expires then return end
    if code ~= p.code then
        p.tries = p.tries + 1
        if p.tries >= CODE_TRIES then pendingCode = nil end
        if mayAnswer(who) then
            enqueue(table.concat({ "N", PROTO, tostring(code):sub(1, 16), "code" }, "\t"), who, false, { link = true })
        end
        return
    end
    -- The same id as this account, or as a linked account this character
    -- isn't one of: its settings folder was copied from one of them. It
    -- makes itself a new id and asks again (the code still works).
    local have = a.links[id]
    if id == a.id or (type(have) == "table" and type(have.secret) == "string" and have.secret ~= ""
        and type(have.chars) == "table" and next(have.chars) ~= nil and not holdsName(have, who)) then
        enqueue(table.concat({ "N", PROTO, code, "same" }, "\t"), who, false, { link = true })
        return
    end
    pendingCode = nil
    local l = linkOf(id)
    replaceOld(id, l, function(o) return holdsName(o, who) end)
    l.secret, l.linked, l.broken = p.secret, (F.Now and F.Now() or time()), nil
    enqueue(table.concat({ "K", PROTO, code, a.id, p.secret }, "\t"), who, false, {
        link = true,
        -- It never got the secret: undo, and the code works again.
        failed = function()
            if l.secret == p.secret then l.secret, l.linked = nil, nil end
            if a.links[id] == l and next(l.chars) == nil then a.links[id] = nil end
            forget(id)
            if not pendingCode and GetTime() <= p.expires then pendingCode = p end
            say("couldn't reach " .. who .. " to finish the link. Enter the code there again.")
            refreshSettings()
        end,
    })
    markOnline(id, who)
    announce[id] = true
    say(string.format("linked with %s's account. Its characters show as \"%s\" (rename it under Core \194\187 Upgrades).",
        who, l.name))
    if ACC.linkDialog and F.Widgets then
        F.Widgets:SetDialogText(ACC.linkDialog, "Linked with " .. who .. "'s account. Their characters arrive in a moment.")
    end
    sendHello(id, l, who, "1")
    refreshSettings()
end

--- The code this account typed, when `who` answers it: while we wait, and
--- for a while after we said "no answer", so a late answer still links.
local function askFor(who, code)
    local ask = linkAsk
    if not ask or code ~= ask.code or nameKey(who) ~= nameKey(ask.name) then return nil end
    if ask.closed and GetTime() - ask.closed > LATE_OK then return nil end
    return ask
end

local function onLinkAccepted(who, code, id, sec)
    local ask = askFor(who, code)
    if not ask then return end
    if type(id) ~= "string" or not id:match("^%w+$") or #id > 16 then return end
    if type(sec) ~= "string" or not sec:match("^%w+$") or #sec < 8 then return end
    linkAsk = nil
    local l = linkOf(id)
    replaceOld(id, l, function(o) return holdsName(o, who) end)
    l.secret, l.linked, l.broken = sec, (F.Now and F.Now() or time()), nil
    markOnline(id, who)
    announce[id] = true
    say(string.format("linked with %s's account%s. Its characters show as \"%s\" (rename it under Core \194\187 Upgrades).",
        who, ask.closed and " after all" or "", l.name))
    -- A late answer: their first HELLO came while this side didn't have
    -- the link yet, so this side starts the sync.
    if ask.closed then sendHello(id, l, who, "1") end
    refreshSettings()
end

local function onLinkRefused(who, code, why)
    if not askFor(who, code) then return end
    linkAsk = nil
    if why == "same" then
        local a = accountsDB()
        if a then
            -- Kept, and sent with each HELLO: the accounts linked to this
            -- one under the old id move their entry to the new one.
            local olds = type(a.oldIds) == "table" and a.oldIds or {}
            table.insert(olds, 1, a.id)
            while #olds > 3 do table.remove(olds) end
            a.oldIds = olds
            a.id = randomString(8, ID_CHARS)
        end
        say("this account had the same id as that one, or as an account linked to it (a settings folder was copied). It has a new id now: enter the code again.")
    else
        say(who .. " says that code is wrong or ran out. Press LINK ANOTHER ACCOUNT there for a new one.")
    end
end

--- UNLINK on the other side: this side forgets the link too.
local function onUnlinked(who, p)
    local a = accountsDB()
    if not a or not isMe(a, p[4]) then return end
    local id = p[3]
    local l = linkFor(id, p[5])
    if not l then return end
    a.links[id] = nil
    forget(id)
    dropLinked(id)
    linkedChanged()
    say(string.format("%s's account unlinked this one, so the characters of \"%s\" no longer show here. Link or paste again to see them.",
        who, l.name or "Other account"))
    refreshSettings()
end

--- CHAT_MSG_ADDON. Only whispers with our prefix; the server stamps the
--- sender, so nobody can pose as one of your characters.
function ACC:OnMessage(prefix, text, channel, sender)
    if prefix ~= PREFIX or channel ~= "WHISPER" then return end
    if type(text) ~= "string" or type(sender) ~= "string" or isSecret(text) or isSecret(sender) then return end
    local who = cleanName(sender)
    if who == "" or nameKey(who) == nameKey(F.CharacterName()) then return end
    local p = split(text, "\t")
    if p[2] ~= PROTO then return end
    local kind = p[1]
    if kind == "H" then onHello(who, p)
    elseif kind == "D" then onPiece(who, p)
    elseif kind == "U" then onUnknown(who, p)
    elseif kind == "X" then onUnlinked(who, p)
    elseif kind == "L" then onLinkRequest(who, p[3], p[4])
    elseif kind == "K" then onLinkAccepted(who, p[3], p[4], p[5])
    elseif kind == "N" then onLinkRefused(who, p[3], p[4])
    end
end

------------------------------------------------------------------- Public

--- Every character on the linked accounts, each once:
--- { { key, record, account (its name), sections }, ... }. sections: the
--- details its 2.0 core sent (sync v2) - a record shaped like Core/
--- AltStore.lua's (at, est, seen, level, equip, profs, mail, ah...) - or
--- nil (a 1.x core, a paste of counts, or details switched off here).
function ACC:Characters()
    local out, seen = {}, {}
    local a = accountsDB()
    if not a then return out end
    local details = detailsOn()
    for id, l in pairs(a.links) do
        if type(l) == "table" and type(l.chars) == "table" then
            local store = details and linkedOf(id, false) or nil
            for key, r in pairs(l.chars) do
                if type(key) == "string" and type(r) == "table" and not seen[key] then
                    seen[key] = true
                    local slot = store and slotOf(store, key, false)
                    out[#out + 1] = { key = key, record = r, account = l.name or "Other account",
                        sections = slot and slot.rec or nil }
                end
            end
        end
    end
    return out
end

--- One linked character's details (sync v2): record, account name, account
--- id - or nil.
function ACC:Sections(key)
    if not detailsOn() then return nil end
    local a = accountsDB()
    if not a or type(key) ~= "string" then return nil end
    for id, l in pairs(a.links) do
        if type(l) == "table" and type(l.chars) == "table" and l.chars[key] then
            local store = linkedOf(id, false)
            local slot = store and slotOf(store, key, false)
            if slot then return slot.rec, l.name or "Other account", id end
        end
    end
    return nil
end

--- Are details (sync v2) on: accounts.syncDetails under "Alt-aware
--- features"? And the full tier?
function ACC:DetailsOn() return detailsOn() end
function ACC:FullOn() return fullOn() end

-- For tests and other core files: the details codec and the limits.
ACC.Codec = { Encode = encode, Decode = decode }
ACC.LIMITS = { PIECE = PIECE, MAX_PIECES = MAX_PIECES, SECTION_PIECES = SECTION_PIECES, MAX_CHARS = MAX_CHARS, QUEUE_MAX = QUEUE_MAX }

--- The linked accounts, by name: { { id, name, chars (count), names,
--- updated, linked (has a secret), online (character name or nil), via,
--- broken (the other side doesn't know the link any more) } }.
function ACC:List()
    local out = {}
    local a = accountsDB()
    if not a then return out end
    for id, l in pairs(a.links) do
        if type(l) == "table" then
            local names = {}
            for key, r in pairs(l.chars or {}) do
                if type(r) == "table" then
                    names[#names + 1] = type(r.name) == "string" and r.name or (string.gsub(tostring(key), "%-[^%-]*$", ""))
                end
            end
            table.sort(names)
            out[#out + 1] = {
                id = id, name = l.name or "Other account", chars = #names, names = names,
                updated = l.updated, linked = type(l.secret) == "string" and l.secret ~= "",
                online = online[id] and online[id].name or nil, via = l.via, broken = l.broken and true or nil,
            }
        end
    end
    table.sort(out, function(x, y) return x.name < y.name end)
    return out
end

--- A new link code for the other account to type (10 minutes).
function ACC:StartLink()
    if not accountsDB() then return nil end
    pendingCode = {
        code = randomString(CODE_LEN, CODE_CHARS), secret = randomString(10, ID_CHARS),
        expires = GetTime() + CODE_LIFE, tries = 0,
    }
    return pendingCode.code
end

--- "Walord Icyhot K7M2QX": ask that character for a link. Returns true,
--- or false and why not.
function ACC:EnterCode(text)
    if not accountsDB() then return false, "Your settings haven't loaded yet." end
    local name, code = tostring(text or ""):match("^%s*(.-)%s+(%S+)%s*$")
    name = cleanName(name)
    if name == "" or not code then
        return false, "Type the character's name, a space, then the code - like Walord Icyhot K7M2QX."
    end
    code = string.upper(code)
    if #code ~= CODE_LEN or not code:match("^%w+$") then
        return false, "The code is the " .. CODE_LEN .. " letters and numbers your other account shows."
    end
    if nameKey(name) == nameKey(F.CharacterName()) then
        return false, "That's this character. Type the name of the one on your other account."
    end
    local ask = { name = name, code = code }
    linkAsk = ask
    enqueue(table.concat({ "L", PROTO, code, accountsDB().id }, "\t"), name, false, {
        link = true,
        -- The wait starts once the request has actually gone. After it, a
        -- late answer still counts for a while (askFor).
        sent = function()
            if not (C_Timer and C_Timer.After) then return end
            C_Timer.After(LINK_WAIT, function()
                if linkAsk == ask and not ask.closed then
                    ask.closed = GetTime()
                    say("no answer from " .. name .. ". Both characters need to be online, of the same faction, with this version of ForeverForge; check the name and the code and try again.")
                end
            end)
        end,
        failed = function(res)
            if linkAsk ~= ask then return end
            linkAsk = nil
            -- Offline: the game's own "No player named ..." says so.
            if res ~= "offline" then say("couldn't send the link request to " .. name .. ". Try again in a moment.") end
        end,
    })
    say("asking " .. name .. " to link...")
    return true
end

--- HELLO to every linked account. Returns how many characters were pinged.
function ACC:HelloAll()
    local a = accountsDB()
    if not a or not syncOn() then return 0 end
    local n = 0
    for id, l in pairs(a.links) do
        if type(l) == "table" then n = n + helloAccount(id, l) end
    end
    return n
end

--- Sync one account now (linked), or open the paste box (pasted by hand,
--- or automatic sync off).
function ACC:Refresh(id)
    local a = accountsDB()
    local l = a and a.links[id]
    if type(l) ~= "table" then return end
    if not (type(l.secret) == "string" and l.secret ~= "") or not syncOn() then
        if l.secret and not syncOn() then
            say("automatic sync is off (Core \194\187 Upgrades), so paste a fresh copy instead.")
        end
        self:ShowPaste()
        return
    end
    local asked = GetTime()
    if online[id] then
        local o = online[id]
        sendHello(id, l, o.name, "1")
        say("asking " .. o.name .. " for " .. l.name .. "'s latest...")
    else
        local n = helloAccount(id, l)
        if n == 0 then
            say(l.name .. " has no characters on this realm to ask. Paste a fresh copy instead.")
            self:ShowPaste()
            return
        end
        say("looking for one of " .. l.name .. "'s characters online...")
    end
    announce[id] = true
    -- No word back in time (the character we thought was on may have
    -- logged off since): it isn't online.
    if C_Timer and C_Timer.After then
        C_Timer.After(LINK_WAIT, function()
            local o = online[id]
            if announce[id] and (not o or o.at < asked) then
                announce[id], online[id] = nil, nil
                say("none of " .. l.name .. "'s characters is online. It updates on its own when one is, or paste a fresh copy.")
            end
        end)
    end
end

function ACC:Rename(id, name)
    local a = accountsDB()
    local l = a and a.links[id]
    if type(l) ~= "table" then return false end
    name = tostring(name or ""):gsub("|", ""):gsub("[%c%[%]]", ""):gsub("%s+", " "):match("^%s*(.-)%s*$")
    if name == "" then return false end
    l.name = name:sub(1, NAME_MAX)
    linkedChanged()
    refreshSettings()
    return true
end

--- Forget the account: its characters and the link. When one of its
--- characters is online, it's told (signed with the secret) and drops its
--- side too; otherwise its next HELLO gets "unknown" back.
function ACC:Unlink(id)
    local a = accountsDB()
    local l = a and a.links[id]
    if not l then return end
    local o = online[id]
    a.links[id] = nil
    forget(id)
    dropLinked(id)
    linkedChanged()
    if o and type(l) == "table" and type(l.secret) == "string" and l.secret ~= "" then
        enqueue(table.concat({ "X", PROTO, a.id, id, l.secret }, "\t"), o.name, true, { link = true })
    end
    refreshSettings()
end

-- Paste v2: FFACCT2:id:hash:mode:body. The body is chunks, each a letter,
-- its length and ":" - R (the records, as in a 1.x paste), C (the parts,
-- as in C2D) and T (the stamps, as in T2) - so it holds anything. Mode "z":
-- compressed (Deflate) and in Base64 with C_EncodingUtil; "p": as it is.
-- The hash is of id:chunks, so a damaged line is caught either way.

local function deflateMethod()
    return Enum and Enum.CompressionMethod and Enum.CompressionMethod.Deflate or nil
end

local function deflate(s)
    local E = C_EncodingUtil
    if not (E and E.CompressString and E.EncodeBase64 and E.DecompressString and E.DecodeBase64) then return nil end
    local packed = call(E.CompressString, s, deflateMethod())
    local text = type(packed) == "string" and call(E.EncodeBase64, packed) or nil
    if type(text) ~= "string" or text == "" or text:find("[^%w%+/=]") then return nil end
    -- Only a line that reads back the same.
    local back = call(E.DecodeBase64, text)
    if type(back) ~= "string" or call(E.DecompressString, back, deflateMethod()) ~= s then return nil end
    return text
end

local function inflate(text)
    local E = C_EncodingUtil
    if not (E and E.DecompressString and E.DecodeBase64) then return nil end
    local packed = call(E.DecodeBase64, text)
    if type(packed) ~= "string" then return nil end
    local s = call(E.DecompressString, packed, deflateMethod())
    return type(s) == "string" and s or nil
end

local function chunk(letter, s) return letter .. #s .. ":" .. s end

------------------------------------------------------------ Module shares

-- A module's own account-wide list, kept the same on every linked account
-- (LFG's guild finder, Walord 11-06). get() gives the whole list as a
-- string; put(accountId, text) merges the other account's in. It goes as
-- "M<name>;<compressed, Base64>" whenever it differs from what was last
-- sent to that account, and again once they're back online. A core
-- without this drops M unread.
-- (Fields of ACC, not locals: this file is at Lua's 200-local limit.)
ACC.shares, ACC.shareSent = {}, {}

--- name: letters and digits. -> true when registered.
function ACC:RegisterShare(name, get, put)
    if type(name) ~= "string" or not name:match("^%w+$") or type(get) ~= "function" or type(put) ~= "function" then
        return false
    end
    ACC.shares[name] = { get = get, put = put }
    return true
end

function ACC.OnSharePayload(id, payload)
    local name, body = payload:match("^M(%w+);(.+)$")
    local s = name and ACC.shares[name]
    if not s then return end
    local text = inflate(body)
    if text then pcall(s.put, id, text) end
end

--- Send each share that changed to linked account `id` (online now).
function ACC.PushShares(id, o, l)
    if not next(ACC.shares) then return end
    local sent = ACC.shareSent[id] or {}
    ACC.shareSent[id] = sent
    for name, s in pairs(ACC.shares) do
        local ok, text = pcall(s.get)
        if ok and type(text) == "string" and text ~= "" then
            local h = hashOf(text)
            if sent[name] ~= h then
                local body = deflate(text)
                local payload = body and ("M" .. name .. ";" .. body)
                if payload and math.ceil(#payload / PIECE) <= SECTION_PIECES
                    and sendPayload(o.name, id, l, payload) then
                    sent[name] = h
                end
            end
        end
    end
end
function ACC.ForgetShares(id) ACC.shareSent[id] = nil end

--- A module's list changed: send it to the linked accounts online now.
function ACC:ShareChanged()
    if not syncOn() then return end
    local a = accountsDB()
    for id, o in pairs(online) do
        local l = a and a.links[id]
        if type(l) == "table" and type(l.secret) == "string" then ACC.PushShares(id, o, l) end
    end
end

--- { R = text, C = text, T = text } from the chunks, or nil when damaged.
--- Letters a later version adds are left alone.
local function readChunks(s)
    local out, pos = {}, 1
    while pos <= #s do
        local letter, digits = s:match("^(%u)(%d+):", pos)
        local len = tonumber(digits)
        if not letter or not len then return nil end
        local start = pos + 1 + #digits + 1
        if start + len - 1 > #s then return nil end
        out[letter] = s:sub(start, start + len - 1)
        pos = start + len
    end
    return out
end

--- This account's characters as one line of text, how many, and whether
--- it carries their details (v2; with details off, a 1.x line).
function ACC:CopyString()
    local a = accountsDB()
    if not a then return nil, 0 end
    -- This character as it is now.
    if F.Inventory and F.Inventory.Scan then pcall(F.Inventory.Scan, F.Inventory) end
    local records, n = recordsPayload(ownPacked())
    if not detailsOn() then
        return table.concat({ PASTE_HEADER, a.id, hashOf(a.id .. ":" .. records), records }, ":"), n, false
    end
    local parts, stamps = {}, {}
    for _, c in ipairs(ownParts(fullOn())) do
        for _, p in ipairs(c.parts) do parts[#parts + 1] = partEntry(c.key, p) end
        -- The counts' stamps (the paste brings those counts); the parts
        -- carry their own.
        stamps[#stamps + 1] = stampEntry(c, nil, true)
    end
    local body = chunk("R", records) .. chunk("C", table.concat(parts, ";")) .. chunk("T", table.concat(stamps, ";"))
    local sum = hashOf(a.id .. ":" .. body)
    local packed = deflate(body)
    return table.concat({ PASTE_HEADER2, a.id, sum, packed and "z" or "p", packed or body }, ":"), n, true
end

--- Read a pasted string: id, keys, records, details ({ parts, stamps } from
--- a v2 line, else nil) - or nil and why not. 1.x lines still read.
function ACC:ReadString(text)
    if type(text) ~= "string" then return nil, "Waiting for a paste." end
    -- Line breaks are what copying can add; never part of the string.
    text = text:gsub("[\r\n]", ""):match("^%s*(.-)%s*$")
    if text == "" then return nil, "Waiting for a paste." end
    local id, sum, payload = text:match("^" .. PASTE_HEADER .. ":(%w+):(%x+):(.*)$")
    local details
    if id then
        if hashOf(id .. ":" .. payload) ~= sum then return nil, "That string is damaged or cut short - copy it again." end
    else
        local mode, body
        id, sum, mode, body = text:match("^" .. PASTE_HEADER2 .. ":(%w+):(%x+):(%a):(.*)$")
        if not id then return nil, "That isn't a list of characters from COPY MY CHARACTERS." end
        if mode == "z" then
            body = inflate(body)
            if not body then return nil, "That string is damaged or cut short - copy it again." end
        elseif mode ~= "p" then
            return nil, "That string is from a newer ForeverForge - update this one, or copy it again."
        end
        if hashOf(id .. ":" .. body) ~= sum then return nil, "That string is damaged or cut short - copy it again." end
        local chunks = readChunks(body)
        if not chunks or not chunks.R then return nil, "That string is damaged - copy it again." end
        payload = chunks.R
        details = { parts = chunks.C or "", stamps = chunks.T or "" }
    end
    local keys, recs = parseRecords(payload)
    if not keys then return nil, "That string is damaged - copy it again." end
    local a = accountsDB()
    if a and id == a.id then
        return nil, "That's this account's own list. Paste it on your other account."
    end
    return id, keys, recs, details
end

--- Add (or update) the account a pasted string came from. Returns its
--- name and how many characters, or nil and why not.
function ACC:ImportString(text)
    local id, keys, recs, details = self:ReadString(text)
    if not id then return nil, keys end
    local l = linkOf(id)
    if not l then return nil, "Your settings haven't loaded yet." end
    -- A paste brings every record: it replaces the whole list. An entry
    -- with the same characters under an older id is replaced too.
    l.chars = {}
    applyRecords(id, l, keys, recs, true)
    -- A v2 line brings every detail too: they replace what was held.
    if details and detailsOn() then
        dropLinked(id)
        applyParts(id, details.parts)
        applyStamps(id, l, details.stamps)
    end
    if not l.secret then l.via = "paste" end
    linkedChanged()
    refreshSettings()
    return l.name, #keys
end

---------------------------------------------------------------- Text window

-- One window for both directions, like Core » Import & export's: COPY
-- shows the string already selected; PASTE says what's in it first.

local win, winPos

local function textWindow()
    if win then return win end
    local W, M = F.Widgets, F.Media
    local f = W:Window({
        name = "ForeverForgeAccounts",
        width = 560, height = 360,
        strata = "DIALOG",
        dragBody = true,
        posFormat = "point",
        defaultPos = { "CENTER", "CENTER", 0, 60 },
        getPos = function() return winPos end,
        setPos = function(p) winPos = p end,
        scale = { module = "core", path = "general.scale", preset = "settings" },
        onHide = function(self) if self.box then self.box:ClearFocus() end end,
    })
    local top = f:ContentTop()
    local dy = math.max(0, top - 28)

    f.body = M:Label(f, "", "body", 12, M:IsBlizzard() and M.color.textMuted or M.color.textDim)
    f.body:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -(top + 10))
    f.body:SetWidth(500)
    f.body:SetJustifyH("LEFT")

    local holder = F.NewFrame("Frame", nil, f)
    holder:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -(76 + dy))
    holder:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 70)
    M:CreatePanel(holder, "inset")
    f.holder = holder

    local scroll = F.NewFrame("ScrollFrame", nil, holder)
    scroll:SetPoint("TOPLEFT", holder, "TOPLEFT", 10, -8)
    scroll:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -10, 8)

    local box = F.NewFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetWidth(500)
    box:SetHeight(200)
    M:ApplyFont(box, "mono", 11)
    box:SetTextColor(M.unpackColor(M:IsBlizzard() and M.color.inputText or M.rgb("A8F3F0")))
    -- Explicit limits: on this client the default refuses long text.
    pcall(box.SetMaxBytes, box, 400000)
    pcall(box.SetMaxLetters, box, 400000)
    scroll:SetScrollChild(box)
    f.box = box

    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, box:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 40)))
    end)
    holder:EnableMouse(true)
    holder:SetScript("OnMouseDown", function() box:SetFocus() end)
    box:SetScript("OnEscapePressed", function() f:Hide() end)
    box:SetScript("OnEditFocusGained", function() M:SetPanelBorderColor(holder, M.color.accent) end)
    box:SetScript("OnEditFocusLost", function() M:SetPanelBorderColor(holder, M.color.border) end)

    f.status = M:Label(f, "", "body", 12, M.color.textMuted)
    f.status:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 26)
    f.status:SetWidth(380)
    f.status:SetJustifyH("LEFT")

    f.go = W:Button(f, "ADD", "primary", 110, 30)
    f.go:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 18)

    win = f
    return f
end

local function fitBox(text)
    local lines = math.ceil(#text / 75) + 2
    win.box:SetHeight(math.max(win.holder:GetHeight() - 16, lines * 13))
end

function ACC:ShowCopy()
    local text, n, details = self:CopyString()
    if not text then return end
    local M = F.Media
    local f = textWindow()
    f:SetTitle("Copy my characters")
    f.body:SetText("Press Ctrl+C to copy. On your other account, open Core \194\187 Upgrades, press PASTE FROM ANOTHER ACCOUNT and paste it in. Works across factions too."
        .. (details and "\nThe other account needs ForeverForge 2.0. For an older version, turn off sharing character details (Core \194\187 Upgrades) and copy again." or ""))
    f.status:SetText(string.format(details
        and "%d character%s on this account, with gold, item counts, gear, professions, mail and auctions."
        or "%d character%s on this account, with gold and item counts.", n, n == 1 and "" or "s"))
    f.status:SetTextColor(M.unpackColor(M.color.textMuted))
    f.go:Hide()
    f.box:SetScript("OnTextChanged", function(self, userInput)
        -- Read-only in practice: typing puts the string back.
        if userInput and self:GetText() ~= text then
            self:SetText(text)
            self:HighlightText()
        end
    end)
    f.box:SetText(text)
    fitBox(text)
    f:Show()
    f:Raise()
    f.box:SetFocus()
    f.box:HighlightText()
end

function ACC:ShowPaste()
    local M = F.Media
    local f = textWindow()
    f:SetTitle("Paste from another account")
    f.body:SetText("On your other account, press COPY MY CHARACTERS and copy the text. Paste it below (Ctrl+V). Pasting again later updates it. Works across factions.")
    f.go:Show()

    local function check(text)
        local id, keys, recs = self:ReadString(text)
        if not id then
            f.status:SetText(keys)
            f.status:SetTextColor(M.unpackColor(text:match("%S") and M.color.danger or M.color.textMuted))
            f.go:SetEnabledState(false)
            return
        end
        local a = accountsDB()
        -- The same characters under an older id are this account too.
        local l = a and a.links[id]
        if not l then
            local _, o = sameAccount(id, function(e) return holdsKeys(e, keys) end)
            l = o
        end
        local names = {}
        for _, r in pairs(recs) do names[#names + 1] = r.name or "?" end
        table.sort(names)
        if #names > 4 then names = { names[1], names[2], names[3], "+" .. (#names - 3) .. " more" } end
        f.status:SetText(string.format("%d character%s: %s.%s", #keys, #keys == 1 and "" or "s",
            table.concat(names, ", "), l and (" Updates \"" .. tostring(l.name) .. "\".") or ""))
        f.status:SetTextColor(M.unpackColor(M.color.accent))
        f.go:SetText(l and "UPDATE" or "ADD")
        f.go:SetEnabledState(true)
    end

    f.box:SetScript("OnTextChanged", function(box)
        local text = box:GetText() or ""
        check(text)
        fitBox(text)
    end)
    f.go:SetScript("OnClick", function()
        local name, n = ACC:ImportString(f.box:GetText() or "")
        if not name then
            f.status:SetText(n)
            f.status:SetTextColor(M.unpackColor(M.color.danger))
            return
        end
        say(string.format("%s: %d character%s added. They show in item tooltips and the gold list.",
            name, n, n == 1 and "" or "s"))
        f:Hide()
    end)
    f.box:SetText("")
    check("")
    fitBox("")
    f:Show()
    f:Raise()
    f.box:SetFocus()
end

--- LINK ANOTHER ACCOUNT: the code and what to type, in the suite's dialog.
--- The line is in a text box, selected, to copy across with Ctrl+C.
function ACC:ShowLinkCode()
    local code = self:StartLink()
    if not code then return end
    local line = (F.CharacterName() or "?") .. " " .. code
    local opts = {
        title = "Link another account",
        text = "Keep this character online. On your other account, log in a character of the same faction (addon messages "
            .. "don't cross factions), open Core \194\187 Upgrades, press ENTER A LINK CODE and type this character's name and the code:\n\n" .. line
            .. "\n\nThe code works for 10 minutes. Once linked, the two accounts update each other whenever a character of each, "
            .. "of the same faction, is online.",
        input = { default = line, maxLetters = 60 },
        buttons = { { "DONE", "primary" } },
        noCancel = true,
        width = 440,
    }
    self.linkDialog = opts
    F.Widgets:Dialog(opts)
end

--- ENTER A LINK CODE: name and code on one line.
function ACC:ShowEnterCode(why, typed)
    F.Widgets:Prompt("Enter a link code",
        (why and (why .. "\n\n") or "")
            .. "Type the name of the character on your other account that shows the code, then the code - like Walord Icyhot K7M2QX. That character must be online, and of the same faction as this one.",
        typed or "", "LINK", function(text)
            local ok, err = ACC:EnterCode(text)
            if not ok then
                C_Timer.After(0, function() ACC:ShowEnterCode(err, text) end)
            end
        end, { maxLetters = 60 })
end

--------------------------------------------------------------------- Panel

-- Core » Upgrades: one card per linked account, with RENAME, REFRESH and
-- UNLINK.

local CARD_H, CARD_GAP, EMPTY_H = 78, 8, 44

function ACC:PanelHeight()
    local n = #self:List()
    if n == 0 then return EMPTY_H end
    return n * CARD_H + (n - 1) * CARD_GAP + 16
end

local function describe(e)
    local list = {}
    for i = 1, math.min(4, #e.names) do list[i] = e.names[i] end
    local who = #e.names == 0 and "No characters yet"
        or (string.format("%d character%s: ", e.chars, e.chars == 1 and "" or "s") .. table.concat(list, ", ")
            .. (#e.names > 4 and (" +" .. (#e.names - 4) .. " more") or ""))
    local when = e.updated and date and ("updated " .. date("%d %b %H:%M", e.updated)) or "not updated yet"
    local how
    if not e.linked then
        how = "Pasted by hand - REFRESH to paste a newer copy."
    elseif e.broken then
        how = "Link lost - the other account no longer knows it. Link again."
    elseif e.online then
        how = "Linked - " .. e.online .. " is online now."
    elseif not syncOn() then
        how = "Linked, but automatic sync is off on this character."
    else
        how = "Linked - updates when a character of each, same faction, is online."
    end
    return who .. "\n" .. how .. " (" .. when .. ")"
end

function ACC:BuildPanel(parent)
    local W, M = F.Widgets, F.Media
    local holder = F.NewFrame("Frame", nil, parent)
    local list = self:List()
    if #list == 0 then
        holder:SetHeight(EMPTY_H - 16)
        local none = M:Label(holder, "No other accounts yet. Link one or paste its characters with the buttons below.",
            "body", 12, M.color.textFaint)
        none:SetPoint("LEFT", holder, "LEFT", 0, 0)
        return holder
    end
    holder:SetHeight(self:PanelHeight() - 16)
    local y = 0
    for _, e in ipairs(list) do
        local c = F.NewFrame("Frame", nil, holder)
        c:SetHeight(CARD_H)
        c:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, y)
        c:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, y)
        M:CreatePanel(c, "flat")

        local unlink = W:Button(c, "UNLINK", "danger", 84, 26)
        unlink:SetPoint("RIGHT", c, "RIGHT", -12, 0)
        local refresh = W:Button(c, "REFRESH", "ghost", 90, 26)
        refresh:SetPoint("RIGHT", unlink, "LEFT", -6, 0)
        local rename = W:Button(c, "RENAME", "ghost", 84, 26)
        rename:SetPoint("RIGHT", refresh, "LEFT", -6, 0)

        local t = M:Label(c, e.name, "display", 12, M.color.text)
        t:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -12)
        local d = M:Label(c, describe(e), "body", 12, M.color.textDim)
        d:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -5)
        d:SetPoint("RIGHT", rename, "LEFT", -12, 0)
        d:SetJustifyH("LEFT")

        local id, name = e.id, e.name
        rename:SetScript("OnClick", function()
            W:Prompt("Rename this account", "The name shown in brackets next to its characters in item tooltips and the gold list.",
                name, "RENAME", function(v) ACC:Rename(id, v) end, { maxLetters = NAME_MAX })
        end)
        refresh:SetScript("OnClick", function() ACC:Refresh(id) end)
        unlink:SetScript("OnClick", function()
            W:Confirm("Stop showing " .. name .. "'s characters and forget the link? To see them again, link or paste again.",
                function() ACC:Unlink(id) end, nil, { title = "Unlink this account?", yesText = "UNLINK" })
        end)
        y = y - CARD_H - CARD_GAP
    end
    return holder
end

-------------------------------------------------------------------- Events

-- "No player named X is currently playing." for a character we pinged or
-- sent data to (it's offline, or it logged off meanwhile): not shown.
local notFound
local function notFoundName(msg)
    if type(msg) ~= "string" or isSecret(msg) then return nil end
    if not notFound then
        local fmt = ERR_CHAT_PLAYER_NOT_FOUND_S or "No player named '%s' is currently playing."
        notFound = "^" .. fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
    end
    return msg:match(notFound)
end

--- The chat filter (CHAT_MSG_SYSTEM). Called once per chat window, so it
--- only decides; the event below does the rest.
function ACC.HideOffline(_, _, msg)
    local name = notFoundName(msg)
    local at = name and whispered[nameKey(name)]
    return at ~= nil and GetTime() - at < HIDE_FOR
end

local started = false
local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_ENTERING_WORLD", "CHAT_MSG_ADDON", "CHAT_MSG_SYSTEM")
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_ADDON" then
        ACC:OnMessage(...)
    elseif event == "CHAT_MSG_SYSTEM" then
        local name = notFoundName((...))
        if not name then return end
        local k = nameKey(name)
        if whispered[k] or (linkAsk and nameKey(linkAsk.name) == k) then wentOffline(name) end
        -- A link request to someone offline: the game's message says so.
        if linkAsk and nameKey(linkAsk.name) == k then linkAsk = nil end
    elseif event == "PLAYER_ENTERING_WORLD" and not started then
        started = true
        pcall(pruneOrphans)
        local ok, on = pcall(detailsOn)
        if ok then detailsWere = on end
        -- Once the game has settled: the bags are counted after 5 seconds.
        if C_Timer and C_Timer.After then C_Timer.After(15, function() ACC:HelloAll() end) end
    end
end)

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
end
do
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
    if add then pcall(add, "CHAT_MSG_SYSTEM", ACC.HideOffline) end
end

--- Once a minute: changes while both stay online go across (only what
--- changed), a transfer that failed goes again, a character quiet for a
--- while is asked if it's still on, and one that stays quiet isn't
--- "online" any more.
function ACC:Tick()
    local now = GetTime()
    local cutoff = now - 120
    for k, at in pairs(whispered) do
        if at < cutoff then whispered[k] = nil end
    end
    for k, at in pairs(answered) do
        if at < cutoff then answered[k] = nil end
    end
    for k, h in pairs(helloTo) do
        if h.at < cutoff then helloTo[k] = nil end
    end
    local a = accountsDB()
    for id, o in pairs(online) do
        local l = a and a.links[id]
        if now - o.at > ONLINE_FOR or type(l) ~= "table" then
            online[id], theyHave[id], pushing[id], resend[id], peers2[id] = nil, nil, nil, nil, nil
            if ACC.ForgetShares then ACC.ForgetShares(id) end
        elseif syncOn() then
            if resend[id] then
                resend[id] = nil
                sendPayload(o.name, id, l, holdingsPayload(l))
                askParts(o.name, id, l)
            end
            pushChanges(id)
            -- Details after the counts: their stamps follow the counts sent.
            pushParts(id)
            if ACC.PushShares and type(l.secret) == "string" then ACC.PushShares(id, o, l) end
            if now - o.at > QUIET_PING then sendHello(id, l, o.name, "2") end
        end
    end
end

--- Details switched on or off, or the full tier: each linked account online
--- is told what this side holds now (and so which tier it wants), and gets
--- ours (what left a tier goes there too).
--- The full tier is off here: what this side holds of it goes now, also
--- for an account that isn't online to send "gone" (reputation, open
--- quests, a module's full parts, the known-recipe lists). The recipe
--- summary stays, unhashed, so the next C2H asks for it again. True when
--- something went.
local function dropFullTier()
    local db = linkedDB(false)
    if not db then return false end
    local any = false
    for _, store in pairs(db) do
        if type(store) == "table" then
            for _, slot in pairs(store) do
                if type(slot) == "table" and type(slot.h) == "table" and type(slot.rec) == "table" then
                    local names = {}
                    for name in pairs(slot.h) do
                        if partTier(name) == "full" then names[#names + 1] = name end
                    end
                    for _, name in ipairs(names) do
                        clearPart(slot, name)
                        any = true
                    end
                    local rp = slot.rec.recipes
                    if type(rp) == "table" then
                        local had = false
                        for _, e in pairs(rp) do
                            if type(e) == "table" and e.learned ~= nil then
                                e.learned, had = nil, true
                            end
                        end
                        if had then
                            slot.h.recipes = nil
                            any = true
                        end
                    end
                end
            end
        end
    end
    return any
end

local function detailsChanged()
    local on = detailsOn()
    local was = detailsWere
    detailsWere = on
    -- The full tier switched off (or details on without it): this side
    -- stops showing it at once, online or not.
    if on and not fullOn() and dropFullTier() then linkedChanged() end
    local a = accountsDB()
    if not a or not syncOn() then return end
    -- Off: nothing is sent or taken (pushParts and onPayload check), and
    -- what the other side said it holds stays true meanwhile.
    if not on then return end
    for id, o in pairs(online) do
        local l = a.links[id]
        if type(l) == "table" and type(l.secret) == "string" and l.secret ~= "" then
            -- Just switched on: whatever they asked while details were off
            -- here was dropped, so a HELLO makes them ask again (a 2.0
            -- core answers with its holdings and C2H; a 1.x core only with
            -- its holdings).
            if was ~= true then sendHello(id, l, o.name, "0") end
            askParts(o.name, id, l)
            pushParts(id)
        end
    end
end

if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(PUSH_EVERY, function() ACC:Tick() end)
end

-- Sync switched on: say hello now. Off: stop talking. Details or their
-- tier (or the "Alt-aware features" switch): tell the accounts online.
F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
    if moduleKey == nil or (moduleKey == "core" and (path == nil or path == "accounts.syncDetails"
        or path == "accounts.syncFull" or path == "alts.enabled")) then
        detailsChanged()
    end
    if moduleKey ~= "core" or path ~= "accounts.sync" then return end
    if syncOn() then
        ACC:HelloAll()
    else
        for i = #queue, 1, -1 do
            if queue[i].quiet then table.remove(queue, i) end
        end
        wipe(online)
        wipe(theyHave)
        wipe(pushing)
        wipe(resend)
        wipe(incoming)
        wipe(peers2)
    end
end)
