--[[---------------------------------------------------------------------------
    ForeverForge - Core/Mail.lua

    Mail as a place your things can be, for every character (alt-aware 2.0,
    plan DATA-06/07, MAIL-08, OVER-13/14/15, GAP-01). F.AltMail.

    The mailbox, read (DATA-06). Only while it is open - the game can't
    read it anywhere else, and CheckInbox is never called - from the
    client's own MAIL_INBOX_UPDATE (0.3 s after the last one) and once more
    as it closes. The first 50 letters (all the client shows; "partial"
    when there are more), saved as this character's "mail" section
    (F.Alts:SetSection):

        mail = { items = "id:n,...", money, cod, letters, total, partial,
                 soon = { [id] = expiresAt },    the first letter with it to go
                 till = { [id] = expiresAt },    the last one
                 exp = { expiresAt, ... },       each letter, soonest first
                 codExp = { expiresAt, ... },    each C.O.D. letter
                 codItems = "id:n,..." }         in unpaid C.O.D. letters

    Items in a C.O.D. letter aren't the character's until it pays: they stay
    out of items / soon / till (so out of every count) and go in codItems.
    Expiry is absolute (read time + days left, to the minute), so it stays
    right however old the read is. Mail lasts 30 days at most: a read older
    than that has nothing left in it.

    Sent to your own alt (DATA-07). hooksecurefunc("SendMail") notes what
    the letter holds while it is still attached; MAIL_SEND_SUCCESS saves it
    on the recipient as "pending" ({ { at, from, items = "id:n,...", money,
    cod }, ... }), MAIL_FAILED drops it. Only an exact full-name match with
    one of this account's characters of your faction ("Brandy Mae", or
    "Brandy Mae-Realm" on this realm) - a first name alone records nothing.
    Only one letter is in flight at a time, so one slot holds it. The
    recipient's next mailbox read takes over: letters that have had time to
    arrive (an hour) or that are in its box (by full name, or a first name
    only one of your characters has) leave "pending". A take right as the
    box opens reads it first. Gone after 30 days either way (the letter
    went back), or once the recipient's mailbox was read after it arrived.

    Shown as places in the alt rows of the item tooltip (Core/AltTooltip.lua
    asks AM:Places): "mail 20", "sent 5m ago, not seen", "AH 3" - each with
    its own age. Your auctions come from Auction's "ah" section.

    Alerts, each its own core setting, never more than a few lines:
        login     "Mail on Brandy Mae expires in 2 days: 3 letters (Linen
                  Cloth). Mailbox read 27 days ago." - once per letter, and
                  once more when it's under a day (alts.mailExpiryWarn, days)
                  "5 Linen Cloth from your auctions on Brandy Mae ended
                  (sold or returned). Listed 26 hours ago." - once per
                  listing (alts.ahEndedWarn). Never says "sold".
                  Mail first, soonest first; past the few lines, "And N
                  more" - and only lines said count as said, so the rest
                  come at the next login.
        logout    while /camp or /quit counts down, only when something is
                  waiting: items set aside for alts still in your bags (Bags),
                  alt mail about to go, a Mass Mail & Trade queue
                  (alts.logoutReminder). Never touches the logout itself.
    Alt names in those lines are links: a click opens Your characters.

    Minimap: hovering the mail icon adds your alts' mail and ended auctions
    (alts.mailMinimap; AM:Lines, also CIP's Alt Mail hover).

    "Mail me" requests (MAIL-07, F.Alts:AddRequest): at the mailbox of the
    character asked, a strip under the mailbox lists what your other
    characters asked it for and how much of it you carry, one FILL per
    character asking (alts.mailRequests): one click fills one letter, you
    click Send. Nothing is filled on open; a letter to that character with
    the items takes them off the list. Where the strip can't show, one chat
    line says it instead. AM.RequestPlan / AM.FillRequest for Mass Mail &
    Trade, which can show its own (AM.bannerOwner = "mmt").

    Weapons and armor in the mailbox are kept by item string too (the
    character's "gear", Core/AltStore.lua), so a random suffix stays itself.

    A letter or a trade to somebody else with items set aside for one of
    your alts (Bags' alt groupings; gear by its own copy): AM.AsideAttachments
    (recipient) / AM.AsideTradeSlots(partner) say which. Without Mass Mail &
    Trade (it shows its own) core marks those slots itself: an amber edge,
    "Set aside for Brandy Mae" on the slot's tooltip, one chat line per item
    and person (alts.asideWarn). A warning, never a block.

    Login line for "mail me" requests (alts.requestLogin, off by default):
    "Waiting on Walord Bank: 2 Coarse Stone (asked 1 day ago)." and
    "Brandy Mae asked this character for 2 Linen Cloth - FILL at a mailbox."

    Minimap badge (alts.mailBadge, off by default): a dim letter by the
    minimap while only your alts have mail; its hover lists them.

    Linked accounts' characters (sync v2 details): their mailbox and
    auctions count in tooltips and the mailbox lines, with the age of their
    read; login alerts stay with each account's own characters.

    Settings (core, account-wide, on Your characters - UI/AltsPage.lua):
    alts.mail, alts.mailSent, alts.tipAH, alts.mailExpiryWarn,
    alts.ahEndedWarn, alts.logoutReminder, alts.mailMinimap,
    alts.mailRequests, alts.mailBadge; DEFAULTS below are the same
    defaults, for an older settings page. alts.asideWarn (on) and
    alts.requestLogin (off) are read here but have NO row on that page yet
    (owed by UI/AltsPage.lua); until then they sit at the DEFAULTS below. Display and alerts also follow the master switch
    (alts.enabled); only included characters of your faction are shown.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local AM = {}
F.AltMail = AM

local INBOX_MAX = 50             -- letters the client shows
local ATTACH_RECEIVE = 16
local ATTACH_SEND = 12
local TRADE_SLOTS = 6             -- the trade window's own slots (the 7th is "will not be traded")
local MAIL_DAYS, COD_DAYS = 30, 3 -- how long a letter / a C.O.D. letter stays
local MAIL_LIFE = 30 * 86400     -- a letter's longest stay
local EXP_SLACK = 300            -- one letter's expiry, worked out again, is within this
local ARRIVE = 3600              -- by then a letter between your characters is there
local SEND_WAIT = 60             -- a send with no answer this long is dropped
local PENDING_MAX = 25           -- letters remembered per recipient
local AH_LISTING_FOR = 48 * 3600 -- a listing with no end time, after its read
local INDEX_LIFE = 60            -- seconds the places index is trusted
local LOGIN_DELAY = 12
local ALERT_LINES = 4            -- chat lines at login, at most
local DAY, HOUR = 86400, 3600

local DOT = " \194\183 "         -- " · "
local LINK = "|Haddon:ForeverForge:alts|h"

-- Settings defaults (the same as Your characters registers; used when a
-- setting isn't there). The last two have no row there yet - see the
-- header.
local DEFAULTS = {
    ["alts.enabled"] = true,
    ["alts.mail"] = true,              -- read the mailbox; mail in tooltips
    ["alts.mailSent"] = true,          -- mail sent to your alts counts at once
    ["alts.tipAH"] = true,             -- your alts' auctions in tooltips
    ["alts.mailExpiryWarn"] = 3,       -- days; 0 = off
    ["alts.ahEndedWarn"] = true,
    ["alts.logoutReminder"] = true,
    ["alts.mailMinimap"] = true,
    ["alts.mailRequests"] = true,      -- what your alts asked for, at the mailbox
    ["alts.mailBadge"] = false,        -- a letter by the minimap when only alts have mail
    ["alts.asideWarn"] = true,         -- set-aside items on a letter / trade to somebody else
    ["alts.requestLogin"] = false,     -- a login line about "mail me" requests
}

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g, h, i, j = pcall(fn, ...)
    if not ok then return nil end
    return a, b, c, d, e, f, g, h, i, j
end

local function now() return (F.Now and F.Now()) or (time and time()) or 0 end

local function toMinute(secs) return math.floor(secs / 60 + 0.5) * 60 end

local function opt(path)
    local fallback = DEFAULTS[path]
    local C = F.Config
    if not (C and C.GetStore) then return fallback end
    local ok, s = pcall(C.GetStore, C, "core")
    if not ok or not s then return fallback end
    local v = s:Get(path, fallback)
    if v == nil then return fallback end
    return v
end

local function on(path) return opt(path) ~= false end

--- Core's F.Alts (nil on a build without it, or before it has loaded).
local function alts()
    local A = F.Alts
    if A and A.List and A.Get and A.SetSection then return A end
    return nil
end

--- F.Alts while "Alt-aware features" is on.
local function altsOn()
    local A = alts()
    if not A then return nil end
    local ok, enabled = pcall(A.Enabled, A)
    if ok and enabled then return A end
    return nil
end

local function itemIDOf(v)
    if type(v) == "number" then return v end
    if type(v) == "string" and not secret(v) then return tonumber(v:match("item:(%-?%d+)")) end
    return nil
end

local function packCounts(t)
    local AS = F.AltStore
    if AS and AS.PackCounts then return AS.PackCounts(t) end
    return ""
end

local function unpackCounts(s)
    local AS = F.AltStore
    if AS and AS.UnpackCounts then return AS.UnpackCounts(s) end
    return {}
end

local function stripRealm(key) return (string.gsub(tostring(key or ""), "%-[^%-]*$", "")) end

local function itemName(id)
    local name = F.API and F.API.GetItemInfo and call(F.API.GetItemInfo, id)
    if (type(name) ~= "string" or name == "") and F.ItemIndex and F.ItemIndex.Name then
        name = call(F.ItemIndex.Name, F.ItemIndex, id)
    end
    if type(name) ~= "string" or name == "" then return "item " .. tostring(id) end
    return name
end

--- "in 2 days", "in 5 hours", "in under an hour".
local function inText(secs)
    if secs < HOUR then return "in under an hour" end
    if secs < DAY then
        local h = math.floor(secs / HOUR)
        return "in " .. h .. (h == 1 and " hour" or " hours")
    end
    local d = math.floor(secs / DAY)
    return "in " .. d .. (d == 1 and " day" or " days")
end

--- An alt's name for a chat line: class colored, " (Bank)", and a link
--- that opens Your characters.
local function linkedName(A, key)
    local name = A:Name(key) or stripRealm(key)
    return LINK .. name .. "|h"
end

-- Whatever the alert tables were, as tables now.
local function alertsDB(kind)
    local AS = F.AltStore
    local d = AS and AS.DB and AS.DB()
    if not d then return nil end
    if type(d.mailAlerts) ~= "table" then d.mailAlerts = {} end
    local t = d.mailAlerts
    if type(t[kind]) ~= "table" then t[kind] = {} end
    return t[kind]
end

------------------------------------------------------------- Own characters

-- lower(full name) -> key for this account's characters of your faction
-- (false when two share it), kept a few seconds: a mailbox read asks once
-- per letter.
local ownMap, ownMapAt = nil, -100

local function ownNames(A)
    local clock = GetTime and GetTime() or 0
    if ownMap and clock - ownMapAt < 5 then return ownMap end
    local map = {}
    local ok, rows = pcall(A.List, A, { faction = "mine", includeExcluded = true, accounts = false })
    for _, row in ipairs((ok and type(rows) == "table") and rows or {}) do
        if not row.isMe and not row.account and not row.countsOnly and type(row.name) == "string" then
            local k = row.name:lower()
            if map[k] == nil then map[k] = row.key else map[k] = false end
        end
    end
    ownMap, ownMapAt = map, clock
    return map
end

--- This account's character of your faction with exactly this full name
--- ("Brandy Mae", or "Brandy Mae-Realm" on this realm), or nil. Never you,
--- never by a first name, never a linked account's (its mailbox writes the
--- other account's files).
function AM.FindRecipient(name)
    local A = alts()
    if not A or type(name) ~= "string" or secret(name) then return nil end
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil end
    local realm = name:match("%-([^%-]+)$")
    if realm then
        local mine = F.RealmKey and F.RealmKey() or ""
        local theirs = realm:gsub("%s+", "")
        -- Another shard of the same ruleset counts as this realm (F.RealmGroup).
        if theirs:lower() ~= tostring(mine):lower()
            and not (F.SameRealm and F.SameRealm(theirs, mine)) then return nil end
        name = name:gsub("%-[^%-]+$", "")
    end
    -- A name with no surname matches nobody: first names aren't unique.
    if not name:find("%S%s+%S") then return nil end
    return ownNames(A)[name:lower()] or nil
end

--------------------------------------------------------------- Records

-- The alt store record a section is written to. A character this account
-- knows only by its counts (from before 2.0) gets one, dated by its counts
-- so the launch clear-out judges it as it would the counts.
local function ensureRecord(key)
    local AS = F.AltStore
    if not (AS and AS.Char) then return false end
    if AS.Char(key) then return true end
    local inv = AS.Inventory and AS.Inventory()
    local irec = type(inv) == "table" and inv[key] or nil
    if type(irec) ~= "table" then return false end
    local r = AS.Char(key, true)
    if not r then return false end
    if r.seen == nil and type(irec.stamp) == "number" then r.seen = irec.stamp end
    if r.epoch == nil then
        r.epoch = irec.epoch or (type(r.seen) == "number" and AS.Epoch and AS.Epoch(r.seen)) or "beta"
    end
    r.name = r.name or irec.name
    r.realm = r.realm or irec.realm
    r.faction = r.faction or irec.faction
    r.class = r.class or irec.class
    return true
end

local function savedPending(key)
    local AS = F.AltStore
    local r = AS and AS.Char and AS.Char(key)
    local list = r and r.pending
    return type(list) == "table" and list or nil
end

-- A copy of a pending list without what has gone back (30 days).
local function freshPending(list)
    local out, t = {}, now()
    for _, e in ipairs(type(list) == "table" and list or {}) do
        if type(e) == "table" and type(e.at) == "number" and t - e.at < MAIL_LIFE then
            out[#out + 1] = e
        end
    end
    return out
end

--------------------------------------------------------------- Sending

-- The letter waiting for MAIL_SEND_SUCCESS / MAIL_FAILED: one at most (0 or
-- 1 entries). Only one letter is ever in flight - Send stays disabled until
-- the game answers - and a send that never gets an answer (a cancelled
-- "send to a stranger" box) is simply replaced by the next.
local sending = {}
AM.sending = sending

-- What the send frame holds right now: "id:n,..." (or ""), money, C.O.D.
local function sendContents()
    local counts = {}
    local max = tonumber(_G.ATTACHMENTS_MAX_SEND) or ATTACH_SEND
    for i = 1, max do
        local name, id, _, n = call(_G.GetSendMailItem, i)
        if name and not secret(name) then
            id = itemIDOf(id)
            if not id then id = itemIDOf(call(_G.GetSendMailItemLink, i)) end
            n = tonumber(n) or 1
            if id and n > 0 then counts[id] = (counts[id] or 0) + n end
        end
    end
    local money = tonumber(call(_G.GetSendMailMoney)) or 0
    local cod = tonumber(call(_G.GetSendMailCOD)) or 0
    return packCounts(counts), money, cod
end

-- The letter in flight, taken off its slot (nil when none, or when it has
-- waited too long for an answer to be this one's).
local function takeSending()
    local s = sending[1]
    wipe(sending)
    if not s then return nil end
    local t = GetTime and GetTime() or 0
    if t - (s.clock or 0) > SEND_WAIT then return nil end
    return s
end

--- The SendMail hook: notes a letter to one of your own characters. Every
--- letter takes the slot (one to anybody else as a blank), replacing one
--- whose answer never came, so an answer always goes with its own letter.
function AM.OnSendMail(recipient)
    local t = GetTime and GetTime() or 0
    wipe(sending)
    local entry = { skip = true, clock = t }
    -- Noted for the "sent" count (alts.mailSent), and always for the
    -- requests it may answer.
    local to = AM.FindRecipient(recipient)
    if to then
        local items, money, cod = sendContents()
        if items ~= "" or money > 0 then
            entry = { to = to, items = items, money = money, cod = cod, clock = t, count = on("alts.mailSent") }
        end
    end
    sending[1] = entry
end

-- The requests (F.Alts:AddRequest) a letter to `to` answers: taken off.
local function answerRequests(A, to, items)
    if type(A.RequestsSent) ~= "function" or type(items) ~= "string" or items == "" then return nil end
    local ok, done = pcall(A.RequestsSent, A, F.PlayerKey(), to, unpackCounts(items))
    return ok and done or nil
end

--- MAIL_SEND_SUCCESS: the letter in flight is on its way.
function AM.OnSendSuccess()
    local s = takeSending()
    if not s or s.skip then return false end
    local A = alts()
    if not A then return false end
    answerRequests(A, s.to, s.items)
    if not s.count or not ensureRecord(s.to) then return false end
    local list = freshPending(savedPending(s.to))
    local t = now()
    list[#list + 1] = {
        at = t, from = F.PlayerKey(), items = s.items ~= "" and s.items or nil,
        money = s.money > 0 and s.money or nil, cod = s.cod > 0 and s.cod or nil,
    }
    while #list > PENDING_MAX do table.remove(list, 1) end
    local ok, done = pcall(A.SetSection, A, s.to, "pending", list, t)
    return ok and done and true or false
end

--- MAIL_FAILED: the letter didn't go. With nothing waiting it was another
--- mailbox failure (a take with full bags): nothing to drop.
function AM.OnSendFailed()
    wipe(sending)
end

--------------------------------------------------------------- Reading

local mailOpen = false
local readQueued = false
AM.last = nil                    -- what the last read found (this session)
local lastSig, lastWrite

-- Letters in the open mailbox by sender, for the "pending" hand-over:
-- lower(name as the mailbox shows it) -> list of letter ages (seconds).
local function ownSenders(letters)
    local out = {}
    for _, L in ipairs(letters) do
        if type(L.sender) == "string" then
            local k = stripRealm(L.sender):lower()
            out[k] = out[k] or {}
            table.insert(out[k], L.age)
        end
    end
    return out
end

local function firstWord(name)
    local first = F.FirstName and F.FirstName(name) or (type(name) == "string" and name:match("^%s*(%S+)"))
    return type(first) == "string" and first:lower() or nil
end

-- lower(first name) -> true for first names only one of your characters
-- has: a mailbox that shows a sender by first name alone can still be read.
local function uniqueFirstNames(A)
    local seen = {}
    for name in pairs(ownNames(A)) do
        local first = firstWord(name)
        if first then seen[first] = (seen[first] or 0) + 1 end
    end
    local out = {}
    for first, n in pairs(seen) do if n == 1 then out[first] = true end end
    return out
end

-- This character's "pending" after a mailbox read: letters that had time
-- to arrive, or that are in the box (a letter from that sender no older
-- than the send), are seen now. Still in transit: kept.
local function settlePending(A, letters)
    local me = F.PlayerKey()
    local list = savedPending(me)
    if not list or #list == 0 then return end
    local senders = ownSenders(letters)
    local firsts
    local t = now()
    local keep = {}
    for _, e in ipairs(freshPending(list)) do
        local seen = t - e.at >= ARRIVE
        if not seen then
            local full = stripRealm(e.from):lower()
            local ages = senders[full]
            if not ages then
                -- The sender shown by first name alone, when only one of
                -- your characters has it.
                local first = firstWord(full)
                firsts = firsts or uniqueFirstNames(A)
                if first and first ~= full and firsts[first] then ages = senders[first] end
            end
            for _, age in ipairs(ages or {}) do
                if age == nil or age <= (t - e.at) + 120 then seen = true break end
            end
        end
        if not seen then keep[#keep + 1] = e end
    end
    if #keep ~= #list then pcall(A.SetSection, A, me, "pending", #keep > 0 and keep or nil, t) end
end

-- One attachment: item ID, count, and its link when the client gives one
-- (weapons and armor are kept by link: a random suffix stays itself).
local function inboxItem(i, a)
    local name, id, _, n, _, _, isCurrency = call(_G.GetInboxItem, i, a)
    if not name or secret(name) or isCurrency then return nil end
    id = itemIDOf(id)
    local link = call(_G.GetInboxItemLink, i, a)
    if type(link) ~= "string" or secret(link) then link = nil end
    if not id then id = itemIDOf(link) end
    if (not id or not link) and C_TooltipInfo and C_TooltipInfo.GetInboxItem then
        local data = call(C_TooltipInfo.GetInboxItem, i, a)
        local h = type(data) == "table" and call(function() return data.hyperlink end)
        if type(h) == "string" and not secret(h) then
            link = link or h
            id = id or itemIDOf(h)
        end
    end
    n = tonumber(n) or 1
    if not id or n <= 0 then return nil end
    return id, n, link
end

--- Reads the open mailbox and saves it. Returns the snapshot, or nil when
--- the mailbox isn't open or the reader is off.
function AM.ReadInbox()
    if not mailOpen then return nil end
    local readMail, readSent = on("alts.mail"), on("alts.mailSent")
    if not (readMail or readSent) then return nil end
    local A = alts()
    if not A then return nil end
    local shown, total = call(_G.GetInboxNumItems)
    shown, total = tonumber(shown), tonumber(total)
    if not shown then return nil end
    total = math.max(total or shown, shown)
    local t = now()
    local read = math.min(shown, INBOX_MAX)
    local counts, soon, till, codCounts = {}, {}, {}, {}
    local exp, codExp = {}, {}
    local money, cod = 0, 0
    local letters = {}
    local fromAlts, fromAltsItems = 0, 0
    local gear = {}                  -- weapons and armor by item string (DATA-05)
    local INV = F.Inventory
    local AS = F.AltStore
    local maxRecv = math.min(tonumber(_G.ATTACHMENTS_MAX_RECEIVE) or ATTACH_RECEIVE, ATTACH_RECEIVE)
    for i = 1, read do
        local _, _, sender, _, lm, lcod, daysLeft, itemCount = call(_G.GetInboxHeaderInfo, i)
        if secret(sender) then sender = nil end
        daysLeft = tonumber(daysLeft)
        -- Days left is the client's own float: to the minute, so the same
        -- letter keeps the same expiry from one read to the next.
        local ends = daysLeft and toMinute(t + daysLeft * DAY) or nil
        lm, lcod = tonumber(lm) or 0, tonumber(lcod) or 0
        money, cod = money + lm, cod + lcod
        local n = 0
        if (tonumber(itemCount) or 0) > 0 then
            for a = 1, maxRecv do
                local id, c, link = inboxItem(i, a)
                if id then
                    n = n + c
                    if lcod > 0 then
                        -- Not this character's until it pays: kept apart.
                        codCounts[id] = (codCounts[id] or 0) + c
                    else
                        counts[id] = (counts[id] or 0) + c
                        local str = link and INV and INV.IsGear and INV.IsGear(id) and AS and AS.ItemString(link)
                        if str then
                            local e = gear[str]
                            if e then e.n = e.n + c else gear[str] = { n = c, bound = false } end
                        end
                        if ends then
                            if not soon[id] or ends < soon[id] then soon[id] = ends end
                            if not till[id] or ends > till[id] then till[id] = ends end
                        end
                    end
                end
            end
        end
        if ends then
            exp[#exp + 1] = ends
            if lcod > 0 then codExp[#codExp + 1] = ends end
        end
        -- How long the letter has been there: C.O.D. letters last 3 days.
        local life = lcod > 0 and COD_DAYS or MAIL_DAYS
        local L = { sender = type(sender) == "string" and sender or nil,
            age = daysLeft and math.max(0, math.floor((life - daysLeft) * DAY)) or nil }
        letters[#letters + 1] = L
        if L.sender and AM.FindRecipient(L.sender) then
            fromAlts, fromAltsItems = fromAlts + 1, fromAltsItems + n
        end
    end
    table.sort(exp)
    table.sort(codExp)
    local snap = {
        items = packCounts(counts), money = money, cod = cod, letters = read, total = total,
        partial = total > read or nil, soon = soon, till = till, exp = exp,
        codExp = #codExp > 0 and codExp or nil,
        codItems = next(codCounts) and packCounts(codCounts) or nil,
    }
    AM.last = { at = t, fromAlts = fromAlts, fromAltsItems = fromAltsItems, letters = read, total = total }

    if readSent then pcall(settlePending, A, letters) end
    if not readMail then return snap end

    -- The same box again soon after (every take fires an update): only the
    -- stamp moves, nobody needs telling.
    local sig = table.concat({ snap.items, money, cod, read, total, exp[1] or 0 }, "|")
    local AS = F.AltStore
    if sig == lastSig and lastWrite and t - lastWrite < 30 and AS and AS.Mine then
        local r = AS.Mine()
        if r and type(r.mail) == "table" then
            AS.Stamp(r, "mail", t)
            return snap
        end
    end
    local ok, done = pcall(A.SetSection, A, nil, "mail", snap, t)
    if ok and done then lastSig, lastWrite = sig, t end
    -- Its weapons and armor by item string, next to the bags' and bank's.
    if ok and done and AS and AS.SetGear and AS.Mine then
        local r = AS.Mine()
        if r and AS.SetGear(r, "m", gear) and AS.Changed then AS.Changed(F.PlayerKey(), "gear") end
    end
    return snap
end

-- The read waiting, now (nothing when none is).
local function flushRead()
    if not readQueued then return end
    readQueued = false
    local ok, err = pcall(AM.ReadInbox)
    if not ok and not AM.errored then
        AM.errored = true
        F.Errors.Caught("mail", err)
    end
end

local function queueRead()
    if readQueued then return end
    readQueued = true
    if C_Timer and C_Timer.After then C_Timer.After(0.3, flushRead) else flushRead() end
end

--- Whether the mailbox is open (tests).
function AM.IsOpen() return mailOpen end

--- Blizzard's mail window is actually on screen.
function AM.MailboxShown()
    return _G.MailFrame and _G.MailFrame:IsVisible() and true or false
end

--- Items left in an unsent letter while no mailbox is open (they show
--- locked, count 0, and can't be picked up): back to the bags. Runs a few
--- seconds after each login / reload.
function AM.ReturnStrayAttachments()
    if mailOpen or AM.MailboxShown() then return 0 end
    if InCombatLockdown and InCombatLockdown() then return 0 end
    if not (_G.HasSendMailItem and _G.ClickSendMailItemButton) then return 0 end
    local back = 0
    for i = 1, (_G.ATTACHMENTS_MAX_SEND or 12) do
        local okH, has = pcall(_G.HasSendMailItem, i)
        if okH and has then
            pcall(_G.ClickSendMailItemButton, i, true)
            back = back + 1
        end
    end
    if back > 0 then
        if _G.CursorHasItem and _G.CursorHasItem() and _G.ClearCursor then _G.ClearCursor() end
        F.Print(back .. (back == 1 and " item was" or " items were") .. " stuck in an unsent letter - put back in your bags.")
    end
    return back
end

--------------------------------------------------------------- Requests

-- "Mail me" requests (F.Alts:AddRequest): said at the mailbox of the
-- character asked, once per session for the same list.
local REQUEST_ITEMS = 4          -- items named in the line, at most
local requestsSaid

-- How many you carry (bags, read live) and have in the bank (as last read).
local function haveOf(A, id)
    local get = (C_Item and C_Item.GetItemCount) or _G.GetItemCount
    local bags = tonumber((call(get, id))) or 0
    local ok, bank = pcall(A.Count, A, id, F.PlayerKey(), "bank")
    return bags, (ok and tonumber(bank)) or 0
end

--- What your other characters asked this one to mail them, as one line
--- ("Your alts asked this character for: 2 Coarse Stone for Walord
--- Icyhot (you carry 1) · ... Asked 2 days ago."), or nil when nothing is
--- asked or it's switched off (alts.mailRequests). Second value: a
--- signature of the list.
function AM.RequestLine()
    local A = altsOn()
    if not A or type(A.Requests) ~= "function" or not on("alts.mailRequests") then return nil end
    local ok, list = pcall(A.Requests, A, { from = F.PlayerKey() })
    if not ok or type(list) ~= "table" or #list == 0 then return nil end
    table.sort(list, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.id < b.id
    end)
    local parts, sig = {}, {}
    for i, e in ipairs(list) do
        sig[#sig + 1] = e.id .. ":" .. e.n .. ":" .. e.to
        if i <= REQUEST_ITEMS then
            local text = e.n .. " " .. itemName(e.id) .. " for " .. linkedName(A, e.to)
            local bags, bank = haveOf(A, e.id)
            if bags < e.n then
                if bags > 0 then text = text .. " (you carry " .. bags .. ")"
                elseif bank > 0 then text = text .. " (in your bank)"
                else text = text .. " (you have none)" end
            end
            parts[#parts + 1] = text
        end
    end
    if #list > REQUEST_ITEMS then parts[#parts + 1] = (#list - REQUEST_ITEMS) .. " more" end
    local asked = A.Ago and A:Ago(list[1].at) or nil
    local line = "Your alts asked this character for: " .. table.concat(parts, DOT) .. "."
    if asked and asked ~= "" then line = line .. " Asked " .. asked .. "." end
    return line, table.concat(sig, ",")
end

-- At the mailbox: the requests, unless this session said the same list.
local function sayRequests()
    if not mailOpen then return end
    local ok, line, sig = pcall(AM.RequestLine)
    if not ok or not line or sig == requestsSaid then return end
    requestsSaid = sig
    F.Print(line)
end

--------------------------------------------------------------- Places

-- itemID -> { [key] = { mail = n, ah = { { q, exp } }, sent = { { n, at } } } }
-- for the included characters of your faction, and key -> roster row.
-- Rebuilt after a change, never while a tooltip draws.
local index, indexRows, indexAt = nil, nil, -INDEX_LIFE

local function dirty()
    index = nil
    ownMap = nil
end

local function eachListing(sec, fn)
    if type(sec) ~= "table" then return end
    local list = type(sec.listings) == "table" and sec.listings or sec
    for _, l in pairs(list) do
        if type(l) == "table" then
            local s = l.s or l.itemString or l.link
            local id = tonumber(l.id or l.itemID) or itemIDOf(s)
            local q = math.max(1, tonumber(l.q or l.qty or l.quantity) or 1)
            if id then fn(id, q, tonumber(l.exp or l.ends), l) end
        end
    end
end

local function buildIndex(A)
    local out, rows = {}, {}
    local ok, list = pcall(A.List, A, {})
    for _, row in ipairs((ok and type(list) == "table") and list or {}) do
        -- A linked account's character only with its details (sync v2).
        local v = not row.isMe and (not row.countsOnly or row.synced) and A:Get(row.key)
        if v then
            rows[row.key] = row
            local function slot(id)
                local byKey = out[id]
                if not byKey then byKey = {} out[id] = byKey end
                local e = byKey[row.key]
                if not e then e = { mail = 0, ah = {}, sent = {} } byKey[row.key] = e end
                return e
            end
            if type(v.mail) == "table" and type(v.mail.items) == "string" then
                for id, n in pairs(unpackCounts(v.mail.items)) do slot(id).mail = n end
            end
            for _, p in ipairs(type(v.pending) == "table" and v.pending or {}) do
                if type(p) == "table" and type(p.at) == "number" and type(p.items) == "string" then
                    for id, n in pairs(unpackCounts(p.items)) do
                        local s = slot(id).sent
                        s[#s + 1] = { n = n, at = p.at }
                    end
                end
            end
            eachListing(v.ah, function(id, q, ends)
                local s = slot(id).ah
                s[#s + 1] = { q = q, exp = ends }
            end)
        end
    end
    index, indexRows = out, rows
    indexAt = GetTime and GetTime() or 0
end

-- When `key`'s mailbox was last read (nil: never).
local function mailReadAt(A, key, t)
    local ok, secs = pcall(A.Age, A, key, "mail")
    if ok and type(secs) == "number" then return t - secs end
    return nil
end

-- A sale's mail can take up to an hour to come: a mailbox read more than
-- this long after a listing ended had its letter in it (YourSin 11-25).
local AH_MAIL_DELAY = 3600

-- A letter sent at `sentAt` is in the recipient's hands once its mailbox
-- was read after it had time to arrive (that read missed the hand-over).
local function seenSince(readAt, sentAt)
    return readAt ~= nil and readAt >= sentAt + ARRIVE
end

local function ensureIndex(A)
    local clock = GetTime and GetTime() or 0
    if not index or clock - indexAt > INDEX_LIFE then buildIndex(A) end
    return index, indexRows
end

--- Where an item is besides bags, bank and gear, per included alt of your
--- faction: { [key] = { row, mail, mailAt, mailState, partial = { letters,
--- total } | nil, sent, sentAt (newest), ah, ahAt, ahState, ahEnded } }
--- (counts 0 when none; mail only while it can still be there, auctions
--- only while running). nil when the alt layer or every part is off.
function AM:Places(item)
    local A = altsOn()
    if not A then return nil end
    local showMail, showSent, showAH = on("alts.mail"), on("alts.mailSent"), on("alts.tipAH")
    if not (showMail or showSent or showAH) then return nil end
    local id = itemIDOf(item) or (F.AltStore and F.AltStore.ItemID and F.AltStore.ItemID(item))
    if type(id) ~= "number" then return nil end
    local idx, rows = ensureIndex(A)
    local byKey = idx[id]
    if not byKey then return nil end
    local t = now()
    local out
    for key, e in pairs(byKey) do
        local v = A:Get(key)
        local info = { row = rows[key], mail = 0, sent = 0, ah = 0, ahEnded = 0 }
        if showMail and e.mail > 0 and v and type(v.mail) == "table" then
            local secs, state = A:Age(key, "mail")
            local readAt = secs and (t - secs) or nil
            local last = type(v.mail.till) == "table" and tonumber(v.mail.till[id])
                or (readAt and readAt + MAIL_LIFE)
            if last and last > t then
                info.mail, info.mailAt, info.mailState = e.mail, readAt, state
                if v.mail.partial then info.partial = { v.mail.letters, v.mail.total } end
            end
        end
        if showSent and #e.sent > 0 then
            local readAt = mailReadAt(A, key, t)
            for _, s in ipairs(e.sent) do
                if t - s.at < MAIL_LIFE and not seenSince(readAt, s.at) then
                    info.sent = info.sent + s.n
                    if not info.sentAt or s.at > info.sentAt then info.sentAt = s.at end
                end
            end
        end
        if showAH and #e.ah > 0 then
            local secs, state = A:Age(key, "ah")
            local readAt = secs and (t - secs) or nil
            local mailAt = mailReadAt(A, key, t)
            for _, l in ipairs(e.ah) do
                local live
                if l.exp then live = l.exp > t else live = readAt ~= nil and t - readAt < AH_LISTING_FOR end
                if live then info.ah = info.ah + l.q
                elseif l.exp and not (mailAt and l.exp + AH_MAIL_DELAY <= mailAt) then
                    -- (Not one a later mailbox read already had: YourSin 11-25.)
                    info.ahEnded = info.ahEnded + l.q
                end
            end
            if info.ah > 0 then info.ahAt, info.ahState = readAt, state end
        end
        if info.mail > 0 or info.sent > 0 or info.ah > 0 or info.ahEnded > 0 then
            out = out or {}
            out[key] = info
        end
    end
    return out
end

--- Mail sent to `key` and not seen there yet: how many of `item` (every
--- item when nil) and when the newest went. For "send to" lists: what's on
--- its way needn't be suggested again.
function AM:Pending(key, item)
    local A = alts()
    local v = A and A:Get(key)
    if not v or type(v.pending) ~= "table" then return 0, nil end
    local id = item and (itemIDOf(item) or (F.AltStore and F.AltStore.ItemID and F.AltStore.ItemID(item)))
    local t, n, at = now(), 0, nil
    local readAt = mailReadAt(A, key, t)
    for _, p in ipairs(v.pending) do
        if type(p) == "table" and type(p.at) == "number" and t - p.at < MAIL_LIFE and not seenSince(readAt, p.at) then
            local c = unpackCounts(p.items)
            local add = 0
            if id then add = c[id] or 0 else for _, x in pairs(c) do add = add + x end end
            if add > 0 then
                n = n + add
                if not at or p.at > at then at = p.at end
            end
        end
    end
    return n, at
end

--- One alt's letters as numbers (CIP's Alt Mail, anyone who adds them
--- up): { letters (still there from its last mailbox read), items (in
--- them), sent (letters sent to it, not seen there yet), sentItems, money
--- (gold in both), readAt (nil: never read, or alts.mail off) }. Follows
--- alts.mail / alts.mailSent. nil for a character nobody knows.
function AM:Counts(key)
    local A = alts()
    local v = A and A:Get(key)
    if not v then return nil end
    local t = now()
    local res = { letters = 0, items = 0, sent = 0, sentItems = 0, money = 0 }
    local m = type(v.mail) == "table" and v.mail or nil
    local secs = A:Age(key, "mail")
    local readAt = type(secs) == "number" and (t - secs) or nil
    if readAt and m and on("alts.mail") then
        res.readAt = readAt
        -- A read older than a letter's longest stay has nothing left in it.
        if t - readAt < MAIL_LIFE then
            if type(m.exp) == "table" then
                for _, e in ipairs(m.exp) do
                    if (tonumber(e) or 0) > t then res.letters = res.letters + 1 end
                end
            else
                res.letters = tonumber(m.letters) or 0
            end
            for id, n in pairs(unpackCounts(m.items)) do
                local last = type(m.till) == "table" and tonumber(m.till[id])
                if not last or last > t then res.items = res.items + n end
            end
            res.money = res.money + math.max(0, tonumber(m.money) or 0)
        end
    end
    if on("alts.mailSent") and type(v.pending) == "table" then
        for _, p in ipairs(v.pending) do
            if type(p) == "table" and type(p.at) == "number" and t - p.at < MAIL_LIFE
                and not seenSince(readAt, p.at) then
                res.sent = res.sent + 1
                for _, n in pairs(unpackCounts(p.items)) do res.sentItems = res.sentItems + n end
                res.money = res.money + math.max(0, tonumber(p.money) or 0)
            end
        end
    end
    return res
end

--------------------------------------------------------------- Summaries

--- Letters on `key` that go within `within` seconds (from now): count, the
--- first one's expiry, C.O.D. letters among them, and the item IDs whose
--- first letter goes then.
function AM:Expiring(key, within)
    local A = alts()
    local v = A and A:Get(key)
    local m = v and type(v.mail) == "table" and v.mail
    if not m or type(m.exp) ~= "table" then return 0 end
    local t = now()
    local n, first, cods, ids = 0, nil, 0, {}
    for _, e in ipairs(m.exp) do
        e = tonumber(e)
        if e and e > t and e - t <= within then
            n = n + 1
            if not first or e < first then first = e end
        end
    end
    for _, e in ipairs(type(m.codExp) == "table" and m.codExp or {}) do
        e = tonumber(e)
        if e and e > t and e - t <= within then cods = cods + 1 end
    end
    for id, e in pairs(type(m.soon) == "table" and m.soon or {}) do
        e = tonumber(e)
        if e and e > t and e - t <= within then ids[#ids + 1] = id end
    end
    table.sort(ids)
    return n, first, cods, ids
end

-- Listings in an alt's saved auctions past their end time - sold or
-- returned, the end time alone can't tell - that ended within a letter's
-- stay (what they left waits in the mailbox at most that long): { [listing
-- key] = { id, q } }, quantities by item, and the number of items.
-- Auction saves one entry per item, price and suffix, so q is the items of
-- every auction in it.
--- Listings past their end time, still waiting as mail. readAt (the alt's
--- last mailbox read, or nil): one that ended well before that read is
--- left out - the read already had its letter (YourSin 11-25: "60 items
--- at the AH ended" for days after the shaman had emptied his mailbox,
--- until he visited the auction house again).
local function endedListings(v, t, readAt)
    local list, byId, total = {}, {}, 0
    if type(v) ~= "table" then return list, byId, total end
    eachListing(v.ah, function(id, q, ends, l)
        if ends and ends <= t and t - ends < MAIL_LIFE
            and not (readAt and ends + AH_MAIL_DELAY <= readAt) then
            local k = id .. ":" .. tostring(l.u or 0) .. ":" .. ends
            if l.s then k = k .. ":" .. tostring(l.s) end
            local e = list[k]
            if e then e.q = e.q + q else list[k] = { id = id, q = q } end
            byId[id] = (byId[id] or 0) + q
            total = total + q
        end
    end)
    return list, byId, total
end

-- Expiry tints (plan MAIL-09): amber under 3 days, red under 1.
local AMBER, RED = "|cffffb347", "|cffff5959"

--- The tint for a letter that goes in `secs`: "|cff..." or "".
function AM.ExpiryColor(secs)
    if type(secs) ~= "number" then return "" end
    if secs < DAY then return RED end
    if secs < 3 * DAY then return AMBER end
    return ""
end

--- An alt's mailbox as one line (minimap hover, info panels): text and its
--- age, or nil when nothing is known to be there. "4 letters (2 items) ·
--- 1 expires in 2 days · sent 5m ago, not seen · 5 items at the AH ended
--- (sold or returned), listed 26h ago". When every letter read has passed
--- its expiry since: "3 letters may already be returned or gone".
--- opts.color: the expiry part amber under 3 days, red under 1.
function AM:Summary(key, opts)
    opts = opts or {}
    local A = altsOn()
    local v = A and A:Get(key)
    if not v then return nil end
    local t = now()
    local parts = {}
    local m = type(v.mail) == "table" and v.mail or nil
    local secs = A:Age(key, "mail")
    local readAt = secs and (t - secs) or nil
    if on("alts.mail") and m and readAt and t - readAt < MAIL_LIFE then
        local left = 0
        for _, e in ipairs(type(m.exp) == "table" and m.exp or {}) do
            if (tonumber(e) or 0) > t then left = left + 1 end
        end
        if type(m.exp) ~= "table" then left = tonumber(m.letters) or 0 end
        if left > 0 then
            local items = 0
            for id, n in pairs(unpackCounts(m.items)) do
                local last = type(m.till) == "table" and tonumber(m.till[id])
                if not last or last > t then items = items + n end
            end
            local text = left .. (left == 1 and " letter" or " letters")
            if m.partial and m.total then text = text .. " of " .. m.total end
            if items > 0 then text = text .. " (" .. items .. (items == 1 and " item" or " items") .. ")" end
            parts[#parts + 1] = text
            local warn = tonumber(opt("alts.mailExpiryWarn")) or 3
            local n, first = self:Expiring(key, math.max(warn, 1) * DAY)
            if n > 0 then
                local text = n .. " " .. (n == 1 and "expires " or "expire ") .. inText(first - t)
                local tint = opts.color and AM.ExpiryColor(first - t) or ""
                parts[#parts + 1] = tint ~= "" and (tint .. text .. "|r") or text
            end
        elseif type(m.exp) == "table" and #m.exp > 0 then
            -- Every letter it read has passed its expiry since: returned or
            -- deleted by now, or taken - the read can't say which.
            local gone = #m.exp
            parts[#parts + 1] = gone .. (gone == 1 and " letter" or " letters") .. " may already be returned or gone"
        end
    end
    local mailShown = #parts > 0
    if on("alts.mailSent") then
        local n, at = self:Pending(key)
        if n > 0 then parts[#parts + 1] = "sent " .. A:Ago(at, true) .. " ago, not seen" end
    end
    -- Auctions past their end time (OVER-15): what they left is mail.
    local ahShown = false
    if on("alts.ahEndedWarn") then
        local _, _, ended = endedListings(v, t, mailReadAt(A, key, t))
        if ended > 0 then
            local text = ended .. (ended == 1 and " item" or " items") .. " at the AH ended (sold or returned)"
            local ahSecs = A:Age(key, "ah")
            if mailShown and ahSecs then text = text .. ", listed " .. A:Ago(t - ahSecs, true) .. " ago" end
            parts[#parts + 1] = text
            ahShown = true
        end
    end
    if #parts == 0 then return nil end
    local age
    if mailShown then age = A:AgeText(key, "mail", { color = true })
    elseif ahShown then age = A:AgeText(key, "ah", { color = true }) end
    return table.concat(parts, DOT), age
end

--- Every included alt's mailbox line: { { key, name, text, age }, ... },
--- the oldest letter to go first. opts.max: at most this many.
function AM:Lines(opts)
    opts = opts or {}
    local A = altsOn()
    local out = {}
    if not A then return out end
    local ok, rows = pcall(A.List, A, {})
    for _, row in ipairs((ok and type(rows) == "table") and rows or {}) do
        if not row.countsOnly or row.synced then
            local text, age = self:Summary(row.key)
            if text then
                local _, first = self:Expiring(row.key, MAIL_LIFE)
                out[#out + 1] = { key = row.key, name = A:Name(row.key), text = text, age = age, first = first }
            end
        end
    end
    table.sort(out, function(a, b)
        if (a.first ~= nil) ~= (b.first ~= nil) then return a.first ~= nil end
        if a.first and b.first and a.first ~= b.first then return a.first < b.first end
        return a.key < b.key
    end)
    if opts.max and #out > opts.max then
        for i = #out, opts.max + 1, -1 do out[i] = nil end
    end
    return out
end

--------------------------------------------------------------- Login alerts

local function names(ids, max)
    local list = {}
    for i, id in ipairs(ids) do
        if i > max then break end
        list[#list + 1] = itemName(id)
    end
    local text = table.concat(list, ", ")
    if #ids > max then text = text .. " and " .. (#ids - max) .. " more" end
    return text
end

-- "5 Linen Cloth, 2 Copper Ore and 1 more" - the most first.
local function amounts(byId, max)
    local ids = {}
    for id in pairs(byId) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b)
        if byId[a] ~= byId[b] then return byId[a] > byId[b] end
        return a < b
    end)
    local list = {}
    for i, id in ipairs(ids) do
        if i > max then break end
        list[#list + 1] = byId[id] .. " " .. itemName(id)
    end
    local text = table.concat(list, ", ")
    if #ids > max then text = text .. " and " .. (#ids - max) .. " more" end
    return text
end

-- The saved warning for the letter that goes at `e`: the key, and how far
-- it was warned (0: not yet). Each read works a letter's expiry out again
-- from the client's days left, so the same letter can come back a little
-- off: a saved key within EXP_SLACK that no other letter of this read has
-- taken is this letter's, moved to its new expiry.
local function warnedKey(mine, e, taken)
    local k = tostring(e)
    if not mine then
        taken[k] = true
        return k, 0
    end
    local best, bestGap
    for saved in pairs(mine) do
        local se = tonumber(saved)
        if se and not taken[saved] then
            local gap = math.abs(se - e)
            if gap <= EXP_SLACK and (not bestGap or gap < bestGap) then best, bestGap = saved, gap end
        end
    end
    if best and best ~= k then
        mine[k] = math.max(tonumber(mine[k]) or 0, tonumber(mine[best]) or 0)
        mine[best] = nil
    end
    taken[k] = true
    return k, tonumber(mine[k]) or 0
end

-- Mail about to go on each included alt, not said yet: one line each,
-- with the warnings it would save ({ [letter key] = level }) - saved only
-- once the line is said.
local function mailExpiryLines(A, out)
    local days = tonumber(opt("alts.mailExpiryWarn")) or 0
    if days <= 0 or not on("alts.mail") then return end
    local warned = alertsDB("mail")
    if not warned then return end
    local t = now()
    local ok, rows = pcall(A.List, A, {})
    for _, row in ipairs((ok and type(rows) == "table") and rows or {}) do
        local v = not row.countsOnly and A:Get(row.key)
        local m = v and type(v.mail) == "table" and v.mail
        if m and type(m.exp) == "table" then
            local mine = type(warned[row.key]) == "table" and warned[row.key] or nil
            local marks, taken, new, first = {}, {}, 0, nil
            local list = {}
            for _, e in ipairs(m.exp) do list[#list + 1] = tonumber(e) end
            table.sort(list)
            for _, e in ipairs(list) do
                if e > t and e - t <= days * DAY then
                    -- Once in the window, once more under a day.
                    local level = (e - t <= DAY) and 2 or 1
                    local k, had = warnedKey(mine, e, taken)
                    if had < level then
                        marks[k] = level
                        new = new + 1
                        if not first or e < first then first = e end
                    end
                end
            end
            if new > 0 then
                local n, soonest, cods, ids = AM:Expiring(row.key, days * DAY)
                first = soonest or first
                local text = "Mail on " .. linkedName(A, row.key) .. " expires " .. inText(first - t)
                    .. ": " .. n .. (n == 1 and " letter" or " letters")
                if #ids > 0 then text = text .. " (" .. names(ids, 3) .. ")" end
                if cods > 0 then text = text .. ", " .. cods .. " C.O.D." end
                text = text .. ". Mailbox read " .. A:AgeText(row.key, "mail", { long = true, color = true }) .. "."
                out[#out + 1] = { kind = "mail", key = row.key, at = first, text = text, marks = marks }
            end
        end
    end
end

-- Auctions on each included alt past their end time, not said yet, with
-- the listings it would save ({ [listing key] = true }).
local function ahEndedLines(A, out)
    if not on("alts.ahEndedWarn") then return end
    local warned = alertsDB("ah")
    if not warned then return end
    local t = now()
    local ok, rows = pcall(A.List, A, {})
    for _, row in ipairs((ok and type(rows) == "table") and rows or {}) do
        local v = not row.countsOnly and A:Get(row.key)
        if v and type(v.ah) == "table" then
            local mine = type(warned[row.key]) == "table" and warned[row.key] or {}
            local ended = endedListings(v, t, mailReadAt(A, row.key, t))
            -- Only listings still in the saved list stay remembered.
            local keep, marks, byId, n = {}, {}, {}, 0
            for k, l in pairs(ended) do
                if mine[k] then
                    keep[k] = true
                else
                    marks[k] = true
                    byId[l.id] = (byId[l.id] or 0) + l.q
                    n = n + l.q
                end
            end
            warned[row.key] = next(keep) and keep or nil
            if n > 0 then
                local text = amounts(byId, 3) .. " from your auctions on " .. linkedName(A, row.key)
                    .. " ended (sold or returned). Listed " .. A:AgeText(row.key, "ah", { long = true, color = true }) .. "."
                out[#out + 1] = { kind = "ah", key = row.key, at = t, text = text, marks = marks }
            end
        end
    end
end

-- A line was said: what it was about counts as said.
local function markSaid(l)
    local t = alertsDB(l.kind)
    if not t or type(l.marks) ~= "table" then return end
    local mine = type(t[l.key]) == "table" and t[l.key] or {}
    for k, level in pairs(l.marks) do
        if level == true then
            mine[k] = true
        elseif (tonumber(mine[k]) or 0) < level then
            mine[k] = level
        end
    end
    if next(mine) then t[l.key] = mine end
end

--- The login lines: alt mail about to go (alts.mailExpiryWarn, soonest
--- first) and then alt auctions that ended (alts.ahEndedWarn). Prints at
--- most a few lines; only what is printed counts as said, so the rest
--- comes at the next login. Returns the printed lines.
function AM.LoginAlerts()
    local A = altsOn()
    if not A then return {} end
    local out = {}
    pcall(mailExpiryLines, A, out)
    pcall(ahEndedLines, A, out)
    table.sort(out, function(a, b)
        if a.kind ~= b.kind then return a.kind == "mail" end
        if (a.at or 0) ~= (b.at or 0) then return (a.at or 0) < (b.at or 0) end
        return tostring(a.key) < tostring(b.key)
    end)
    local printed = {}
    for i, l in ipairs(out) do
        if i > ALERT_LINES then
            local more = #out - ALERT_LINES
            local text = "And " .. more .. " more about your alts - "
                .. (more == 1 and "it comes" or "they come") .. " at your next login."
            F.Print(text)
            printed[#printed + 1] = text
            break
        end
        F.Print(l.text)
        printed[#printed + 1] = l.text
        pcall(markSaid, l)
    end
    return printed
end

local REQUEST_LOGIN_LINES = 2    -- per side

--- The "mail me" login lines (plan MAIL-07, alts.requestLogin, off by
--- default): what this character is waiting on - "Waiting on Walord Bank:
--- 2 Coarse Stone (asked 1d ago)." - and what your alts asked it for -
--- "Brandy Mae asked this character for 2 Linen Cloth - FILL at a
--- mailbox." At most two of each, then "and N more". Nothing is filled or
--- sent. Returns the lines (not printed).
function AM.RequestLoginLines()
    local out = {}
    local A = altsOn()
    if not A or opt("alts.requestLogin") ~= true or type(A.Requests) ~= "function" then return out end
    local me = F.PlayerKey()
    local function grouped(list, by)
        local groups, order = {}, {}
        for _, e in ipairs(list) do
            local k = e[by]
            local g = groups[k]
            if not g then
                g = { key = k, items = {}, at = e.at }
                groups[k] = g
                order[#order + 1] = g
            end
            g.items[e.id] = (g.items[e.id] or 0) + (tonumber(e.n) or 0)
            if (e.at or 0) < (g.at or 0) then g.at = e.at end
        end
        table.sort(order, function(a, b)
            if (a.at or 0) ~= (b.at or 0) then return (a.at or 0) < (b.at or 0) end
            return tostring(a.key) < tostring(b.key)
        end)
        return order
    end
    local function add(order, line)
        for i, g in ipairs(order) do
            if i > REQUEST_LOGIN_LINES then
                local more = #order - REQUEST_LOGIN_LINES
                out[#out + 1] = "And " .. more .. " more " .. (more == 1 and "character" or "characters") .. "."
                break
            end
            out[#out + 1] = line(g)
        end
    end
    local okW, waiting = pcall(A.Requests, A, { to = me })
    add(grouped((okW and type(waiting) == "table") and waiting or {}, "from"), function(g)
        return "Waiting on " .. linkedName(A, g.key) .. ": " .. amounts(g.items, 3)
            .. " (asked " .. A:Ago(g.at) .. ")."
    end)
    local okA, asked = pcall(A.Requests, A, { from = me })
    add(grouped((okA and type(asked) == "table") and asked or {}, "to"), function(g)
        return linkedName(A, g.key) .. " asked this character for " .. amounts(g.items, 3) .. " - FILL at a mailbox."
    end)
    return out
end

-- Old alert notes of characters that are gone.
local function pruneAlerts(A)
    for _, kind in ipairs({ "mail", "ah" }) do
        local t = alertsDB(kind)
        if t then
            local cut = now()
            for key, list in pairs(t) do
                if type(list) ~= "table" or not A:Get(key) then
                    t[key] = nil
                elseif kind == "mail" then
                    for k in pairs(list) do
                        if (tonumber(k) or 0) < cut then list[k] = nil end
                    end
                    if not next(list) then t[key] = nil end
                end
            end
        end
    end
end

--------------------------------------------------------------- Logout reminder

-- Your bags' items set aside for alts (Bags' alt groupings): key -> count,
-- and key -> how many of those are gear upgrades for that alt.
local function setAside()
    local FB = _G.ForeverForgeBags
    local AG = FB and FB.AltGroups
    if not (AG and AG.Of and AG.Enabled) then return {}, {} end
    local okOn, enabled = pcall(AG.Enabled, AG)
    if not okOn or not enabled then return {}, {} end
    local INV = F.Inventory
    local bags = (INV and INV.CarriedBags and INV.CarriedBags()) or { 0, 1, 2, 3, 4 }
    local get = (C_Container and C_Container.GetContainerItemInfo) or (F.API and F.API.GetContainerItemInfo)
    local slots = (C_Container and C_Container.GetContainerNumSlots) or _G.GetContainerNumSlots
    local out, ups = {}, {}
    for _, bag in ipairs(bags) do
        for slot = 1, tonumber(call(slots, bag)) or 0 do
            local info = call(get, bag, slot)
            local id = type(info) == "table" and tonumber(info.itemID)
            if id then
                local guid
                if C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromBagAndSlot then
                    guid = call(function() return C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(bag, slot)) end)
                end
                local key = call(AG.Of, AG, { itemId = id, guid = guid, bag = bag, slot = slot,
                    link = info.hyperlink, bound = info.isBound and true or false })
                if type(key) == "string" then
                    out[key] = (out[key] or 0) + (tonumber(info.stackCount) or 1)
                    local A = F.Alts
                    if A and A.Upgrade and type(info.hyperlink) == "string" then
                        local ok, res = pcall(A.Upgrade, A, key, info.hyperlink)
                        if ok and type(res) == "table" and res.verdict == "up" then ups[key] = (ups[key] or 0) + 1 end
                    end
                end
            end
        end
    end
    return out, ups
end

local lastReminder

--- The line for /camp or /quit, or nil when nothing is waiting: items set
--- aside for alts still in your bags ("3 items set aside for Brandy Mae
--- (2 upgrades)"), alt mail about to go, what your alts asked this
--- character to mail, a Mass Mail & Trade queue. This character's items
--- only. Second value: true when items are set aside (SHOW ME).
function AM.LogoutReminder()
    local A = altsOn()
    if not A or not on("alts.logoutReminder") then return nil end
    local parts = {}
    local aside, ups = setAside()
    local keys = {}
    for key in pairs(aside) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b)
        if aside[a] ~= aside[b] then return aside[a] > aside[b] end
        return a < b
    end)
    for i, key in ipairs(keys) do
        if i > 2 then
            local rest = 0
            for j = 3, #keys do rest = rest + aside[keys[j]] end
            parts[#parts + 1] = rest .. " for " .. (#keys - 2) .. " more " .. ((#keys - 2) == 1 and "alt" or "alts")
            break
        end
        local n = aside[key]
        local up = ups[key] or 0
        parts[#parts + 1] = n .. (n == 1 and " item" or " items") .. " set aside for " .. linkedName(A, key)
            .. (up > 0 and (" (" .. up .. (up == 1 and " upgrade)" or " upgrades)")) or "")
    end
    local days = tonumber(opt("alts.mailExpiryWarn")) or 0
    if days > 0 and on("alts.mail") then
        local ok, rows = pcall(A.List, A, {})
        local shown = 0
        for _, row in ipairs((ok and type(rows) == "table") and rows or {}) do
            if not row.countsOnly then
                local n, first = AM:Expiring(row.key, days * DAY)
                if n > 0 and shown < 2 then
                    shown = shown + 1
                    parts[#parts + 1] = "mail on " .. linkedName(A, row.key) .. " expires " .. inText(first - now())
                end
            end
        end
    end
    if type(A.Requests) == "function" and on("alts.mailRequests") then
        local ok, reqs = pcall(A.Requests, A, { from = F.PlayerKey() })
        local n = ok and type(reqs) == "table" and #reqs or 0
        if n > 0 then
            parts[#parts + 1] = "your alts asked this character for " .. n .. (n == 1 and " thing" or " things")
        end
    end
    local MMT = _G.ForeverForgeMMT
    local Q = MMT and MMT.Queue
    if Q and type(Q.List) == "function" then
        local n = 0
        for _, e in ipairs(call(Q.List, Q) or {}) do
            if type(e) == "table" then n = n + (tonumber(e.want) or 0) end
        end
        if n > 0 then parts[#parts + 1] = n .. (n == 1 and " item" or " items") .. " still in the mail queue" end
    end
    if #parts == 0 then return nil end
    return "Before you go: " .. table.concat(parts, DOT) .. ".", #keys > 0
end

-- Opens the bags (ForeverForge Bags) on their Alts section; false without.
local function showAside()
    local FB = _G.ForeverForgeBags
    local C = FB and FB.Container
    if not (C and type(C.Show) == "function") then return false end
    return pcall(C.Show, C) and true or false
end

local function remindAtLogout()
    if InCombatLockdown and InCombatLockdown() then return end
    local clock = GetTime and GetTime() or 0
    if lastReminder and clock - lastReminder < 60 then return end
    local ok, line, aside = pcall(AM.LogoutReminder)
    if ok and line then
        lastReminder = clock
        F.Print(line)
        -- Items still to hand over: a note with SHOW ME (the bags), while
        -- the logout counts down. Logging out goes on either way.
        local W = F.Widgets
        local FB = _G.ForeverForgeBags
        if aside and W and W.Dialog and FB and FB.Container and FB.Container.Show then
            pcall(W.Dialog, W, {
                title = "Before you go",
                text = (line:gsub("^Before you go: ", "")),
                buttons = {
                    { "SHOW ME", "primary", function() showAside() end },
                    { "OK", "ghost", function() end },
                },
                noCancel = true,
            })
        end
    end
end

--------------------------------------------------------------- Minimap

-- Hovering the minimap mail icon: your alts' mail under Blizzard's lines.
local function minimapLines()
    if not on("alts.mailMinimap") then return end
    local tip = _G.GameTooltip
    if not (tip and tip.AddLine and tip.IsShown and tip:IsShown()) then return end
    local lines = AM:Lines({ max = 4 })
    if #lines == 0 then return end
    tip:AddLine(" ")
    tip:AddLine("Your alts", 0.6, 0.7, 0.76)
    for _, l in ipairs(lines) do
        if l.age and l.age ~= "" and tip.AddDoubleLine then
            tip:AddDoubleLine(l.name .. ": " .. l.text, l.age, 1, 1, 1, 0.6, 0.6, 0.6)
        else
            tip:AddLine(l.name .. ": " .. l.text, 1, 1, 1)
        end
    end
    if tip.Show then tip:Show() end
end

--------------------------------------------------------------- Requests: FILL

-- At the mailbox of the character asked (plan MAIL-07): a strip under the
-- mailbox, one row per character asking - "Brandy Mae: 2 Coarse Stone,
-- 5 Linen Cloth (you carry 1 of 2)" - with FILL. One click fills one
-- letter to that character with what you carry (a stack split to the
-- amount asked) and sets To:; you click Send. Never filled on open. Mass
-- Mail & Trade can show its own: AM.bannerOwner = "mmt" keeps this hidden.
local BANNER_ROWS = 3
local ROW_H = 22
AM.bannerOwner = nil

--- What your other characters asked this one for, by who asked: { { to,
--- items = { { id, n (asked), have (carried, up to n), bank } }, carried
--- (all asked is in your bags), some, inBank }, ... } oldest ask first.
function AM.RequestPlan()
    local A = altsOn()
    if not A or type(A.Requests) ~= "function" then return {} end
    local ok, list = pcall(A.Requests, A, { from = F.PlayerKey() })
    if not ok or type(list) ~= "table" then return {} end
    table.sort(list, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.id < b.id
    end)
    local out, byTo = {}, {}
    for _, e in ipairs(list) do
        local g = byTo[e.to]
        if not g then
            g = { to = e.to, items = {}, carried = true, some = false, inBank = false }
            byTo[e.to] = g
            out[#out + 1] = g
        end
        local bags, bank = haveOf(A, e.id)
        local have = math.min(bags, e.n)
        g.items[#g.items + 1] = { id = e.id, n = e.n, have = have, bank = bank }
        if have < e.n then g.carried = false end
        if have > 0 then g.some = true end
        if have < e.n and bank > 0 then g.inBank = true end
    end
    return out
end

-- Your bag slots with an item, smallest stack first: { { bag, slot, n } }.
local function slotsOf(id)
    local INV = F.Inventory
    local bags = (INV and INV.CarriedBags and INV.CarriedBags()) or { 0, 1, 2, 3, 4 }
    local get = (C_Container and C_Container.GetContainerItemInfo) or (F.API and F.API.GetContainerItemInfo)
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or _G.GetContainerNumSlots
    local out = {}
    for _, bag in ipairs(bags) do
        for slot = 1, tonumber(call(numSlots, bag)) or 0 do
            local info = call(get, bag, slot)
            if type(info) == "table" and tonumber(info.itemID) == id and not info.isLocked and not info.isBound then
                out[#out + 1] = { bag = bag, slot = slot, n = tonumber(info.stackCount) or 1 }
            end
        end
    end
    table.sort(out, function(a, b) return a.n < b.n end)
    return out
end

-- The Send Mail tab's free attachment slots, and how many are used.
local function freeAttachSlots()
    local free, used = {}, 0
    for i = 1, tonumber(_G.ATTACHMENTS_MAX_SEND) or ATTACH_SEND do
        local held = call(_G.HasSendMailItem, i)
        local name = call(_G.GetSendMailItem, i)
        if held or name then used = used + 1 else free[#free + 1] = i end
    end
    return free, used
end

--- Fill one letter to `toKey` with what it asked this character for: To:
--- set, then whole stacks, a stack split to what's left of the amount. It
--- never sends. -> placed (attachments), why (a sentence when nothing was
--- done).
function AM.FillRequest(toKey)
    -- The mailbox really on screen, not only the event flag: an item put
    -- in a letter with no mailbox stays locked in the game (Walord 10-17).
    if not (mailOpen and AM.MailboxShown()) then return 0, "Open a mailbox first." end
    if InCombatLockdown and InCombatLockdown() then return 0, "Not in combat - try again after the fight." end
    local A = alts()
    local v = A and A:Get(toKey)
    if not v or type(v.name) ~= "string" then return 0, "That character isn't known here any more." end
    local plan
    for _, g in ipairs(AM.RequestPlan()) do
        if g.to == toKey then plan = g end
    end
    if not plan then return 0, "Nothing is asked of this character any more." end
    local sendFrame = _G.SendMailFrame
    if not (sendFrame and sendFrame:IsShown()) and _G.MailFrameTab2 and _G.MailFrameTab2.Click then
        pcall(_G.MailFrameTab2.Click, _G.MailFrameTab2)
    end
    local box = _G.SendMailNameEditBox
    if not (sendFrame and sendFrame:IsShown() and box) then return 0, "Switch the mailbox to Send Mail." end
    local to = v.name
    local current = (box:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local free, used = freeAttachSlots()
    if used > 0 and current:lower() ~= to:lower() then
        return 0, "This letter already has items in it - send it or take them out first."
    end
    if (tonumber(call(_G.GetSendMailCOD)) or 0) > 0 then return 0, "This letter has C.O.D. set - clear it first." end
    if #free == 0 then return 0, "This letter is full - click Send, then FILL again for the rest." end
    if not plan.some then
        return 0, plan.inBank and "It's in your bank - open the bank first." or "You don't carry any of it."
    end
    if current ~= to then
        box:SetText(to)
        if box.ClearFocus then box:ClearFocus() end
    end
    local pickup = (C_Container and C_Container.PickupContainerItem) or _G.PickupContainerItem
    local split = (C_Container and C_Container.SplitContainerItem) or _G.SplitContainerItem
    local click = _G.ClickSendMailItemButton
    local hasItem = _G.CursorHasItem or function() return false end
    local clear = _G.ClearCursor or function() end
    if not (pickup and split and click) then return 0, "This mailbox can't take attachments from here." end
    -- What this letter already holds counts (those copies stay in the
    -- bags, locked, and still count in "have"): a second FILL adds only
    -- what's missing.
    local onLetter = {}
    if used > 0 then
        for i = 1, tonumber(_G.ATTACHMENTS_MAX_SEND) or ATTACH_SEND do
            local name, id, _, count = call(_G.GetSendMailItem, i)
            id = itemIDOf(id) or itemIDOf(call(_G.GetSendMailItemLink, i))
            if name and id then onLetter[id] = (onLetter[id] or 0) + (tonumber(count) or 1) end
        end
    end
    local placed, missing = 0, false
    for _, it in ipairs(plan.items) do
        local left = it.have - (onLetter[it.id] or 0)
        if left > 0 then missing = true end
        for _, sl in ipairs(slotsOf(it.id)) do
            if left <= 0 or placed >= #free then break end
            if hasItem() then clear() end
            if sl.n <= left then pcall(pickup, sl.bag, sl.slot) else pcall(split, sl.bag, sl.slot, left) end
            pcall(click, free[placed + 1])
            if hasItem() then
                clear()
                break
            end
            placed = placed + 1
            left = left - math.min(sl.n, left)
        end
    end
    if placed == 0 then
        if not missing then return 0, "Already on this letter - click Send." end
        return 0, "Nothing could be attached - try again in a moment."
    end
    return placed
end

-------------------------------------------------- Set aside (GAP-26)

-- Bags' alt groupings (ForeverForge Bags) while they're on; else nil.
local function altGroups()
    local FB = _G.ForeverForgeBags
    local AG = FB and FB.AltGroups
    if not (AG and AG.Of) then return nil end
    if AG.Enabled then
        local ok, enabled = pcall(AG.Enabled, AG)
        if not ok or not enabled then return nil end
    end
    return AG
end

--- Is `name` one of your characters? true by its full name: this account's
--- of your faction (AM.FindRecipient), or a linked account's - mail or a
--- trade to them is never "somebody else". nil when it can't be told: a
--- first name alone that one of yours has ("Brandy" could be Brandy Mae),
--- as Mass Mail & Trade's O.IsMine reads it. false otherwise.
function AM.IsOwnName(name)
    if AM.FindRecipient(name) then return true end
    local A = alts()
    if not A or type(name) ~= "string" or secret(name) then return false end
    name = stripRealm(name:gsub("^%s+", ""):gsub("%s+$", "")):lower()
    if name == "" then return false end
    local whole = name:find("%S%s+%S") ~= nil
    local ok, rows = pcall(A.List, A, { faction = "all", includeExcluded = true, accounts = true })
    for _, row in ipairs((ok and type(rows) == "table") and rows or {}) do
        if type(row.name) == "string" and not secret(row.name) then
            local own = row.name:lower()
            if whole then
                if own == name then return true end
            elseif own:match("^(%S+)") == name then
                return nil
            end
        end
    end
    return false
end

-- The bag copies of an item the game has locked - the ones sitting on the
-- open letter or in the trade - as Bags reads a slot: { itemId, guid, bag,
-- slot, link, bound, class }.
local function lockedCopies(id)
    local INV = F.Inventory
    local bags = (INV and INV.CarriedBags and INV.CarriedBags()) or { 0, 1, 2, 3, 4 }
    local get = (C_Container and C_Container.GetContainerItemInfo) or (F.API and F.API.GetContainerItemInfo)
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or _G.GetContainerNumSlots
    local out = {}
    for _, bag in ipairs(bags) do
        for slot = 1, tonumber(call(numSlots, bag)) or 0 do
            local info = call(get, bag, slot)
            if type(info) == "table" and tonumber(info.itemID) == id and info.isLocked then
                local guid
                if C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromBagAndSlot then
                    guid = call(function() return C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(bag, slot)) end)
                end
                local classID = C_Item and C_Item.GetItemInfoInstant and select(6, call(C_Item.GetItemInfoInstant, id))
                out[#out + 1] = { itemId = id, guid = (type(guid) == "string" and not secret(guid)) and guid or nil,
                    bag = bag, slot = slot, link = info.hyperlink, bound = info.isBound and true or false,
                    class = classID == 12 and "Quest" or nil }
            end
        end
    end
    return out
end

-- Which alt the item in a letter or trade slot is set aside for: its
-- locked bag copy first (gear set aside one copy at a time is told apart
-- by its GUID), else - no locked copy found - the item as a whole. Key or
-- nil.
local function asideKeyOf(AG, id)
    local copies = lockedCopies(id)
    for _, d in ipairs(copies) do
        local key = call(AG.Of, AG, d)
        if type(key) == "string" then return key end
    end
    if #copies == 0 then
        local key = call(AG.Of, AG, id)
        if type(key) == "string" then return key end
    end
    return nil
end

--- Items on the open letter that are set aside for one of your alts
--- (Bags' alt groupings) while it goes to somebody else (plan GAP-26): {
--- { index (attachment slot), itemID, key (the alt), name }, ... }. Empty
--- when the To: line is one of your characters (a linked account's too) or
--- may be (a first name alone one of yours has), or nothing is set aside. Gear set aside one copy at a time counts by
--- that copy. A warning only: nothing is ever blocked.
function AM.AsideAttachments(recipient)
    local out = {}
    local A = altsOn()
    local AG = altGroups()
    if not A or not AG then return out end
    if type(recipient) ~= "string" or secret(recipient) or recipient:gsub("%s", "") == "" then return out end
    if AM.IsOwnName(recipient) ~= false then return out end   -- yours, or can't tell
    for i = 1, tonumber(_G.ATTACHMENTS_MAX_SEND) or ATTACH_SEND do
        local name, id = call(_G.GetSendMailItem, i)
        id = itemIDOf(id) or itemIDOf(call(_G.GetSendMailItemLink, i))
        if name and id then
            local key = asideKeyOf(AG, id)
            if key then
                out[#out + 1] = { index = i, itemID = id, key = key, name = A:Name(key, { plain = true }) }
            end
        end
    end
    return out
end

--- The same for the trade window's own slots, while trading `partner`
--- (nil: whoever the trade is with): { { index, itemID, key, name } }.
function AM.AsideTradeSlots(partner)
    local out = {}
    local A = altsOn()
    local AG = altGroups()
    if not A or not AG then return out end
    partner = partner or call(_G.GetUnitName, "NPC", true)
    if type(partner) ~= "string" or secret(partner) or partner == "" then return out end
    if AM.IsOwnName(partner) ~= false then return out end   -- yours, or can't tell
    for i = 1, TRADE_SLOTS do
        -- (GetTradePlayerItemInfo's 8th answer is the item ID.)
        local id = itemIDOf((select(8, call(_G.GetTradePlayerItemInfo, i))))
        id = id or itemIDOf(call(_G.GetTradePlayerItemLink, i))
        if id then
            local key = asideKeyOf(AG, id)
            if key then
                out[#out + 1] = { index = i, itemID = id, key = key, name = A:Name(key, { plain = true }) }
            end
        end
    end
    return out
end

-- Without Mass Mail & Trade (it draws its own, behind its own setting):
-- an amber edge on a letter's attachment or a trade slot holding an item
-- set aside for one of your alts while it goes to somebody else, a
-- "Set aside for Brandy Mae" line on its tooltip, and one chat line per
-- item and person (alts.asideWarn). Our own frames over Blizzard's slots;
-- nothing of theirs is changed, nothing is ever blocked.
local asideMarks = { mail = {}, trade = {} }
local asideEdges = {}
local asideWarned = {}
local tradeOpen = false

local function mmtWarns()
    local MMT = _G.ForeverForgeMMT
    local O = type(MMT) == "table" and MMT.Offers or nil
    return type(O) == "table" and type(O.CheckSlots) == "function"
end

local function asideOn()
    return on("alts.asideWarn") and altsOn() ~= nil and not mmtWarns() and altGroups() ~= nil
end
AM.AsideWarnOn = asideOn

local function frameOrNil(v) return (type(v) == "table" and v.GetObjectType) and v or nil end

local function attachButton(i)
    local f = _G.SendMailFrame
    local list = type(f) == "table" and f.SendMailAttachments or nil
    return frameOrNil(type(list) == "table" and list[i] or nil) or frameOrNil(_G["SendMailAttachment" .. i])
end

local function tradeButton(i) return frameOrNil(_G["TradePlayerItem" .. i .. "ItemButton"]) end

local function amber()
    local M = F.Media
    local c = M and M.color and M.color.amber
    if type(c) == "table" and c[1] then return c[1], c[2], c[3] end
    return 1, 0.7, 0.2
end

local function edgeOn(button, show)
    if not button then return end
    local e = asideEdges[button]
    if show and not e then
        e = (F.NewFrame or CreateFrame)("Frame", nil, button)
        e:SetAllPoints(button)
        e:SetFrameLevel((button:GetFrameLevel() or 1) + 3)
        if e.EnableMouse then e:EnableMouse(false) end
        e.lines = {}
        for _, p in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
            { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
            local t = e:CreateTexture(nil, "OVERLAY")
            t:SetPoint(p[1], e, p[1], 0, 0)
            t:SetPoint(p[2], e, p[2], 0, 0)
            if p[3] then t:SetHeight(2) else t:SetWidth(2) end
            e.lines[#e.lines + 1] = t
        end
        asideEdges[button] = e
    end
    if not e then return end
    if show then
        -- The skin's amber, read each time (the skin can change).
        local r, g, b = amber()
        for _, t in ipairs(e.lines) do t:SetColorTexture(r, g, b, 0.95) end
    end
    e:SetShown(show and true or false)
end
AM.AsideEdgeShown = function(button) return asideEdges[button] ~= nil and asideEdges[button]:IsShown() or false end

local function asideClear(kind)
    wipe(asideMarks[kind])
    local n = kind == "mail" and (tonumber(_G.ATTACHMENTS_MAX_SEND) or ATTACH_SEND) or TRADE_SLOTS
    for i = 1, n do edgeOn(kind == "mail" and attachButton(i) or tradeButton(i), false) end
end

--- Look at the letter's attachments (or the trade's slots) again: edges,
--- tooltip marks, and - unless quiet (To: still being typed) - one chat
--- line per item and person. Returns how many slots are marked.
function AM.CheckAside(kind, quiet)
    if kind ~= "mail" and kind ~= "trade" then return 0 end
    if not asideOn() or (kind == "trade" and not tradeOpen) or (kind == "mail" and not mailOpen) then
        asideClear(kind)
        return 0
    end
    local who, list
    if kind == "mail" then
        who = _G.SendMailNameEditBox and _G.SendMailNameEditBox.GetText and _G.SendMailNameEditBox:GetText() or nil
        list = AM.AsideAttachments(who)
    else
        who = call(_G.GetUnitName, "NPC", true)
        list = AM.AsideTradeSlots(who)
    end
    asideClear(kind)
    for _, e in ipairs(list) do
        asideMarks[kind][e.index] = e
        edgeOn(kind == "mail" and attachButton(e.index) or tradeButton(e.index), true)
        if not quiet and type(who) == "string" then
            local k = kind .. "|" .. who:lower() .. "|" .. e.itemID
            if not asideWarned[k] then
                asideWarned[k] = true
                local M = F.Media
                local cc = (M and M.ccRole and call(M.ccRole, "amber")) or ""
                F.Print(cc .. itemName(e.itemID) .. " is set aside for " .. tostring(e.name or e.key)
                    .. " - it's going to " .. who .. "." .. (cc ~= "" and "|r" or ""))
            end
        end
    end
    return #list
end

-- The tooltip of a marked slot says who it's set aside for.
local function asideTip(tip, kind, i)
    local e = asideMarks[kind][i]
    if not (e and tip and tip.AddLine) then return end
    local r, g, b = amber()
    tip:AddLine("Set aside for " .. tostring(e.name or e.key), r, g, b, true)
    if tip.Show then tip:Show() end
end

local banner

local function asksText(A, g)
    local parts = {}
    for i, it in ipairs(g.items) do
        if i > 3 then
            parts[#parts + 1] = (#g.items - 3) .. " more"
            break
        end
        parts[#parts + 1] = it.n .. " " .. itemName(it.id)
    end
    local have
    if g.carried then have = "you carry it all"
    elseif g.some then have = "you carry some"
    elseif g.inBank then have = "in your bank - open the bank first"
    else have = "you have none" end
    return (A:Name(g.to) or stripRealm(g.to)) .. ": " .. table.concat(parts, ", ") .. " (" .. have .. ")"
end

local function bannerFrame()
    if banner then return banner end
    local parent = _G.MailFrame
    local M, W = F.Media, F.Widgets
    if not (parent and F.NewFrame and M and M.Label and W and W.Button) then return nil end
    local f = F.NewFrame("Frame", nil, parent)
    -- Below the mailbox's tabs (they hang under its bottom edge).
    f:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", 0, -34)
    f:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", 0, -34)
    f:SetHeight(ROW_H * 2)
    if M.CreatePanel then M:CreatePanel(f, "inset") end
    local color = M.color or {}
    f.title = M:Label(f, "Your alts asked this character for:", "body", 11, color.textMuted)
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -6)
    f.rows = {}
    for i = 1, BANNER_ROWS do
        local r = F.NewFrame("Frame", nil, f)
        r:SetHeight(ROW_H)
        r:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -18 - (i - 1) * ROW_H)
        r:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -18 - (i - 1) * ROW_H)
        r.fill = W:Button(r, "FILL", "primary", 54, 20)
        r.fill:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        r.fill:SetScript("OnClick", function(self)
            local placed, why = AM.FillRequest(self.fgKey)
            if why then F.Print(why) end
            if placed and placed > 0 then F.Print("Filled " .. placed .. (placed == 1 and " slot" or " slots") .. " - click Send.") end
        end)
        r.text = M:Label(r, "", "body", 11, color.text)
        r.text:SetPoint("LEFT", r, "LEFT", 2, 0)
        r.text:SetPoint("RIGHT", r.fill, "LEFT", -6, 0)
        r.text:SetJustifyH("LEFT")
        if r.text.SetWordWrap then r.text:SetWordWrap(false) end
        f.rows[i] = r
    end
    f:Hide()
    banner = f
    return f
end

--- Show (or hide) the FILL strip for what's asked of this character.
--- True when it shows.
function AM.RefreshBanner()
    local f = banner
    if not mailOpen or AM.bannerOwner or not on("alts.mailRequests") then
        if f then f:Hide() end
        return false
    end
    local A = altsOn()
    local plan = A and AM.RequestPlan() or {}
    if #plan == 0 then
        if f then f:Hide() end
        return false
    end
    f = bannerFrame()
    if not f then return false end
    local shown = math.min(#plan, BANNER_ROWS)
    for i, r in ipairs(f.rows) do
        local g = plan[i]
        if g and i <= shown then
            r.text:SetText(asksText(A, g))
            r.fill.fgKey = g.to
            -- SetEnabledState dims it in both skins (a plain SetEnabled
            -- doesn't look off in ForeverForge's).
            if r.fill.SetEnabledState then
                r.fill:SetEnabledState(g.some and true or false)
            elseif r.fill.SetEnabled then
                r.fill:SetEnabled(g.some and true or false)
            end
            r:Show()
        else
            r:Hide()
        end
    end
    f:SetHeight(24 + shown * ROW_H)
    f:Show()
    return true
end

local function hideBanner() if banner then banner:Hide() end end

--------------------------------------------------------- Minimap badge

-- Blizzard's mail icon only shows when THIS character has mail. With
-- alts.mailBadge on (off by default): a small dim letter by the minimap
-- while only your alts have mail, its hover listing them (plan OVER-13).
local badge

local function badgeFrame()
    if badge then return badge end
    local mm = _G.Minimap
    if not (mm and F.NewFrame) then return nil end
    local b = F.NewFrame("Button", nil, mm)
    b:SetSize(18, 18)
    b:SetPoint("BOTTOMLEFT", mm, "BOTTOMLEFT", 2, 2)
    b:SetFrameLevel((mm:GetFrameLevel() or 1) + 5)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture("Interface\\Icons\\INV_Letter_15")
    if b.icon.SetDesaturated then b.icon:SetDesaturated(true) end
    b:SetAlpha(0.7)
    b:SetScript("OnEnter", function(self)
        local tip = _G.GameTooltip
        if not tip then return end
        tip:SetOwner(self, "ANCHOR_LEFT")
        tip:SetText("Mail on your alts")
        for _, l in ipairs(AM:Lines({ max = 6 })) do
            if l.age and l.age ~= "" and tip.AddDoubleLine then
                tip:AddDoubleLine(l.name .. ": " .. l.text, l.age, 1, 1, 1, 0.6, 0.6, 0.6)
            else
                tip:AddLine(l.name .. ": " .. l.text, 1, 1, 1)
            end
        end
        tip:Show()
    end)
    b:SetScript("OnLeave", function() if _G.GameTooltip then _G.GameTooltip:Hide() end end)
    b:Hide()
    badge = b
    return b
end

--- Show the badge when only your alts have mail (alts.mailBadge). True
--- when it shows.
function AM.RefreshBadge()
    local want = opt("alts.mailBadge") == true and altsOn() ~= nil
    if want and call(_G.HasNewMail) then want = false end
    if want then want = #AM:Lines({ max = 1 }) > 0 end
    if not want then
        if badge then badge:Hide() end
        return false
    end
    local b = badgeFrame()
    if not b then return false end
    -- Above whatever else sits in the minimap's corner (a reskinned
    -- minimap moves Blizzard's mail holder there; it took the hover -
    -- Walord 10-17).
    local mm = _G.Minimap
    if mm then
        b:SetFrameStrata(mm:GetFrameStrata())
        b:SetFrameLevel((mm:GetFrameLevel() or 1) + 30)
    end
    b:Show()
    return true
end

local badgeQueued = false
local function badgeSoon()
    if badgeQueued then return end
    badgeQueued = true
    local function go()
        badgeQueued = false
        pcall(AM.RefreshBadge)
    end
    if C_Timer and C_Timer.After then C_Timer.After(1, go) else go() end
end

--------------------------------------------------------------- Wiring

local hooked = {}

local function hookSend()
    if hooked.send or type(_G.SendMail) ~= "function" or not hooksecurefunc then return end
    hooked.send = pcall(hooksecurefunc, "SendMail", function(recipient)
        local ok, err = pcall(AM.OnSendMail, recipient)
        if not ok and not AM.errored then
            AM.errored = true
            F.Errors.Caught("mail", err)
        end
    end) or nil
end

-- A take, return or delete (yours or a mail addon's, even right as the box
-- opens): the read still waiting goes first, while the letter is there to
-- be matched with a send to this character.
local TAKES = { "TakeInboxItem", "AutoLootMailItem", "TakeInboxMoney", "ReturnInboxItem", "DeleteInboxItem" }

local function hookTakes()
    if not hooksecurefunc then return end
    for _, name in ipairs(TAKES) do
        if not hooked[name] and type(_G[name]) == "function" then
            hooked[name] = pcall(hooksecurefunc, name, function()
                if mailOpen and readQueued then flushRead() end
            end) or nil
        end
    end
end

local function hookMinimap()
    if hooked.minimap or type(_G.MinimapMailFrameUpdate) ~= "function" or not hooksecurefunc then return end
    hooked.minimap = pcall(hooksecurefunc, "MinimapMailFrameUpdate", function() pcall(minimapLines) end) or nil
end

-- Alt names in our chat lines open Your characters.
local function openCharacters()
    local P = F.AltsPage
    if P and P.Open then pcall(P.Open, P) end
end

local function hookLinks()
    if hooked.links then return end
    local ER = _G.EventRegistry
    if not (ER and ER.RegisterCallback) then return end
    hooked.links = pcall(ER.RegisterCallback, ER, "SetItemRef", function(_, link)
        if type(link) == "string" and link:find("^addon:ForeverForge:alts") then openCharacters() end
    end, AM) or nil
end

-- The set-aside marks (GAP-26): the tooltips of marked slots, and the To:
-- box (the edges follow once typing pauses; the chat line waits until the
-- name is done and the box loses focus).
local function hookAside()
    local tip = _G.GameTooltip
    if tip and hooksecurefunc then
        if not hooked.asideMailTip and type(tip.SetSendMailItem) == "function" then
            hooked.asideMailTip = pcall(hooksecurefunc, tip, "SetSendMailItem",
                function(t, i) pcall(asideTip, t, "mail", i) end) or nil
        end
        if not hooked.asideTradeTip and type(tip.SetTradePlayerItem) == "function" then
            hooked.asideTradeTip = pcall(hooksecurefunc, tip, "SetTradePlayerItem",
                function(t, i) pcall(asideTip, t, "trade", i) end) or nil
        end
    end
    local box = _G.SendMailNameEditBox
    if not hooked.asideBox and box and box.HookScript then
        hooked.asideBox = true
        local due = false
        box:HookScript("OnTextChanged", function()
            if due or not mailOpen then return end
            due = true
            local function go()
                due = false
                pcall(AM.CheckAside, "mail", true)
            end
            if C_Timer and C_Timer.After then C_Timer.After(0.3, go) else go() end
        end)
        box:HookScript("OnEditFocusLost", function()
            if mailOpen then pcall(AM.CheckAside, "mail") end
        end)
    end
end

--- The SendMail, take, minimap, chat-link and set-aside hooks. Runs at
--- login (and the mail ones again as the mailbox opens); each goes in once.
function AM.InstallHooks()
    hookSend()
    hookTakes()
    hookMinimap()
    hookLinks()
    hookAside()
end

local loginDone = false
local function loginAlerts()
    if loginDone then return end
    if InCombatLockdown and InCombatLockdown() then
        AM.alertsAfterFight = true
        return
    end
    loginDone = true
    local A = alts()
    if A then pcall(pruneAlerts, A) end
    pcall(AM.LoginAlerts)
    local ok, lines = pcall(AM.RequestLoginLines)
    for _, l in ipairs((ok and type(lines) == "table") and lines or {}) do F.Print(l) end
end

local ev = CreateFrame("Frame")
AM.frame = ev
F.RegisterEvents(ev, "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "MAIL_SHOW",
    "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "MAIL_SEND_SUCCESS", "MAIL_FAILED", "PLAYER_CAMPING", "PLAYER_QUITING",
    "UPDATE_PENDING_MAIL", "BAG_UPDATE_DELAYED", "MAIL_SEND_INFO_UPDATE", "TRADE_SHOW", "TRADE_CLOSED",
    "TRADE_PLAYER_ITEM_CHANGED")
ev:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "PLAYER_LOGIN" then
        AM.InstallHooks()
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- The first one: a login (a /reload has said everything already).
        if AM.enteredWorld then return end
        AM.enteredWorld = true
        if C_Timer and C_Timer.After then C_Timer.After(3, function() pcall(AM.ReturnStrayAttachments) end) end
        if a2 == true then loginDone = true return end
        if C_Timer and C_Timer.After then C_Timer.After(LOGIN_DELAY, loginAlerts) else loginAlerts() end
        badgeSoon()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if AM.alertsAfterFight then
            AM.alertsAfterFight = nil
            if C_Timer and C_Timer.After then C_Timer.After(2, loginAlerts) else loginAlerts() end
        end
    elseif event == "MAIL_SHOW" then
        mailOpen = true
        hookSend()
        hookTakes()
        hookAside()
        wipe(asideWarned)
        pcall(AM.CheckAside, "mail")
        -- What your alts asked for: the FILL strip, or one chat line where
        -- the strip can't show.
        local function asks()
            local okB, shown = pcall(AM.RefreshBanner)
            if not (okB and shown) and not AM.bannerOwner then sayRequests() end
        end
        if C_Timer and C_Timer.After then C_Timer.After(0.5, asks) else asks() end
    elseif event == "MAIL_INBOX_UPDATE" then
        if mailOpen then queueRead() end
    elseif event == "MAIL_CLOSED" then
        -- A read still waiting goes now, while the box can still be read.
        if mailOpen and readQueued then
            readQueued = false
            pcall(AM.ReadInbox)
        end
        mailOpen = false
        hideBanner()
        badgeSoon()
        pcall(asideClear, "mail")
    elseif event == "MAIL_SEND_SUCCESS" then
        pcall(AM.OnSendSuccess)
        if banner and banner:IsShown() then pcall(AM.RefreshBanner) end
        pcall(AM.CheckAside, "mail", true)
    elseif event == "MAIL_SEND_INFO_UPDATE" then
        -- Still typing in To:: no chat line yet (focus lost says it).
        if mailOpen then
            local box = _G.SendMailNameEditBox
            local typing = box and box.HasFocus and box:HasFocus() and true or false
            pcall(AM.CheckAside, "mail", typing)
        end
    elseif event == "TRADE_SHOW" then
        tradeOpen = true
        wipe(asideWarned)
        pcall(AM.CheckAside, "trade")
    elseif event == "TRADE_PLAYER_ITEM_CHANGED" then
        pcall(AM.CheckAside, "trade")
    elseif event == "TRADE_CLOSED" then
        tradeOpen = false
        pcall(asideClear, "trade")
    elseif event == "BAG_UPDATE_DELAYED" then
        if mailOpen and banner and banner:IsShown() then pcall(AM.RefreshBanner) end
    elseif event == "UPDATE_PENDING_MAIL" then
        badgeSoon()
    elseif event == "MAIL_FAILED" then
        AM.OnSendFailed()
    elseif event == "PLAYER_CAMPING" or event == "PLAYER_QUITING" then
        remindAtLogout()
    end
end)

-- Does a change move the places index (your alts' mail, letters on their
-- way and auctions, and their roster rows)? Requests and purchases never
-- do; of your own parts only "rules" can (who you can mail): your bags,
-- quests or skills changing (every loot) leave it alone.
local function movesPlaces(key, section)
    if section == "requests" or section == "intents" then return false end
    if key ~= nil and section ~= nil and key == F.PlayerKey() then return section == "rules" end
    return true
end

F.Registry:On("FG_ALTS_CHANGED", function(key, section)
    if movesPlaces(key, section) then dirty() end
    if section == "requests" and mailOpen then pcall(AM.RefreshBanner) end
    if section == "mail" or section == "pending" or section == "linked" or section == "ah" then badgeSoon() end
end)
F.Registry:On("FG_ALT_SETTINGS_CHANGED", dirty)
F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
    if moduleKey == nil or (moduleKey == "core" and (path == nil or string.find(path, "^alts%."))) then
        dirty()
        badgeSoon()
        if mailOpen then pcall(AM.RefreshBanner) end
        if path == nil or path == "alts.asideWarn" or path == "alts.enabled" then
            if mailOpen then pcall(AM.CheckAside, "mail", true) else pcall(asideClear, "mail") end
            pcall(AM.CheckAside, "trade", true)
        end
    end
end)
F.Registry:On("FG_ALT_FORGOTTEN", function(key)
    for _, kind in ipairs({ "mail", "ah" }) do
        local t = alertsDB(kind)
        if t then t[key] = nil end
    end
    dirty()
end)
F.Registry:On("FG_ALT_RENAMED", function(old, new)
    for _, kind in ipairs({ "mail", "ah" }) do
        local t = alertsDB(kind)
        if t and t[old] ~= nil then
            if t[new] == nil then t[new] = t[old] end
            t[old] = nil
        end
    end
    dirty()
end)
