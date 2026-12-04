--[[---------------------------------------------------------------------------
    ForeverForge - UI/AltsFind.lua

    The Characters window (alt-aware 2.0, plan SRCH-02/03/05, GAP-07/11/21):
    F.AltsFind. One read-only place to look across your characters - only
    the included characters of the faction you're playing (Core » Your
    characters), this character always apart from them:

      ROSTER        every character at a glance: gold, free bag space,
                    guild, hearth, what waits for it (WAITING: rested,
                    mail, asks, items set aside, full bags, worn gear),
                    played time, its roles as chips ("Disenchanter"), the
                    focus alt (FOCUS on a row, the picker on top), and MORE:
                    its roles (Main, Bank alt, Disenchanter, Crafter), "Copy
                    its ignore list" and "Invite to your guild" for a linked
                    account's character your guild can take. The ones not
                    seen lately are folded away, and how much alt data is
                    saved is said at the end (plan SRCH-01/04, GAP-08/09/
                    11/28/36/38, WORLD-13). On top, the THIS CHARACTER
                    strip: what isn't read yet on the character you're
                    playing, with UPDATE PROFESSIONS (Core/AltCheck.lua).
      FIND          type any item name (the core's item search, every item
                    in the game) and see who has it - you first, then each
                    alt with where (bags, bank, keyring, worn, mail, auction
                    house) and how old that count is. Part of a name finds
                    every item your characters hold that has it. Recipes
                    too: who knows one (Training's saved recipe lists).
                    REMIND ME on an alt's row asks it to mail it to you
                    (F.Alts:AddRequest - its mailbox says so next time). A
                    recipe also says who could learn it.
      CHARACTER     pick an alt and look through it: what it wears, its
                    bags, keyring, bank, mailbox and auctions as item grids
                    from the saved counts, each with when it was read,
                    grouped by kind; places never read or empty are left
                    out. Nothing in it can be clicked into doing something
                    but the small + on an item: REMIND ME.
      WHICH ALT?    drop or search an item: can each character use it, is it
                    an upgrade (within the alt's level window), who knows a
                    recipe that makes it (or already knows the recipe), how
                    many it has, and how old its gear read is. Best fit
                    first.
      FOR YOU       what you asked your alts to mail you, still open, with
                    CANCEL (plan MAIL-07, alts.waitingOn; a login line too
                    when alts.waitingLogin is on - off by default); then
                    gear your alts hold (bags, bank, mail) that would be an
                    upgrade for the character you're playing, by alt and
                    place with when it was read; ASK TO MAIL (plan GEAR-05).
      PROFESSIONS   which professions your characters have, their levels,
                    which nobody has, and the time played on each.

    Each part is its own core setting (Core » Your characters » Characters
    window), on by default, so any can be switched off for launch; all of
    them follow "Alt-aware features".

    Played time (GAP-11): Core/AltCapture.lua asks once, quietly, after
    login (alts.played); a /played you type is kept too, so ROSTER and
    PROFESSIONS can show it with its age.

    For other modules:
        F.AltsFind:Open(tab, arg)    tab "find" (arg: text, item ID or link),
                                     "view" (arg: a character key or full
                                     name), "item" (arg: item), "profs"
        F.AltsFind:Search(text, opts) -> { items, recipes, more, loading,
                                     searched, oldest, oldestKey }
        F.AltsFind:Holdings(item)    one item across your characters
        F.AltsFind:Elsewhere(text)   your alts holding items by that name
        F.AltsFind:MissLine(text)    "Not here - Brandy Mae 3 (bank, 2d)"
                                     for a bag search that found nothing
                                     (GAP-21; alts.findInBags)
        F.AltsFind:Locations(key)    an alt's places as item lists + ages
        F.AltsFind:Verdicts(item)    "Which alt is this good for?" rows
        F.AltsFind:Coverage()        professions across your characters
        F.AltsFind:Played(key)       total, this level, when it was read

    Slash: /forge find <text>, /forge make <item>, /forge alts
    find|view|item|profs|roster|foryou|size [...].

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local M, W = F.Media, F.Widgets
local unpackColor = M.unpackColor

local AF = {}
F.AltsFind = AF

-- The settings each part follows (core, account-wide; registered by
-- UI/AltsPage.lua). The tab keys are the parts' keys.
AF.SETTINGS = {
    roster = "alts.rosterTab", find = "alts.find", view = "alts.viewer", item = "alts.itemDrawer",
    foryou = "alts.forYou", profs = "alts.profCoverage", played = "alts.played", bags = "alts.findInBags",
    waiting = "alts.waitingOn", waitingLogin = "alts.waitingLogin",
}
-- Settings that are off unless turned on (the rest default to on).
AF.OFF_BY_DEFAULT = { played = true, waitingLogin = true }
AF.TABS = { { "roster", "ROSTER" }, { "find", "FIND" }, { "view", "CHARACTER" }, { "item", "WHICH ALT?" },
    { "foryou", "FOR YOU" }, { "profs", "PROFESSIONS" } }

local WIDTH, HEIGHT = 640, 560
local MIN_W, MIN_H = 500, 400
local PAD = 10
local TABS_H = 28
local LINE_H = 22
local HEAD_H = 26
local CAPTION_H = 20
local NOTE_H = 20
local GAP_H = 8
local SLOT, SLOT_GAP = 32, 4
local MIN_CHARS = 2              -- letters before FIND looks
local MAX_ITEMS = 40             -- item groups FIND shows
local MAX_ROWS = 25              -- characters under one item (plan 2.7)
local MAX_RECIPES = 25
local MAIL_LIFE = 30 * 86400     -- a letter's longest stay
local AH_LISTING_FOR = 48 * 3600 -- a listing with no end time, after its read
local HOUR = 3600
local DOT = " \194\183 "
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

-------------------------------------------------------------------- Helpers

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
end

local function now() return (F.Now and F.Now()) or (time and time()) or 0 end

local function store() return F.Config and F.Config.GetStore and F.Config:GetStore("core") end

local function opt(path, fallback)
    local s = store()
    if not s then return fallback end
    local v = s:Get(path, fallback)
    if v == nil then return fallback end
    return v
end

--- The core's alt layer while "Alt-aware features" is on, else nil (an
--- older core has none).
local function alts()
    local a = F.Alts
    if not (a and a.List and a.Get and a.Who and a.Enabled) then return nil end
    local ok, on = pcall(a.Enabled, a)
    if not ok or not on then return nil end
    return a
end

--- Is a part of the window on? part: "find", "view", "item", "profs",
--- "played", "bags" (nil: the master switch alone).
function AF:On(part)
    if not alts() then return false end
    local path = part and self.SETTINGS[part]
    if not path then return true end
    if self.OFF_BY_DEFAULT[part] then return opt(path, false) == true end
    return opt(path, true) ~= false
end

local function hex(c)
    return string.format("%02x%02x%02x", math.floor((c[1] or c.r or 1) * 255 + 0.5),
        math.floor((c[2] or c.g or 1) * 255 + 0.5), math.floor((c[3] or c.b or 1) * 255 + 0.5))
end

local function colored(c, text) return "|cff" .. hex(c) .. tostring(text) .. "|r" end

local function className(class)
    if type(class) ~= "string" or class == "" then return nil end
    local t = _G.LOCALIZED_CLASS_NAMES_MALE
    if type(t) == "table" and type(t[class]) == "string" then return t[class] end
    return class:sub(1, 1) .. class:sub(2):lower()
end

--- "Paladin 24", "Paladin", "level 24" or "".
local function classLevel(class, level)
    local c, l = className(class), tonumber(level)
    if c and l then return c .. " " .. l end
    if c then return c end
    if l then return "level " .. l end
    return ""
end

local function itemIDOf(item)
    local AS = F.AltStore
    if AS and AS.ItemID then return AS.ItemID(item) end
    if type(item) == "number" then return item end
    if type(item) == "table" then return itemIDOf(item.link or item.itemID or item.id) end
    if type(item) == "string" then return tonumber(item:match("item:(%-?%d+)")) or tonumber(item) end
    return nil
end

local function unpackCounts(s)
    local AS = F.AltStore
    if AS and AS.UnpackCounts then return AS.UnpackCounts(s) end
    local out = {}
    for id, n in string.gmatch(s or "", "(%d+):(%d+)") do
        id, n = tonumber(id), tonumber(n)
        if id and n and n > 0 then out[id] = n end
    end
    return out
end

local function norm(text)
    if type(text) ~= "string" then return "" end
    return (text:lower():gsub("^%s*%[", ""):gsub("%]%s*$", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

------------------------------------------------------------- Item names

local names = {}         -- id -> name (the item index, else the game's cache)
local asked = {}         -- id -> true: a load was asked for
local waiting = false    -- something on screen waits for an item to load
local pending = {}       -- id -> true: the screen drawn last waits for this item
local failed = {}        -- id -> true: the server said it has no such item
local anyWait = false    -- the screen waits on something with no item ID (gear compare)
local WAIT_ANY = 6
local waitAny = WAIT_ANY -- redraws left for such a wait

--- The screen waits for item `id` to load (a redraw when it does); nil:
--- for something it can't name (any item loading may be it).
local function waitFor(id)
    waiting = true
    if id then pending[id] = true else anyWait = true end
end

local function itemInfo(item)
    local get = F.API and F.API.GetItemInfo
    if not get then return nil end
    if type(item) == "number" and failed[item] then return nil end
    local ok, name, link, quality, _, minLevel, _, _, _, equipLoc, icon, _, classID = pcall(get, item)
    if ok and name then return name, link, quality, equipLoc, icon, classID, minLevel end
    return nil
end

local function warm(id)
    if not id or asked[id] then return end
    asked[id] = true
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
end

--- The item's name, or nil while the game still loads it.
local function nameOf(id)
    if not id then return nil end
    local n = names[id]
    if n then return n end
    local IX = F.ItemIndex
    n = IX and IX.Name and call(IX.Name, IX, id)
    if type(n) ~= "string" or n == "" then
        n = itemInfo(id)
        if not n then
            if not failed[id] then
                warm(id)
                waitFor(id)
            end
            return nil
        end
    end
    names[id] = n
    return n
end

local function qualityOf(id)
    local IX = F.ItemIndex
    if IX and IX.Has and call(IX.Has, IX, id) then
        local q = call(IX.Quality, IX, id)
        if type(q) == "number" then return q end
    end
    local _, _, q = itemInfo(id)
    return type(q) == "number" and q or 1
end

local function iconOf(id)
    local get = C_Item and C_Item.GetItemIconByID
    local icon = get and call(get, id)
    if icon then return icon end
    local _, _, _, _, ic = itemInfo(id)
    return ic or QUESTION
end

local function qualityColor(q) return (M.quality and M.quality[q or 1]) or M.color.text end

------------------------------------------------- Places (mail, auctions)

--- A character's mailbox as last read: { [id] = n } (what can still be
--- there), the read stamp, and the saved section.
local function mailOf(v)
    local m = type(v) == "table" and type(v.mail) == "table" and v.mail or nil
    local at = type(v) == "table" and type(v.at) == "table" and tonumber(v.at.mail) or nil
    if not (m and at and type(m.items) == "string") then return {}, at, m end
    local t = now()
    if t - at >= MAIL_LIFE then return {}, at, m end
    local out = {}
    for id, n in pairs(unpackCounts(m.items)) do
        local last = type(m.till) == "table" and tonumber(m.till[id])
        if not last or last > t then out[id] = n end
    end
    return out, at, m
end

-- Each listing of an "ah" section (Auction's saved list): fn(id, q, ends).
local function eachListing(sec, fn)
    if type(sec) ~= "table" then return end
    local list = type(sec.listings) == "table" and sec.listings or sec
    for _, l in pairs(list) do
        if type(l) == "table" then
            local s = l.s or l.itemString or l.link
            local id = tonumber(l.id or l.itemID) or itemIDOf(s)
            local q = math.max(1, tonumber(l.q or l.qty or l.quantity) or 1)
            if id then fn(id, q, tonumber(l.exp or l.ends)) end
        end
    end
end

--- A character's auctions still running: { [id] = n } and the read stamp.
local function auctionsOf(v)
    local out = {}
    local at = type(v) == "table" and type(v.at) == "table" and tonumber(v.at.ah) or nil
    if type(v) ~= "table" then return out, at end
    local t = now()
    eachListing(v.ah, function(id, q, ends)
        local live
        if ends then live = ends > t else live = at ~= nil and t - at < AH_LISTING_FOR end
        if live then out[id] = (out[id] or 0) + q end
    end)
    return out, at
end

------------------------------------------------------------ The roster

--- You and the included characters of your faction (this account and
--- your linked ones), you first.
local function scopeRows(a)
    a = a or alts()
    if not a then return {} end
    local ok, rows = pcall(a.List, a, { includeMe = true })
    return (ok and type(rows) == "table") and rows or {}
end

--- Your alts in scope (not you).
local function altRows(a)
    local out = {}
    for _, row in ipairs(scopeRows(a)) do
        if not row.isMe then out[#out + 1] = row end
    end
    return out
end

--- A character's name: "Brandy Mae (Bank)" in its class color.
local function nameText(a, keyOrRow, plain)
    local ok, n = pcall(a.Name, a, keyOrRow, plain and { plain = true } or nil)
    if ok and type(n) == "string" then return n end
    return type(keyOrRow) == "table" and (keyOrRow.display or keyOrRow.name) or tostring(keyOrRow)
end

--- What the viewer and /forge alts view say for a left-out character.
local function leftOutLine(name)
    return name .. " is left out - include it in Core \194\187 Your characters to look through it."
end

--- "6d" (red when stale), or "" for a missing stamp.
local function ago(a, t, long)
    if type(t) ~= "number" then return "" end
    local text = a:Ago(t, not long)
    if a.AgeColor then
        local _, _, _, h = a:AgeColor(t)
        if h then text = h .. text .. "|r" end
    end
    return text
end

local function ageText(a, key, src, long)
    if not a.AgeText then return "" end
    local ok, t = pcall(a.AgeText, a, key, src, { long = long, color = true })
    return ok and type(t) == "string" and t or ""
end

------------------------------------------------------------ REMIND ME

--- Can `key` be asked to mail you things (plan MAIL-07)? Not a linked
--- account's character (it never sees this account's requests).
local function canAsk(a, key)
    if not (a and a.AddRequest and key) or key == a:Me() then return false end
    local v = a:Get(key)
    if type(v) ~= "table" or v.account then return false end
    -- It must be able to mail you (same faction and realm, no ruleset).
    if a.CanReach then
        local ok, reach = pcall(a.CanReach, a, key, a:Me())
        if ok and reach == false then return false end
    end
    return true
end
AF.CanAsk = function(key) return canAsk(alts(), key) end

--- canAsk, and the item itself can be mailed: not bind on pickup or a
--- quest item. Only a sure yes (item info not loaded yet: no).
local function canAskItem(a, key, id)
    if not (canAsk(a, key) and id) then return false end
    if not a.CanReach then return false end
    local ok, reach = pcall(a.CanReach, a, key, a:Me(), id)
    return ok and reach == true
end
AF.CanAskItem = function(key, id) return canAskItem(alts(), key, id) end

--- REMIND ME / ASK TO MAIL: `key` is asked to mail you `n` of item `id`
--- (its mailbox says so next time it plays). Says what happened.
function AF:Ask(key, id, n, source)
    local a = alts()
    if not canAsk(a, key) or not id then return false end
    n = math.max(1, math.floor(tonumber(n) or 1))
    local ok, done = pcall(a.AddRequest, a, { from = key, items = { [id] = n }, source = source or "find" })
    done = ok and done == true
    if F.Print then
        if done then
            F.Print(nameText(a, key) .. " will be reminded to mail you " .. n .. " " .. (nameOf(id) or ("item " .. id))
                .. " at its mailbox.")
        else
            F.Print("Couldn't ask " .. nameText(a, key, true) .. " for that.")
        end
    end
    return done
end

------------------------------------------------------------ Held items

-- Every item ID any character in scope holds anywhere, for FIND's name
-- search. Rebuilt after a change (FG_ALTS_CHANGED), never per keystroke.
local held
local heldDirty = true

local function heldIndex(a)
    if held and not heldDirty then return held end
    held = {}
    local function add(t)
        if type(t) ~= "table" then return end
        for id, n in pairs(t) do
            if type(id) == "number" and (tonumber(n) or 0) > 0 then held[id] = true end
        end
    end
    for _, row in ipairs(scopeRows(a)) do
        local v = a:Get(row.key)
        if type(v) == "table" then
            add(v.bags)
            add(v.bank)
            add(v.keys)
            for _, s in pairs(type(v.equip) == "table" and v.equip or {}) do
                local id = itemIDOf(s)
                if id then held[id] = true end
            end
            add((mailOf(v)))
            add((auctionsOf(v)))
        end
    end
    heldDirty = false
    return held
end

------------------------------------------------------------ Holdings

--- One item across your characters:
--- { id, name, quality, you = place row, alts = { place row, ... } (most
---   first), youTotal, altTotal, total, hidden (on characters left out or
---   the other faction), oldest, oldestKey }
--- place row: { key, isMe, name, display, bags, bank, keys, equip, mail,
---   sent, sentAt, ah, ahEnded, total, ages = { seen, bags, bank, equip,
---   mail, ah }, partial, account, countsOnly, mailable, reason }
function AF:Holdings(item)
    local a = alts()
    local id = itemIDOf(item)
    local g = { id = id, name = id and nameOf(id), quality = id and qualityOf(id) or 1, alts = {},
        youTotal = 0, altTotal = 0, total = 0, hidden = 0 }
    if not (a and id) then return g end
    local okW, w = pcall(a.Who, a, id)
    if not okW or type(w) ~= "table" then w = { you = {}, alts = {}, hiddenTotal = 0 } end
    local me = a:Me()

    -- You: live counts, plus your own mailbox and auctions as last read.
    local wy = type(w.you) == "table" and w.you or {}
    local y = { key = me, isMe = true, bags = wy.bags or 0, bank = wy.bank or 0, keys = wy.keys or 0,
        equip = wy.equip or 0, mail = 0, sent = 0, ah = 0, ahEnded = 0, ages = {} }
    local mv = a:Get(me)
    if mv then
        local mail, mailAt = mailOf(mv)
        y.mail, y.ages.mail = mail[id] or 0, mailAt
        local ah, ahAt = auctionsOf(mv)
        y.ah, y.ages.ah = ah[id] or 0, ahAt
        y.ages.bank = mv.bankStamp
    end
    y.total = y.bags + y.bank + y.keys + y.equip + y.mail + y.ah
    g.you, g.youTotal = y, y.total

    -- Your alts: Who's counts, plus Core/Mail.lua's mail and auctions.
    local byKey = {}
    for _, e in ipairs(type(w.alts) == "table" and w.alts or {}) do
        local ages = type(e.ages) == "table" and e.ages or {}
        local r = { key = e.key, name = e.name, display = e.display, bags = e.bags or 0, bank = e.bank or 0,
            keys = e.keys or 0, equip = e.equip or 0, mail = 0, sent = 0, ah = 0, ahEnded = 0,
            ages = { seen = ages.seen, bags = ages.bags, bank = ages.bank, equip = ages.equip },
            account = e.account, countsOnly = e.countsOnly, mailable = e.mailable, reason = e.reason }
        byKey[e.key] = r
        g.alts[#g.alts + 1] = r
    end
    local AM = F.AltMail
    local places = AM and AM.Places and call(AM.Places, AM, id)
    if type(places) == "table" then
        for key, p in pairs(places) do
            local r = byKey[key]
            local row = type(p) == "table" and p.row
            if not r and type(row) == "table" then
                -- Only in its mailbox or at the auction house.
                r = { key = key, name = row.name, display = row.display, bags = 0, bank = 0, keys = 0, equip = 0,
                    mail = 0, sent = 0, ah = 0, ahEnded = 0, ages = { seen = row.seen }, account = row.account,
                    countsOnly = row.countsOnly, mailable = row.mailable, reason = row.reason }
                byKey[key] = r
                g.alts[#g.alts + 1] = r
            end
            if r and type(p) == "table" then
                r.mail, r.ages.mail, r.partial = tonumber(p.mail) or 0, p.mailAt, p.partial
                r.sent, r.sentAt = tonumber(p.sent) or 0, p.sentAt
                r.ah, r.ages.ah, r.ahEnded = tonumber(p.ah) or 0, p.ahAt, tonumber(p.ahEnded) or 0
            end
        end
    end
    local kept = {}
    for _, r in ipairs(g.alts) do
        r.total = r.bags + r.bank + r.keys + r.equip + r.mail + r.ah
        if r.total > 0 or r.sent > 0 or r.ahEnded > 0 then
            kept[#kept + 1] = r
            g.altTotal = g.altTotal + r.total
            -- The oldest read behind a count shown.
            local function older(t)
                if type(t) == "number" and (not g.oldest or t < g.oldest) then g.oldest, g.oldestKey = t, r.key end
            end
            if r.bags + r.keys > 0 then older(r.ages.bags or r.ages.seen) end
            if r.bank > 0 then older(r.ages.bank) end
            if r.equip > 0 then older(r.ages.equip) end
            if r.mail > 0 then older(r.ages.mail) end
            if r.ah > 0 then older(r.ages.ah) end
        end
    end
    table.sort(kept, function(p, q)
        if p.total ~= q.total then return p.total > q.total end
        return tostring(p.name) < tostring(q.name)
    end)
    g.alts = kept
    g.hidden = tonumber(w.hiddenTotal) or 0
    g.total = g.youTotal + g.altTotal
    return g
end

------------------------------------------------------------- Recipes

local learnedCache = {}

--- "id,id,..." -> { [id] = true }, once per string.
local function learnedSet(s)
    if type(s) ~= "string" then return nil end
    local hit = learnedCache[s]
    if hit then return hit end
    local set = {}
    for id in string.gmatch(s, "%d+") do set[tonumber(id)] = true end
    learnedCache[s] = set
    return set
end

local function trainingDB()
    return type(ForeverForgeTrainingDB) == "table" and ForeverForgeTrainingDB or nil
end

--- A profession's own line (Forever gives each a second, child line).
local function baseLine(line, name)
    local PM = F.ProfMats
    local l = tonumber(line)
    if l and PM and PM.Line then l = call(PM.Line, PM, l) or l end
    local known = PM and type(PM.NAMES) == "table" and l and PM.NAMES[l]
    if not known and type(name) == "string" and PM and type(PM.NAMES) == "table" then
        for id, n in pairs(PM.NAMES) do
            if n == name then return id end
        end
    end
    return l
end

local function profName(line, fallback)
    local PM = F.ProfMats
    local n = PM and PM.Name and call(PM.Name, PM, line)
    if not n and PM and type(PM.NAMES) == "table" then n = PM.NAMES[line] end
    return n or fallback or ("Skill " .. tostring(line))
end

local function isGathering(line)
    local PM = F.ProfMats
    if PM and type(PM.GATHERING) == "table" then return PM.GATHERING[line] == true end
    return line == 182 or line == 356 or line == 393
end

--- A character's professions by their own line: { [line] = { s, m, at, n } }.
local function profsOf(a, key)
    local out = {}
    for _, p in ipairs(call(a.Profs, a, key) or {}) do
        local line = baseLine(p.skillLine, p.n)
        if line and not out[line] then out[line] = { s = p.s, m = p.m, at = p.at, n = p.n } end
    end
    return out
end

--- The recipes of one profession `key` knows, as last read (its "recipes"
--- section in core, else Training's own list): set, read stamp; nil when
--- that list was never read.
local function knownRecipes(a, key, line)
    local best
    local v = a:Get(key)
    local sec = type(v) == "table" and type(v.recipes) == "table" and v.recipes or nil
    for l, p in pairs(sec or {}) do
        if type(p) == "table" and type(p.learned) == "string" and baseLine(l, p.n) == line then
            best = p
            break
        end
    end
    local T = trainingDB()
    local c = T and type(T.chars) == "table" and T.chars[key]
    if type(c) == "table" and type(c.profs) == "table" then
        for l, p in pairs(c.profs) do
            if type(p) == "table" and type(p.learned) == "string" and baseLine(l, p.n) == line
                and (not best or (tonumber(p.at) or 0) > (tonumber(best.at) or 0)) then
                best = p
            end
        end
    end
    if not best then return nil end
    return learnedSet(best.learned), tonumber(best.at)
end

--- Who knows a recipe: { known = { { key, row, at, s } }, notRead = { {
--- key, row, s } } (has the profession, recipes never read), any = true
--- when some list was read }.
function AF:WhoKnows(recipeID, line)
    local a = alts()
    local out = { known = {}, notRead = {} }
    if not a then return out end
    for _, row in ipairs(scopeRows(a)) do
        local p = profsOf(a, row.key)[line]
        local set, at = knownRecipes(a, row.key, line)
        if set then
            out.any = true
            if set[recipeID] then out.known[#out.known + 1] = { key = row.key, row = row, at = at, s = p and p.s } end
        elseif p then
            out.notRead[#out.notRead + 1] = { key = row.key, row = row, s = p.s }
        end
    end
    return out
end

-- What Training's recipes make: { [item ID] = true }, built from its
-- catalog at most once a minute (or when the catalog is a new table, or
-- after FG_ALTS_CHANGED), so an item tooltip never walks the catalog.
local makes, makesCat, makesAt
local makesDirty = true

--- Does any recipe Training saved make this item? A cheap lookup for
--- tooltips (AF:Recipes does the full work).
function AF:Makes(itemID)
    itemID = tonumber(itemID)
    local T = trainingDB()
    local cat = T and T.recipes2
    if not itemID or type(cat) ~= "table" then return false end
    local t = type(GetTime) == "function" and GetTime() or 0
    if makesDirty or not makes or makesCat ~= cat or not makesAt or t - makesAt > 60 then
        makes = {}
        for _, e in pairs(cat) do
            local out = type(e) == "table" and tonumber(e.out)
            if out then makes[out] = true end
        end
        makesCat, makesAt, makesDirty = cat, t, false
    end
    return makes[itemID] == true
end

--- Recipes by name (q, lower case) or by what they make (itemID), from
--- the recipes Training saved: { { id, name, line, prof, out, who } }, and
--- how many more there were. "none" when Training has saved nothing.
function AF:Recipes(q, itemID)
    local out = {}
    local T = trainingDB()
    local cat = T and T.recipes2
    if type(cat) ~= "table" then return out, 0, "none" end
    for rid, e in pairs(cat) do
        if type(e) == "table" and type(rid) == "number" then
            local match = (itemID and tonumber(e.out) == itemID)
                or (not itemID and q and q ~= "" and type(e.n) == "string" and e.n:lower():find(q, 1, true))
            if match then
                local line = baseLine(e.line)
                out[#out + 1] = { id = rid, name = e.n or ("Recipe " .. rid), line = line, prof = profName(line),
                    out = tonumber(e.out) }
            end
        end
    end
    -- Recipes one of your characters knows come first, then by how well
    -- the name matches: "bag" must not lose Woolen Bag to 25 other bags
    -- in A-Z order (Walord, 10-12). Who knows what is looked up for the
    -- first few hundred matches only; a very short search ranks by name.
    local whoFor = #out <= 300
    for _, r in ipairs(out) do
        if whoFor then
            r.who = self:WhoKnows(r.id, r.line)
            r.rKnown = (r.who and r.who.known and #r.who.known > 0) and 0 or 1
        else
            r.rKnown = 1
        end
        local n = tostring(r.name):lower()
        if not q or q == "" then r.rText = 3
        elseif n == q then r.rText = 0
        elseif n:sub(1, #q) == q then r.rText = 1
        elseif n:find("[%s%-]" .. q:gsub("%p", "%%%0")) then r.rText = 2
        else r.rText = 3 end
    end
    table.sort(out, function(x, y)
        if x.rKnown ~= y.rKnown then return x.rKnown < y.rKnown end
        if x.rText ~= y.rText then return x.rText < y.rText end
        if x.name ~= y.name then return tostring(x.name) < tostring(y.name) end
        return x.id < y.id
    end)
    local more = 0
    if #out > MAX_RECIPES then
        more = #out - MAX_RECIPES
        for i = #out, MAX_RECIPES + 1, -1 do out[i] = nil end
    end
    for _, r in ipairs(out) do
        if not r.who then r.who = self:WhoKnows(r.id, r.line) end
        r.rKnown, r.rText = nil, nil
    end
    return out, more
end

--- Who could learn a recipe (by its spell ID) from the recipe items that
--- teach it: { { key, skill, need, state, isMe }, ... } - F.Alts:LearnersFor
--- on each (you too), best first, each character once.
function AF:CouldLearn(recipeID)
    local a = alts()
    local IX = F.ItemIndex
    local out = {}
    if not (a and a.LearnersFor and IX and IX.Teaching and recipeID) then return out end
    local items = call(IX.Teaching, IX, recipeID)
    local seen = {}
    for _, id in ipairs(type(items) == "table" and items or {}) do
        local list = call(a.LearnersFor, a, id, { includeMe = true, reach = false })
        for _, e in ipairs(type(list) == "table" and list or {}) do
            if not seen[e.key] then
                seen[e.key] = true
                out[#out + 1] = e
            end
        end
    end
    return out
end

------------------------------------------------------------- Search

--- FIND. text: part of an item or recipe name; opts.item: one item (its
--- ID) instead. Returns { items = { Holdings... }, recipes, more (items
--- not shown), recipesMore, loading (names still loading), searched
--- (characters), oldest, oldestKey, short (too few letters) }.
function AF:Search(text, opts)
    opts = opts or {}
    local out = { items = {}, recipes = {}, more = 0, recipesMore = 0, loading = 0, searched = 0 }
    local a = alts()
    if not a then return out end
    out.searched = #scopeRows(a)
    local ids = {}
    local item = itemIDOf(opts.item)
    local q = norm(text)
    if item then
        ids[1] = item
    else
        if #q < MIN_CHARS then
            out.short = true
            return out
        end
        for id in pairs(heldIndex(a)) do
            local n = nameOf(id)
            if not n then
                out.loading = out.loading + 1
            elseif n:lower():find(q, 1, true) then
                ids[#ids + 1] = id
            end
        end
        table.sort(ids, function(x, y)
            local nx, ny = names[x] or "", names[y] or ""
            if nx ~= ny then return nx < ny end
            return x < y
        end)
    end
    local max = opts.max or MAX_ITEMS
    for i, id in ipairs(ids) do
        if #out.items >= max then
            out.more = #ids - i + 1
            break
        end
        local g = self:Holdings(id)
        if g.total > 0 or g.hidden > 0 or item then
            out.items[#out.items + 1] = g
            if g.oldest and (not out.oldest or g.oldest < out.oldest) then out.oldest, out.oldestKey = g.oldest, g.oldestKey end
        end
    end
    if opts.recipes ~= false then
        out.recipes, out.recipesMore = self:Recipes(not item and q or nil, item)
    end
    return out
end

--- Your alts holding items whose name has `text` (a bag search that
--- found nothing here): { { key, name, n, where, at }, ... } most first.
--- where: the place with the most ("bags", "bank", "keyring", "worn",
--- "mail", "AH"); at: that place's read stamp. Empty while alts.findInBags
--- (or the master switch) is off.
function AF:Elsewhere(text)
    local out = {}
    if not self:On("bags") then return out end
    local a = alts()
    local res = self:Search(text, { recipes = false, max = 200 })
    local byKey = {}
    for _, g in ipairs(res.items) do
        for _, r in ipairs(g.alts) do
            if r.total > 0 then
                local e = byKey[r.key]
                if not e then
                    e = { key = r.key, name = nameText(a, r.key, true), n = 0, by = {} }
                    byKey[r.key] = e
                    out[#out + 1] = e
                end
                e.n = e.n + r.total
                local function add(where, n, at)
                    if n > 0 then
                        local b = e.by[where] or { n = 0 }
                        b.n, b.at = b.n + n, at or b.at
                        e.by[where] = b
                    end
                end
                add("bags", r.bags, r.ages.bags or r.ages.seen)
                add("keyring", r.keys, r.ages.bags or r.ages.seen)
                add("bank", r.bank, r.ages.bank)
                add("worn", r.equip, r.ages.equip)
                add("mail", r.mail, r.ages.mail)
                add("AH", r.ah, r.ages.ah)
            end
        end
    end
    for _, e in ipairs(out) do
        local best
        for where, b in pairs(e.by) do
            if not best or b.n > best.n or (b.n == best.n and where < best.where) then
                best = { where = where, n = b.n, at = b.at }
            end
        end
        e.where, e.at, e.by = best and best.where, best and best.at, nil
    end
    table.sort(out, function(x, y)
        if x.n ~= y.n then return x.n > y.n end
        return x.name < y.name
    end)
    return out
end

--- One line for a bag search that found nothing here: "Not here -
--- Brandy Mae 3 (bank, 2d) · Walord Bank 20 (bags, 5d)" (at most `max`,
--- 3, then "+N more"), or nil when no alt has one either.
function AF:MissLine(text, max)
    local list = self:Elsewhere(text)
    if #list == 0 then return nil end
    local a = alts()
    max = max or 3
    local parts = {}
    for i, e in ipairs(list) do
        if i > max then
            parts[#parts + 1] = "+" .. (#list - max) .. " more"
            break
        end
        local age = e.at and ago(a, e.at) or ""
        parts[#parts + 1] = nameText(a, e.key) .. " " .. e.n .. " (" .. e.where .. (age ~= "" and (", " .. age) or "") .. ")"
    end
    return "Not here - " .. table.concat(parts, DOT)
end

---------------------------------------------------------- Alt viewer

-- The places the viewer shows, in order, with the age source of each.
local PLACES = {
    { where = "equip", title = "WORN", src = "equip" },
    { where = "bags", title = "BAGS", src = "bags" },
    { where = "keys", title = "KEYRING", src = "keys" },
    { where = "bank", title = "BANK", src = "bank" },
    { where = "mail", title = "MAIL", src = "mail" },
    { where = "ah", title = "AUCTIONS", src = "ah" },
}

local function sortItems(list)
    table.sort(list, function(x, y)
        if x.slot and y.slot then return x.slot < y.slot end
        local qx, qy = qualityOf(x.id), qualityOf(y.id)
        if qx ~= qy then return qx > qy end
        local nx, ny = nameOf(x.id) or "", nameOf(y.id) or ""
        if nx ~= ny then return nx < ny end
        return x.id < y.id
    end)
    return list
end

--- An alt's places as item lists: { { where, title, items = { { id, n,
--- link, slot } }, count, secs, state, age (long, colored), short, never
--- (never read: age says how to fill it) }, ... }. Keyring, mail and
--- auctions only when there's something to say.
function AF:Locations(key)
    local out = {}
    local a = alts()
    local v = a and a:Get(key)
    if type(v) ~= "table" then return out end
    for _, P in ipairs(PLACES) do
        local items = {}
        if P.where == "equip" then
            for slot, s in pairs(type(v.equip) == "table" and v.equip or {}) do
                local id = itemIDOf(s)
                if id then items[#items + 1] = { id = id, n = 1, link = type(s) == "string" and s or nil, slot = tonumber(slot) } end
            end
        else
            local t
            if P.where == "mail" then t = mailOf(v)
            elseif P.where == "ah" then t = auctionsOf(v)
            else t = type(v[P.where]) == "table" and v[P.where] or {} end
            for id, n in pairs(t) do
                if type(id) == "number" and (tonumber(n) or 0) > 0 then items[#items + 1] = { id = id, n = tonumber(n) } end
            end
        end
        local secs, state = nil, "never"
        if a.Age then
            local ok, s1, s2 = pcall(a.Age, a, key, P.src)
            if ok then secs, state = s1, s2 end
        end
        -- A linked-account character's place that was never read (its counts
        -- came over, not the place): unknown, never "Empty."
        local never = state == "never" or (state == "counts" and secs == nil)
        local loc = { where = P.where, title = P.title, items = sortItems(items), secs = secs, state = state,
            age = ageText(a, key, P.src, true), short = ageText(a, key, P.src, false), never = never }
        local count = 0
        for _, it in ipairs(items) do count = count + (it.n or 1) end
        loc.count = count
        -- Keyring, mail and auctions: only when read with something in, or
        -- (mail) when there's a read to show.
        local quiet = (P.where == "keys" and #items == 0)
            or (P.where == "ah" and #items == 0)
            or (P.where == "mail" and #items == 0 and never)
        if not quiet then out[#out + 1] = loc end
    end
    return out
end

--- The viewer's banner for an alt: "Viewing Brandy Mae (Bank) · Paladin 20
--- · read only", then the age of each place.
local function bannerText(a, key)
    local v = a:Get(key) or {}
    local top = "Viewing " .. nameText(a, key) .. DOT .. classLevel(v.class, v.level)
    if type(v.money) == "number" and M.FormatMoney then
        local okM, money = pcall(M.FormatMoney, M, v.money)
        if okM and money then top = top .. DOT .. money end
    end
    top = top .. DOT .. colored(M.color.textFaint, "read only")
    local parts = {}
    for _, P in ipairs({ { "equip", "gear" }, { "bags", "bags" }, { "bank", "bank" }, { "mail", "mail" } }) do
        local t = ageText(a, key, P[1], false)
        if t ~= "" then
            if t:find("not seen yet") or t:find("counts only") then parts[#parts + 1] = t
            else parts[#parts + 1] = P[2] .. " " .. t end
        end
    end
    return top, table.concat(parts, DOT)
end

------------------------------------------------- Which alt is this good for?

local RANK = { up = 1, later = 2, yes = 3, maybe = 4, unknown = 5, no = 6 }

local function isGearLoc(loc)
    return type(loc) == "string" and loc ~= "" and loc ~= "INVTYPE_NON_EQUIP" and loc ~= "INVTYPE_NON_EQUIP_IGNORE"
        and loc ~= "INVTYPE_BAG" and loc ~= "INVTYPE_QUIVER" and loc ~= "INVTYPE_AMMO"
end

local function deltaText(deltas)
    local out = {}
    for _, d in ipairs(type(deltas) == "table" and deltas or {}) do
        local v = tonumber(d.delta) or 0
        if math.abs(v) > 0.001 then
            local num = (math.abs(v - math.floor(v)) > 0.001) and string.format("%+.1f", v) or string.format("%+d", v)
            out[#out + 1] = colored(v > 0 and M.color.green or M.color.danger,
                num .. ((d.short and d.short ~= "") and (" " .. d.short) or ""))
        end
    end
    return table.concat(out, " ")
end

--- "Which alt is this good for?": { id, link, name, quality, gear, recipe,
--- bop, quest, pending (still loading), skill, skillRank, you = row, alts =
--- { row, ... } best fit first, crafters = { { key, name, s } } }.
--- row: { key, isMe, name, level, class, verdict ("up", "later", "yes",
--- "maybe", "unknown", "no"), useText, upText, has, age }.
function AF:Verdicts(item)
    local a = alts()
    local id = itemIDOf(item)
    local out = { id = id, alts = {}, crafters = {} }
    if not (a and id) then return out end
    local name, link, quality, equipLoc, _, classID = itemInfo(type(item) == "string" and item or id)
    local IX = F.ItemIndex
    local info = IX and IX.Info and call(IX.Info, IX, id)
    if type(info) ~= "table" then info = {} end
    if not name and not failed[id] then
        warm(id)
        waitFor(id)
        out.pending = true
    end
    out.name = name or nameOf(id) or ("item " .. id)
    out.link = link or (type(item) == "string" and item:find("item:") and item) or ("item:" .. id)
    out.quality = quality or qualityOf(id)
    classID = classID or tonumber(info.classID)
    out.recipe = classID == 9
    out.equipLoc = type(equipLoc) == "string" and equipLoc or nil
    out.gear = not out.recipe and isGearLoc(equipLoc or info.invType)
    out.bop, out.quest = info.bonding == 1, info.bonding == 4
    out.skill, out.skillRank = tonumber(info.skill), tonumber(info.skillRank)
    out.teaches = tonumber(info.teaches)

    -- LEARN / MAKE (plan SRCH-05): a recipe - who already knows what it
    -- teaches; anything else - who knows a recipe that makes it. From
    -- Training's saved recipe lists; nobody listed when none was read.
    local makers, knowers = {}, {}
    if classID == 9 and out.teaches and out.skill then
        local who = self:WhoKnows(out.teaches, baseLine(out.skill))
        for _, e in ipairs(who.known or {}) do knowers[e.key] = true end
    elseif self:Makes(id) then
        local recipes = self:Recipes(nil, id)
        for _, rc in ipairs(type(recipes) == "table" and recipes or {}) do
            for _, e in ipairs(rc.who and rc.who.known or {}) do makers[e.key] = makers[e.key] or rc.prof or true end
        end
    end
    out.makers, out.knowers = makers, knowers

    local function judge(row)
        local key = row.key
        local r = { key = key, isMe = row.isMe, name = nameText(a, row), level = row.level, class = row.class,
            has = (call(a.Count, a, id, key)) or 0 }
        if out.recipe then
            local line = out.skill and baseLine(out.skill)
            local p = line and profsOf(a, key)[line]
            local _, state = call(a.Age, a, key, "profs")
            if not line then
                r.verdict, r.useText = "unknown", "can't tell"
            elseif p and (tonumber(p.s) or 0) >= (out.skillRank or 0) then
                r.verdict, r.useText = "maybe", profName(line) .. " " .. tostring(p.s) .. ": skill is enough"
            elseif p then
                r.verdict, r.useText = "no", "needs " .. profName(line) .. " " .. tostring(out.skillRank or "?")
                    .. " (has " .. tostring(p.s) .. ")"
            elseif state == "never" or state == "counts" then
                r.verdict, r.useText = "unknown", "professions not seen yet"
            else
                r.verdict, r.useText = "no", "no " .. profName(line)
            end
            r.age = ageText(a, key, "profs", false)
            if knowers[key] then
                r.makeText = "knows it"
                r.verdict, r.useText = "no", "Already knows it"
            end
        else
            local verdict, why, detail = call(a.CanUse, a, key, out.link)
            verdict = verdict or "unknown"
            if verdict == "yes" then
                r.verdict, r.useText = "yes", "Yes"
            elseif verdict == "no" then
                r.verdict = "no"
                r.useText = "No" .. ((detail or (a.REASON_TEXT and a.REASON_TEXT[why])) and (": " .. (detail or a.REASON_TEXT[why])) or "")
            else
                r.verdict, r.useText = "unknown", (why == "recipe" and "recipe") or "can't tell yet"
            end
            if out.gear and a.Upgrade then
                local res = call(a.Upgrade, a, key, out.link)
                if type(res) == "table" then
                    if res.pending then
                        r.upText = "loading"
                        waitFor(nil)
                    elseif res.verdict == "up" then
                        local later = tonumber(res.later) or 0
                        r.upText = "Upgrade " .. deltaText(res.deltas)
                        if later > 0 then
                            r.upText = r.upText .. DOT .. "at " .. tostring(res.reqLevel)
                            r.verdict = "later"
                        else
                            r.verdict = "up"
                        end
                    elseif res.verdict == "down" then
                        r.upText = "Not better"
                    elseif res.reason == "unknown" then
                        r.upText = "can't tell"
                    end
                end
            end
            r.age = (row.isMe or not out.gear) and "" or ageText(a, key, "equip", false)
            if makers[key] then r.makeText = "makes it" end
        end
        return r
    end

    for _, row in ipairs(scopeRows(a)) do
        local r = judge(row)
        if row.isMe then out.you = r else out.alts[#out.alts + 1] = r end
    end
    table.sort(out.alts, function(x, y)
        local rx, ry = RANK[x.verdict] or 9, RANK[y.verdict] or 9
        if rx ~= ry then return rx < ry end
        if (x.level or 0) ~= (y.level or 0) then return (x.level or 0) > (y.level or 0) end
        return tostring(x.key) < tostring(y.key)
    end)
    if not out.recipe and not out.gear and a.CraftersFor then
        for _, c in ipairs(call(a.CraftersFor, a, id, { includeMe = true }) or {}) do
            out.crafters[#out.crafters + 1] = { key = c.key, name = nameText(a, c.key), prof = c.name, s = c.s, isMe = c.isMe }
        end
    end
    return out
end

------------------------------------------------------- Professions

--- Played time on a character as last read: total, this level, the read
--- stamp - or nil (never typed /played there since 2.0).
function AF:Played(key)
    local a = F.Alts
    local v = a and a.Get and a:Get(key)
    local p = type(v) == "table" and type(v.played) == "table" and v.played or nil
    if not p or type(p.t) ~= "number" then return nil end
    local at = type(v.at) == "table" and tonumber(v.at.played) or nil
    return p.t, p.l, at
end

local function playedText(secs)
    secs = tonumber(secs)
    if not secs then return nil end
    local d = math.floor(secs / 86400)
    local h = math.floor((secs % 86400) / 3600)
    local m = math.floor((secs % 3600) / 60)
    if d > 0 then return d .. "d " .. h .. "h" end
    if h > 0 then return h .. "h " .. m .. "m" end
    return m .. "m"
end
AF.PlayedText = playedText

--- Professions across your characters: { profs = { { line, name,
--- gathering, who = { { key, s, m, at, isMe } } best first } }, missing =
--- { names nobody has }, notSeen = { keys whose professions were never
--- read }, chars = { { key, row, profs = { { line, name, s, m } },
--- played, playedAt } } }.
function AF:Coverage()
    local out = { profs = {}, missing = {}, notSeen = {}, chars = {} }
    local a = alts()
    if not a then return out end
    local byLine = {}
    local PM = F.ProfMats
    if PM and type(PM.NAMES) == "table" then
        for line, n in pairs(PM.NAMES) do
            byLine[line] = { line = line, name = n, gathering = isGathering(line), who = {} }
        end
    end
    for _, row in ipairs(scopeRows(a)) do
        local mine = profsOf(a, row.key)
        local c = { key = row.key, row = row, profs = {} }
        for line, p in pairs(mine) do
            local e = byLine[line]
            if not e then
                e = { line = line, name = profName(line, p.n), gathering = isGathering(line), who = {} }
                byLine[line] = e
            end
            e.who[#e.who + 1] = { key = row.key, s = p.s, m = p.m, at = p.at, isMe = row.isMe }
            c.profs[#c.profs + 1] = { line = line, name = e.name, s = p.s, m = p.m }
        end
        table.sort(c.profs, function(x, y)
            if (x.s or 0) ~= (y.s or 0) then return (x.s or 0) > (y.s or 0) end
            return x.name < y.name
        end)
        if not row.isMe and next(mine) == nil then
            local _, state = call(a.Age, a, row.key, "profs")
            if state == "never" or state == "counts" then out.notSeen[#out.notSeen + 1] = row.key end
        end
        c.played, c.levelPlayed, c.playedAt = self:Played(row.key)
        out.chars[#out.chars + 1] = c
    end
    for _, e in pairs(byLine) do
        table.sort(e.who, function(x, y)
            if (x.s or 0) ~= (y.s or 0) then return (x.s or 0) > (y.s or 0) end
            return tostring(x.key) < tostring(y.key)
        end)
        out.profs[#out.profs + 1] = e
        if #e.who == 0 then out.missing[#out.missing + 1] = e.name end
    end
    table.sort(out.profs, function(x, y)
        if x.gathering ~= y.gathering then return not x.gathering end
        return x.name < y.name
    end)
    table.sort(out.missing)
    return out
end

---------------------------------------------------------------- Lines

-- Each pane draws its lists from pooled lines (one pool per kind, so a
-- line keeps its look) and pooled item slots; a redraw reuses them.

local KIND_H = { head = HEAD_H, row = LINE_H, caption = CAPTION_H, note = NOTE_H, gap = GAP_H }

local function hideTip(owner)
    if GameTooltip and (not GameTooltip.IsOwned or GameTooltip:IsOwned(owner)) then GameTooltip:Hide() end
end

--- The tooltip of a line or slot: an item (spec.link), or a title and
--- text (spec.tipTitle, spec.tipBody - a string or a function).
local function showTip(owner, spec)
    if not GameTooltip then return end
    if spec.link then
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        pcall(GameTooltip.SetHyperlink, GameTooltip, spec.link)
        GameTooltip:Show()
        return
    end
    if not spec.tipTitle then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(spec.tipTitle, 1, 1, 1)
    local body = spec.tipBody
    if type(body) == "function" then body = body() end
    if type(body) == "string" and body ~= "" then GameTooltip:AddLine(body, 0.8, 0.8, 0.8, true) end
    GameTooltip:Show()
end

local function wheelTo(frame, scroll)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        local fn = scroll and scroll.content and scroll.content.fgScrollWheel
        if fn then fn(delta) end
    end)
end

local function makeLine(list, kind)
    local l = F.NewFrame("Button", nil, list.scroll.content)
    l.kind = kind
    l:SetHeight(KIND_H[kind])
    if kind == "gap" then return l end
    l.stripe = l:CreateTexture(nil, "BACKGROUND")
    l.stripe:SetAllPoints(l)
    if kind == "head" then
        if M:HeaderBar(l, nil, nil, { plain = true }) then
            l.stripe:Hide()
        else
            l.stripe:SetTexture(M.texture.blank)
            local c = M.color.header
            l.stripe:SetVertexColor(c[1], c[2], c[3], 0.9)
        end
        l.icon = l:CreateTexture(nil, "ARTWORK")
        l.icon:SetSize(18, 18)
        l.icon:SetPoint("LEFT", l, "LEFT", 6, 0)
        l.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        l.left = M:Label(l, "", "body", 13, M.color.text)
        l.right = M:Label(l, "", "body", 11, M.color.textMuted)
    elseif kind == "caption" then
        l.stripe:Hide()
        l.left = M:Label(l, "", "display", 10, M:IsBlizzard() and M.color.title or M.color.textMuted)
        l.right = M:Label(l, "", "body", 10, M.color.textFaint)
        local rule = l:CreateTexture(nil, "BORDER")
        rule:SetTexture(M.texture.blank)
        rule:SetVertexColor(unpackColor(M.color.divider))
        rule:SetHeight(1)
        rule:SetPoint("BOTTOMLEFT", l, "BOTTOMLEFT", 0, 0)
        rule:SetPoint("BOTTOMRIGHT", l, "BOTTOMRIGHT", 0, 0)
    elseif kind == "note" then
        l.stripe:Hide()
        l.left = M:Label(l, "", "body", 11, M.color.textFaint)
    else
        l.left = M:Label(l, "", "body", 12, M.color.text)
        l.right = M:Label(l, "", "body", 11, M.color.textMuted)
    end
    l.left:SetJustifyH("LEFT")
    l.left:SetWordWrap(false)
    if l.right then
        l.right:SetJustifyH("RIGHT")
        l.right:SetWordWrap(false)
        l.right:SetPoint("RIGHT", l, "RIGHT", -6, 0)
    end
    l.cols = {}

    -- The pointer's band, and the hover-revealed button (an action on the
    -- line itself: no modifier key, nothing on a plain click elsewhere).
    l.lit = l:CreateTexture(nil, "BACKGROUND", nil, 2)
    l.lit:SetAllPoints(l)
    if not M:RowHighlight(l.lit) then
        l.lit:SetTexture(M.texture.blank)
        l.lit:SetVertexColor(1, 1, 1, 0.05)
    end
    l.lit:Hide()
    -- Up to three buttons (spec.actions, or spec.action alone), right to
    -- left; l.btn is the first.
    l.btns = {}
    local leave
    for i = 1, 3 do
        local b = W:Button(l, "", "ghost", 84, 18)
        if i == 1 then b:SetPoint("RIGHT", l, "RIGHT", -4, 0)
        else b:SetPoint("RIGHT", l.btns[i - 1], "LEFT", -4, 0) end
        b:Hide()
        -- The button's own tooltip says what it does; leaving it (onto
        -- anything but its line) hides it again.
        W.AttachTooltip(b,
            function() local a = l.acts and l.acts[i] return a and (a.tipTitle or a.text) or nil end,
            function() local a = l.acts and l.acts[i] return a and a.tip or nil end)
        b.fgOnLeave = function() leave() end
        b:SetScript("OnClick", function()
            local a = l.acts and l.acts[i]
            if a and a.fn then a.fn() end
        end)
        l.btns[i] = b
    end
    l.btn = l.btns[1]
    local function showBtns(on)
        for i, b in ipairs(l.btns) do b:SetShown(on and l.acts and l.acts[i] ~= nil or false) end
    end
    leave = function()
        if l:IsMouseOver() then return end
        l.lit:Hide()
        showBtns(false)
        if l.right then l.right:SetAlpha(1) end
        hideTip(l)
    end
    l:SetScript("OnEnter", function(self)
        local spec = self.spec
        if not spec then return end
        if spec.link or spec.tipTitle or self.acts then self.lit:Show() end
        if self.acts then
            showBtns(true)
            if self.right then self.right:SetAlpha(0) end
        end
        showTip(self, spec)
    end)
    l:SetScript("OnLeave", leave)
    wheelTo(l, list.scroll)
    return l
end

--- A list in a scroll area: lines pooled by kind, item slots pooled.
local function newList(parent)
    local scroll = W:ScrollArea(parent, { scrollbar = true })
    local list = { scroll = scroll, pools = {}, used = {}, slots = {}, slotsUsed = 0, y = 0, index = 0 }
    -- Laid out (or sized) after it was drawn: the grids and columns follow.
    scroll:HookScript("OnSizeChanged", function(_, w)
        if type(w) == "number" and w > 1 and math.abs(w - (list.drawnW or 0)) > 1 then AF:Refresh() end
    end)
    return list
end

local function listBegin(list)
    for kind, n in pairs(list.used) do
        local pool = list.pools[kind]
        for i = 1, n do pool[i]:Hide() end
        list.used[kind] = 0
    end
    for i = 1, list.slotsUsed do list.slots[i]:Hide() end
    list.slotsUsed = 0
    list.y, list.index = 0, 0
end

local function listWidth(list)
    local w = list.scroll:GetWidth() or 0
    if w <= 1 and list.fallbackWidth then w = list.fallbackWidth() end
    return math.max(200, w - ((W.ScrollBarWidth and W.ScrollBarWidth()) or 8) - 4)
end

local function placeCols(l, cols, width)
    for _, fs in ipairs(l.cols) do fs:Hide() end
    for i, c in ipairs(cols or {}) do
        local fs = l.cols[i]
        if not fs then
            fs = M:Label(l, "", "body", 11, M.color.textMuted)
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(false)
            l.cols[i] = fs
        end
        fs:ClearAllPoints()
        fs:SetPoint("LEFT", l, "LEFT", math.floor(c.x * width), 0)
        fs:SetWidth(math.max(10, math.floor(c.w * width) - 4))
        fs:SetText(c.text or "")
        fs:SetTextColor(unpackColor(c.color or M.color.textMuted))
        fs:Show()
    end
end

--- Add a line. spec: text, right, color, icon, indent, link (item
--- tooltip), tipTitle / tipBody, action = { text, fn, width, tip } (or
--- actions = { action, ... }, up to 3, right to left), cols = { { text,
--- x, w (shares of the width), color } }.
local function listAdd(list, kind, spec)
    spec = spec or {}
    list.used[kind] = (list.used[kind] or 0) + 1
    local pool = list.pools[kind]
    if not pool then
        pool = {}
        list.pools[kind] = pool
    end
    local l = pool[list.used[kind]]
    if not l then
        l = makeLine(list, kind)
        pool[list.used[kind]] = l
    end
    local content = list.scroll.content
    l:ClearAllPoints()
    l:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -list.y)
    l:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -list.y)
    l:Show()
    list.y = list.y + KIND_H[kind]
    if kind == "gap" then return l end
    l.spec = spec
    if kind == "row" then
        list.index = list.index + 1
        M:RowStripe(l.stripe, list.index)
    end
    local x = (spec.indent or 0) + 8
    if l.icon then
        if spec.icon then
            l.icon:SetTexture(spec.icon)
            l.icon:Show()
            x = x + 24
        else
            l.icon:Hide()
        end
    end
    local width = listWidth(list)
    l.left:ClearAllPoints()
    l.left:SetPoint("LEFT", l, "LEFT", x, 0)
    -- The left text runs up to the first column, else to the right text.
    if l.right then
        l.right:SetText(spec.right or "")
        l.right:SetAlpha(1)
    end
    local leftW
    if spec.cols and spec.cols[1] then
        leftW = math.floor(spec.cols[1].x * width) - x - 6
    elseif l.right and spec.right and spec.right ~= "" then
        leftW = width - x - math.min(300, (l.right:GetStringWidth() or 0) + 16)
    else
        leftW = width - x - 8
    end
    l.left:SetWidth(math.max(40, leftW))
    l.left:SetText(spec.text or "")
    if spec.color then
        l.left:SetTextColor(unpackColor(spec.color))
    elseif kind == "row" or kind == "head" then
        l.left:SetTextColor(unpackColor(M.color.text))
    end
    placeCols(l, spec.cols, width)
    l.lit:Hide()
    l.acts = spec.actions or (spec.action and { spec.action }) or nil
    if l.acts and #l.acts == 0 then l.acts = nil end
    for i, b in ipairs(l.btns) do
        b:Hide()
        local a = l.acts and l.acts[i]
        if a then
            b:SetText(a.text or "")
            b:SetWidth(a.width or 84)
        end
    end
    return l
end

local function makeSlot(list)
    local b = F.NewFrame("Button", nil, list.scroll.content)
    b:SetSize(SLOT, SLOT)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    M:SlotBackground(b.bg)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints(b)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.count = M:Label(b, "", "body", 11, M.color.text, "OUTLINE")
    b.count:SetDrawLayer("OVERLAY", 7)
    b.count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    b.hover = b:CreateTexture(nil, "OVERLAY", nil, 3)
    b.hover:SetAllPoints(b)
    if M:IsBlizzard() then
        b.hover:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
        b.hover:SetBlendMode("ADD")
    else
        b.hover:SetTexture(M.texture.blank)
        b.hover:SetVertexColor(1, 1, 1, 0.15)
    end
    b.hover:Hide()
    -- REMIND ME: a small + in the corner while the pointer is on an alt's
    -- item (list.askKey) - the only thing here a click does.
    b.ask = W:IconButton(b, "+", 14, M.color.textBright)
    b.ask:SetPoint("TOPRIGHT", b, "TOPRIGHT", 2, 2)
    b.ask:SetFrameLevel(b:GetFrameLevel() + 3)
    b.ask.fgTooltip = "Remind me"
    b.ask:Hide()
    b.ask:SetScript("OnClick", function()
        if list.askKey and b.askable and b.itemID then AF:Ask(list.askKey, b.itemID, b.n, "viewer") end
    end)
    b.ask:HookScript("OnLeave", function()
        if not b:IsMouseOver() then
            b.hover:Hide()
            b.ask:Hide()
            hideTip(b)
        end
    end)
    -- Read only: hovering shows the item; a click does nothing.
    b:SetScript("OnEnter", function(self)
        self.hover:Show()
        if list.askKey and self.askable and self.itemID and canAskItem(alts(), list.askKey, self.itemID) then
            local a = alts()
            self.ask.fgTooltipBody = "Ask " .. nameText(a, list.askKey, true) .. " to mail you this: its mailbox says so next time you play it."
            self.ask:Show()
        end
        if self.link then showTip(self, { link = self.link }) end
    end)
    b:SetScript("OnLeave", function(self)
        if self.ask:IsShown() and self.ask:IsMouseOver() then return end
        self.hover:Hide()
        self.ask:Hide()
        hideTip(self)
    end)
    wheelTo(b, list.scroll)
    return b
end

--- A grid of item slots at the list's current height: items = { { id, n,
--- link } }. askable: its items can get REMIND ME (bags, bank, keyring).
local function listGrid(list, items, askable)
    local width = listWidth(list)
    local cols = math.max(1, math.floor((width - 8 + SLOT_GAP) / (SLOT + SLOT_GAP)))
    local content = list.scroll.content
    local top = list.y + 4
    for i, it in ipairs(items) do
        list.slotsUsed = list.slotsUsed + 1
        local b = list.slots[list.slotsUsed]
        if not b then
            b = makeSlot(list)
            list.slots[list.slotsUsed] = b
        end
        local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", content, "TOPLEFT", 8 + c * (SLOT + SLOT_GAP), -(top + r * (SLOT + SLOT_GAP)))
        b.itemID = it.id
        b.n = it.n or 1
        b.askable = askable and true or nil
        b.link = it.link or ("item:" .. it.id)
        b.icon:SetTexture(iconOf(it.id))
        b.count:SetText((it.n or 1) > 1 and tostring(it.n) or "")
        M:ApplyQualityBorder(b, qualityOf(it.id))
        b:Show()
    end
    local rows = math.ceil(#items / cols)
    list.y = top + rows * (SLOT + SLOT_GAP) + 4
end

local function listEnd(list)
    list.scroll:UpdateHeight(math.max(1, list.y + 6))
    local w = list.scroll:GetWidth() or 0
    list.drawnW = w
    -- Not laid out yet (opened this frame): the window's width stands in.
    if w <= 1 and list.fallbackWidth then list.scroll.content:SetWidth(list.fallbackWidth()) end
end

------------------------------------------------------------- Window

local frame, tabs
local panes = {}
local current               -- the tab showing
local redrawQueued = false

local function saved()
    local c = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB or nil
    if not c then return {} end
    if type(c.charactersWindow) ~= "table" then c.charactersWindow = {} end
    return c.charactersWindow
end

--- The tabs that are on, in order: { key, ... }.
function AF:EnabledTabs()
    local out = {}
    for _, t in ipairs(self.TABS) do
        if self:On(t[1]) then out[#out + 1] = t[1] end
    end
    return out
end

local function tabOn(key)
    for _, k in ipairs(AF:EnabledTabs()) do
        if k == key then return true end
    end
    return false
end

-- Panes: each { frame, build(pane), render(pane) }.
local PANES = {}

local function render()
    if not (frame and frame:IsShown()) then return end
    waiting, anyWait = false, false
    pending = {}
    local p = current and panes[current]
    if not p then return end
    local ok, err = pcall(PANES[current].render, p)
    if not ok then F.Errors.Caught("Characters window", err) end
end

--- Draw the tab showing again, a moment from now (now = at once).
--- byLoad: an item load asked for it (internal - doesn't renew waitAny).
function AF:Refresh(nowFlag, byLoad)
    if not (frame and frame:IsShown()) then return end
    if not byLoad then waitAny = WAIT_ANY end
    if nowFlag then
        render()
        return
    end
    if redrawQueued then return end
    redrawQueued = true
    local function go()
        redrawQueued = false
        render()
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.15, go) else go() end
end

local function paneArea(content)
    local p = F.NewFrame("Frame", nil, content)
    p:SetPoint("TOPLEFT", content, "TOPLEFT", PAD, -(PAD + TABS_H + 6))
    p:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -PAD, PAD)
    p:Hide()
    return p
end

local function fallbackWidth()
    return ((frame and frame:GetWidth()) or WIDTH) - 2 * PAD - 8
end

--- The status line under a pane's controls.
local function statusLine(p, y)
    local s = M:Label(p, "", "body", 11, M.color.textDim)
    s:SetPoint("TOPLEFT", p, "TOPLEFT", 2, -y)
    s:SetPoint("RIGHT", p, "RIGHT", -2, 0)
    s:SetJustifyH("LEFT")
    s:SetWordWrap(false)
    return s
end

-------------------------------------------------------------- FIND

-- "You" / "Brandy Mae" place text: "bags 3 · bank 40 (6d) · mail 2". A
-- place adds its own age when it differs from the row's by over an hour;
-- yours only where it isn't live (bank, mail, auctions).
local function placeText(a, r)
    local parts = {}
    local rowAt = not r.isMe and r.ages.seen or nil
    local function add(n, word, at)
        if not n or n <= 0 then return end
        local s = word .. " " .. n
        if type(at) == "number" and (r.isMe or not rowAt or math.abs(at - rowAt) > HOUR) then
            s = s .. " (" .. ago(a, at) .. ")"
        end
        parts[#parts + 1] = s
    end
    add(r.bags, "bags", not r.isMe and r.ages.bags or nil)
    add(r.keys, "keyring", not r.isMe and r.ages.bags or nil)
    local bankLive = r.isMe and F.Inventory and F.Inventory.IsBankOpen and call(F.Inventory.IsBankOpen, F.Inventory)
    add(r.bank, "bank", not bankLive and r.ages.bank or nil)
    add(r.equip, "worn", not r.isMe and r.ages.equip or nil)
    local mail = r.mail
    if mail and mail > 0 then
        local s = "mail " .. mail
        if type(r.partial) == "table" and r.partial[1] and r.partial[2] then
            s = s .. " (" .. r.partial[1] .. " of " .. r.partial[2] .. " letters read)"
        end
        local at = r.ages.mail
        if type(at) == "number" and (r.isMe or not rowAt or math.abs(at - rowAt) > HOUR) then
            s = s .. " (" .. ago(a, at) .. ")"
        end
        parts[#parts + 1] = s
    end
    add(r.ah, "AH", r.ages.ah)
    if (r.sent or 0) > 0 then
        parts[#parts + 1] = "sent " .. r.sent .. (r.sentAt and (" " .. a:Ago(r.sentAt, true) .. " ago") or "") .. ", not seen"
    end
    if (r.ahEnded or 0) > 0 then parts[#parts + 1] = colored(M.color.textFaint, "AH ended " .. r.ahEnded .. " (sold or returned)") end
    if r.countsOnly then parts[#parts + 1] = colored(M.color.textFaint, "counts only") end
    return table.concat(parts, DOT)
end

local function altTip(a, r)
    return function()
        local lines = {}
        local v = a:Get(r.key) or {}
        local cl = classLevel(v.class, v.level)
        if cl ~= "" then lines[#lines + 1] = cl end
        if r.account then lines[#lines + 1] = "On your linked account " .. r.account .. "." end
        if not r.mailable and r.reason and a.REASON_TEXT and a.REASON_TEXT[r.reason] then
            lines[#lines + 1] = "Can't mail: " .. a.REASON_TEXT[r.reason] .. "."
        end
        local seen = ageText(a, r.key, "seen", true)
        if seen ~= "" then lines[#lines + 1] = "Last seen: " .. seen end
        return table.concat(lines, "\n")
    end
end

PANES.find = {}

--- The player typed over a picked item ("Linen Cloth" -> "linen", "silk",
--- or an empty box): the pick goes, so the box searches what it says now.
--- Only on typing - an item set by a drop or WHICH ALT? whose name is
--- still loading keeps its slot.
local function dropStalePick(p)
    local s = p.search
    local item = s and s.GetItem and s:GetItem()
    if not item then return end
    local text = norm(s.GetText and s:GetText() or "")
    local n = nameOf(item)
    if text ~= "" and (not n or norm(n) == text) then return end
    if s.fgSet then s:fgSet(nil, true, true) else p.dropped = item end
end

--- The item FIND shows on its own, or nil for a name search.
local function findItem(p)
    local item = p.search.GetItem and p.search:GetItem() or nil
    if item and item == p.dropped then return nil end
    p.dropped = nil
    return item
end

function PANES.find.build(p)
    local hint = "Find an item or recipe on your characters"
    if W.ItemSearch then
        p.search = W:ItemSearch(p, {
            width = WIDTH - 2 * PAD,
            placeholder = hint,
            rows = 8,
            emptyHint = "Type part of a name: every item your characters hold that has it.",
            onSelect = function()
                p.dropped = nil
                AF:Refresh()
            end,
        })
        p.search:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
        p.search:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, 0)
        p.search.editBox:HookScript("OnTextChanged", function(_, userInput)
            if userInput then dropStalePick(p) end
            AF:Refresh()
        end)
    else
        -- An older core: no item search widget, a plain box.
        p.search = W:SearchBox(p, { placeholder = hint, onChange = function() AF:Refresh() end })
        p.search:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
        p.search:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, 0)
        p.search.GetItem = function() return nil end
        if not p.search.GetText then p.search.GetText = function(self) return self.editBox:GetText() or "" end end
    end
    local top = (p.search:GetHeight() or 70) + 6
    p.status = statusLine(p, top)
    top = top + 18
    p.list = newList(p)
    p.list.fallbackWidth = fallbackWidth
    p.list.scroll:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -top)
    p.list.scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
end

local function findStatus(a, res, text, item)
    if res.short and not item then
        return "Type at least " .. MIN_CHARS .. " letters of an item or recipe name."
    end
    local parts = { "Searched " .. res.searched .. (res.searched == 1 and " character" or " characters") }
    if res.oldest then
        parts[#parts + 1] = "oldest data " .. ago(a, res.oldest, true) .. " (" .. nameText(a, res.oldestKey, true) .. ")"
    end
    if res.loading > 0 then parts[#parts + 1] = "loading " .. res.loading .. (res.loading == 1 and " name" or " names") end
    if #res.items == 0 and #res.recipes == 0 and not item then
        return "Nothing called \"" .. tostring(text) .. "\" on your characters." .. DOT .. table.concat(parts, DOT)
    end
    return table.concat(parts, DOT)
end

function PANES.find.render(p)
    local a = alts()
    local list = p.list
    listBegin(list)
    if not a then
        p.status:SetText("Alt-aware features are off (Core \194\187 Your characters).")
        listEnd(list)
        return
    end
    local text = p.search:GetText() or ""
    local item = findItem(p)
    local res = AF:Search(text, { item = item })
    p.result = res
    p.status:SetText(findStatus(a, res, text, item))

    for gi, g in ipairs(res.items) do
        if gi > 1 then listAdd(list, "gap") end
        local q = qualityColor(g.quality)
        local name = g.name or ("item " .. g.id)
        listAdd(list, "head", {
            icon = iconOf(g.id), text = colored(q, name),
            right = "You " .. g.youTotal .. DOT .. "Alts " .. g.altTotal,
            link = "item:" .. g.id,
            action = AF:On("item") and {
                text = "WHICH ALT?", width = 92,
                tip = "Which of your characters can use it, and who it's an upgrade for.",
                fn = function() AF:Open("item", g.id) end,
            } or nil,
        })
        local y = g.you
        if y and y.total > 0 then
            listAdd(list, "row", { indent = 8, text = colored(M.color.accent, "You") .. "   " .. placeText(a, y) })
        else
            listAdd(list, "row", { indent = 8, text = colored(M.color.accent, "You") .. "   " .. colored(M.color.textFaint, "none") })
        end
        local shown = 0
        for _, r in ipairs(g.alts) do
            if shown >= MAX_ROWS then break end
            shown = shown + 1
            local acts = {}
            if AF:On("view") then
                acts[#acts + 1] = { text = "LOOK", width = 60,
                    tip = "Look through this character's bags, bank and mail.",
                    fn = function() AF:Open("view", r.key) end }
            end
            -- What it can mail (not what it wears, mails or sells).
            local spare = (r.bags or 0) + (r.bank or 0) + (r.keys or 0)
            if spare > 0 and r.mailable ~= false and canAskItem(a, r.key, g.id) then
                acts[#acts + 1] = { text = "REMIND ME", width = 86,
                    tip = "Ask " .. nameText(a, r.key, true) .. " to mail you these " .. spare
                        .. ": its mailbox says so next time you play it.",
                    fn = function() AF:Ask(r.key, g.id, spare, "find") end }
            end
            listAdd(list, "row", {
                indent = 8,
                text = nameText(a, r.key) .. "   " .. placeText(a, r),
                right = ageText(a, r.key, "seen", false),
                tipTitle = nameText(a, r.key, true), tipBody = altTip(a, r),
                actions = acts,
            })
        end
        if #g.alts > shown then
            local rest = 0
            for i = shown + 1, #g.alts do rest = rest + g.alts[i].total end
            listAdd(list, "note", { indent = 8, text = "+" .. (#g.alts - shown) .. " more characters (" .. rest .. ")" })
        end
        if #g.alts == 0 then
            listAdd(list, "note", { indent = 8, text = "None of your other characters has it." })
        end
        if g.hidden > 0 then
            listAdd(list, "note", { indent = 8,
                text = "+" .. g.hidden .. " on characters left out or on the other faction (not counted)" })
        end
    end
    if res.more > 0 then
        listAdd(list, "note", { text = "+" .. res.more .. " more items - type more of the name." })
    end

    -- Recipes: who knows it.
    if #res.recipes > 0 then
        listAdd(list, "gap")
        listAdd(list, "caption", { text = item and "MADE BY" or "RECIPES", right = "from the recipe lists Training saved" })
        local unread = {}
        for _, r in ipairs(res.recipes) do
            local who = r.who or { known = {}, notRead = {} }
            local names_ = {}
            for _, k in ipairs(who.known) do
                local s = k.row.isMe and colored(M.color.accent, "You") or nameText(a, k.key)
                if k.s then s = s .. " " .. colored(M.color.textDim, tostring(k.s)) end
                if not k.row.isMe and k.at then s = s .. " (" .. ago(a, k.at) .. ")" end
                names_[#names_ + 1] = s
            end
            local text = #names_ > 0 and table.concat(names_, ", ")
                or colored(M.color.textFaint, "none of your characters knows it")
            listAdd(list, "row", {
                indent = 8,
                text = colored(M.color.textBright, tostring(r.name)) .. "   " .. text,
                right = r.prof,
                link = r.out and ("item:" .. r.out) or nil,
            })
            -- Could learn it (plan PROF-08): the recipe items that teach it.
            local could = AF:CouldLearn(r.id)
            if #could > 0 then
                local names_ = {}
                for i, e in ipairs(could) do
                    if i > 3 then names_[#names_ + 1] = "+" .. (#could - 3) break end
                    names_[#names_ + 1] = (e.isMe and "You" or nameText(a, e.key)) .. " " .. colored(M.color.textDim,
                        tostring(e.skill or "?") .. ((e.need and e.skill and e.skill < e.need) and ("/" .. e.need) or ""))
                end
                listAdd(list, "note", { indent = 16, text = "Could learn it: " .. table.concat(names_, ", ") })
            end
            -- Characters with the profession whose recipes were never
            -- read: said once, under the list.
            for _, n in ipairs(who.notRead) do
                local k = tostring(n.key) .. "|" .. tostring(r.line)
                if not unread[k] then
                    unread[k] = true
                    unread[#unread + 1] = nameText(a, n.key, true) .. " has " .. r.prof .. " " .. tostring(n.s or "?")
                        .. " - recipes not read yet: open " .. r.prof .. " once on them."
                end
            end
        end
        if (res.recipesMore or 0) > 0 then
            listAdd(list, "note", { text = "+" .. res.recipesMore .. " more recipes - type more of the name." })
        end
        for _, text in ipairs(unread) do listAdd(list, "note", { indent = 8, text = text }) end
    end
    if #altRows(a) == 0 then
        listAdd(list, "note", { text = "No other characters yet - log in on each once, or link an account (Core \194\187 Your characters)." })
    end
    listEnd(list)
end

-------------------------------------------------------------- CHARACTER

PANES.view = {}

function PANES.view.build(p)
    p.picker = W:Dropdown(p, {
        width = 300, height = 28, placeholder = "Pick a character",
        items = function()
            local a = alts()
            local out = {}
            if not a then return out end
            for _, row in ipairs(altRows(a)) do
                out[#out + 1] = {
                    key = row.key, name = nameText(a, row),
                    meta = classLevel(row.class, row.level) .. "  " .. ageText(a, row.key, "seen", false),
                    selected = row.key == p.key,
                }
            end
            return out
        end,
        onSelect = function(it)
            if it and it.key then AF:View(it.key) end
        end,
        tooltipTitle = "Character",
        tooltipBody = "Pick one of your characters to look through. Only characters you include (Core \194\187 Your characters) are listed.",
    })
    p.picker:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)

    -- The age banner: who you're looking at and how old each part is -
    -- core's shared strip (F.Alts:AgeBanner) when it has one.
    local A = F.Alts
    if A and A.AgeBanner then
        local okB, b = pcall(A.AgeBanner, A, p, nil, nil, { height = 40 })
        if okB and b then
            b:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -36)
            b:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, -36)
            b:Hide()
            p.ageBanner = b
        end
    end
    local banner = F.NewFrame("Frame", nil, p)
    banner:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -36)
    banner:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, -36)
    banner:SetHeight(40)
    M:CreatePanel(banner, "inset")
    banner.edge = banner:CreateTexture(nil, "ARTWORK")
    banner.edge:SetTexture(M.texture.blank)
    banner.edge:SetWidth(3)
    banner.edge:SetPoint("TOPLEFT", banner, "TOPLEFT", 1, -1)
    banner.edge:SetPoint("BOTTOMLEFT", banner, "BOTTOMLEFT", 1, 1)
    banner.top = M:Label(banner, "", "body", 12, M.color.text)
    banner.top:SetPoint("TOPLEFT", banner, "TOPLEFT", 12, -6)
    banner.top:SetPoint("RIGHT", banner, "RIGHT", -8, 0)
    banner.top:SetJustifyH("LEFT")
    banner.top:SetWordWrap(false)
    banner.ages = M:Label(banner, "", "body", 11, M.color.textMuted)
    banner.ages:SetPoint("TOPLEFT", banner.top, "BOTTOMLEFT", 0, -4)
    banner.ages:SetPoint("RIGHT", banner, "RIGHT", -8, 0)
    banner.ages:SetJustifyH("LEFT")
    banner.ages:SetWordWrap(false)
    p.banner = banner

    p.list = newList(p)
    p.list.fallbackWidth = fallbackWidth
    p.list.scroll:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -82)
    p.list.scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
end

--- The alt the viewer shows: the one asked for, else the last one looked
--- at, else the most recently seen. nil when there's none.
local function viewKey(p, a)
    local rows = altRows(a)
    local function has(k)
        for _, row in ipairs(rows) do if row.key == k then return true end end
        return false
    end
    if p.key and has(p.key) then return p.key end
    local last = saved().viewKey
    if last and has(last) then return last end
    return rows[1] and rows[1].key or nil
end

-- The places an alt can mail an item from.
local ASK_FROM = { bags = true, bank = true, keys = true }

function PANES.view.render(p)
    local a = alts()
    local list = p.list
    listBegin(list)
    -- Nobody to show: no strip and no name in the title.
    local function noOne()
        p.banner:Hide()
        if p.ageBanner then p.ageBanner:Hide() end
        if frame and frame.SetTitle then frame:SetTitle("Characters") end
    end
    if not a then
        noOne()
        listEnd(list)
        return
    end
    local key = viewKey(p, a)
    p.key = key
    if not key then
        p.picker:SetSelected("No other characters")
        noOne()
        listAdd(list, "note", { text = "No other characters yet - log in on each once, or link an account (Core \194\187 Your characters)." })
        listEnd(list)
        return
    end
    saved().viewKey = key
    -- The window says whose it is: "Characters · Brandy Mae · read only".
    if frame and frame.SetTitle then frame:SetTitle("Characters" .. DOT .. nameText(a, key, true) .. DOT .. "read only") end
    if p.leftOut then
        listAdd(list, "note", { text = leftOutLine(p.leftOut) })
        listAdd(list, "gap")
    end
    local v = a:Get(key) or {}
    p.picker:SetSelected(nameText(a, key))
    local top, ages = bannerText(a, key)
    p.banner.top:SetText(top)
    p.banner.ages:SetText(ages)
    local cc = v.class and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[v.class]
    if type(cc) == "table" and cc.r then p.banner.edge:SetVertexColor(cc.r, cc.g, cc.b, 1)
    else p.banner.edge:SetVertexColor(unpackColor(M.color.accent)) end
    -- Core's shared strip: the same words in one line, plus gold and
    -- "read only".
    local shared = p.ageBanner and p.ageBanner:SetKey(key)
    if shared then
        local extra = {}
        if type(v.money) == "number" and M.FormatMoney then
            local okM, money = pcall(M.FormatMoney, M, v.money)
            if okM and money then extra[#extra + 1] = money end
        end
        extra[#extra + 1] = colored(M.color.textFaint, "read only")
        p.ageBanner.text:SetText((p.ageBanner.text:GetText() or "") .. DOT .. table.concat(extra, DOT))
        p.banner:Hide()
    else
        p.banner:Show()
    end

    local locs = AF:Locations(key)
    p.locations = locs
    list.askKey = canAsk(a, key) and key or nil
    -- Places with something in them, each with its age; the ones never
    -- read are said once, at the end (plan SRCH-03: only places with data).
    local drawn, unread = 0, {}
    for _, loc in ipairs(locs) do
        if loc.never then
            unread[#unread + 1] = loc.title:lower()
        elseif #loc.items > 0 then
            if drawn > 0 then listAdd(list, "gap") end
            drawn = drawn + 1
            local right = (loc.count == 1 and "1 item" or (loc.count .. " items"))
            if loc.age ~= "" then right = right .. DOT .. "read " .. loc.age end
            listAdd(list, "caption", { text = loc.title, right = right })
            local groups = loc.where ~= "equip" and AF.ByKind(loc.items) or nil
            -- REMIND ME only where the alt can mail from: not what it wears,
            -- has in the mail or sells.
            local askable = ASK_FROM[loc.where] == true
            if groups and #groups > 1 then
                for _, g in ipairs(groups) do
                    listAdd(list, "note", { text = g.name .. "  " .. colored(M.color.textFaint, tostring(g.count)) })
                    listGrid(list, g.items, askable)
                end
            else
                listGrid(list, loc.items, askable)
            end
        end
    end
    if drawn == 0 and #unread == 0 then
        listAdd(list, "note", { text = "Nothing saved for " .. nameText(a, key, true) .. " yet - log in on it once." })
    end
    if #unread > 0 then
        if drawn > 0 then listAdd(list, "gap") end
        listAdd(list, "note", { text = "Not seen yet: " .. table.concat(unread, ", ") .. " - open them once on "
            .. nameText(a, key, true) .. "." })
    end
    listEnd(list)
end

-- Item kinds for the viewer's sections, in this order (the game's class
-- IDs); anything else is "Other".
local KINDS = {
    { 2, "Weapons" }, { 4, "Armor" }, { 0, "Consumables" }, { 7, "Trade goods" }, { 9, "Recipes" },
    { 12, "Quest" }, { 1, "Bags" }, { 6, "Ammo" }, { 15, "Other" },
}

--- An item list grouped by kind: { { name, items, count }, ... } in
--- KINDS order (each list keeps its own order).
function AF.ByKind(items)
    local byClass, order = {}, {}
    local function classOf(id)
        if C_Item and C_Item.GetItemInfoInstant then
            local ok, _, _, _, _, _, c = pcall(C_Item.GetItemInfoInstant, id)
            if ok and type(c) == "number" then return c end
        end
        local _, _, _, _, _, c = itemInfo(id)
        return type(c) == "number" and c or 15
    end
    local known = {}
    for i, k in ipairs(KINDS) do known[k[1]] = i end
    for _, it in ipairs(items or {}) do
        local c = classOf(it.id)
        if not known[c] then c = 15 end
        local g = byClass[c]
        if not g then
            g = { name = KINDS[known[c]][2], items = {}, count = 0, rank = known[c] }
            byClass[c] = g
            order[#order + 1] = g
        end
        g.items[#g.items + 1] = it
        g.count = g.count + (it.n or 1)
    end
    table.sort(order, function(x, y) return x.rank < y.rank end)
    return order
end

-------------------------------------------------------------- WHICH ALT?

PANES.item = {}

-- Column shares of the list's width (name on the left).
local ITEM_COLS = {
    { x = 0.32, w = 0.06 },   -- LV
    { x = 0.38, w = 0.23 },   -- CAN USE
    { x = 0.61, w = 0.19 },   -- UPGRADE
    { x = 0.80, w = 0.08 },   -- LEARN / MAKE
    { x = 0.88, w = 0.05 },   -- HAS
    { x = 0.93, w = 0.07 },   -- GEAR (age)
}

local function itemCols(texts, colors)
    local out = {}
    for i, c in ipairs(ITEM_COLS) do
        out[i] = { x = c.x, w = c.w, text = texts[i] or "", color = colors and colors[i] }
    end
    return out
end

local VERDICT_COLOR = {
    up = "green", later = "green", yes = "green", maybe = "amber", unknown = "textFaint", no = "danger",
}

function PANES.item.build(p)
    if W.ItemSearch then
        p.search = W:ItemSearch(p, {
            width = WIDTH - 2 * PAD,
            placeholder = "Which alt is this good for? Find any item",
            rows = 8,
            emptyHint = "Find one above, or drop one from your bags here.",
            onSelect = function() AF:Refresh() end,
        })
        p.search:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
        p.search:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, 0)
        p.search.editBox:HookScript("OnTextChanged", function() AF:Refresh() end)
    end
    local top = ((p.search and p.search:GetHeight()) or 0) + 6
    p.status = statusLine(p, top)
    top = top + 18
    p.list = newList(p)
    p.list.fallbackWidth = fallbackWidth
    p.list.scroll:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -top)
    p.list.scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
end

local function verdictRow(list, a, r)
    local c = M.color[VERDICT_COLOR[r.verdict] or "textMuted"] or M.color.textMuted
    listAdd(list, "row", {
        indent = 4,
        text = r.isMe and (colored(M.color.accent, "You") .. " " .. colored(M.color.textDim, className(r.class) or ""))
            or (nameText(a, r.key) .. " " .. colored(M.color.textDim, className(r.class) or "")),
        tipTitle = r.isMe and "You" or nameText(a, r.key, true),
        tipBody = (r.useText or "") .. ((r.upText and r.upText ~= "") and ("\n" .. r.upText) or "")
            .. (r.makeText and ("\n" .. (r.makeText == "makes it" and "Knows a recipe that makes it." or "Already knows this recipe.")) or ""),
        cols = itemCols({ tostring(r.level or "?"), r.useText or "", r.upText or "", r.makeText or "", tostring(r.has or 0), r.age or "" },
            { M.color.textMuted, c, M.color.text, M.color.textFaint, M.color.textMuted, M.color.textMuted }),
        action = (not r.isMe and AF:On("view")) and {
            text = "LOOK", width = 54,
            tip = "Look through this character's bags, bank and mail.",
            fn = function() AF:Open("view", r.key) end,
        } or nil,
    })
end

function PANES.item.render(p)
    local a = alts()
    local list = p.list
    listBegin(list)
    local id = p.search and p.search:GetItem()
    if not (a and id) then
        p.status:SetText(a and "Find an item above, or drop one from your bags on the box." or
            "Alt-aware features are off (Core \194\187 Your characters).")
        listEnd(list)
        return
    end
    local v = AF:Verdicts(id)
    p.result = v
    local kind = v.recipe and "Recipe" or (v.gear and "Gear" or "Not gear")
    local slotName = v.gear and type(v.equipLoc) == "string" and _G[v.equipLoc]
    if type(slotName) == "string" and slotName ~= "" then kind = kind .. DOT .. slotName end
    if v.recipe and v.skill then
        kind = kind .. DOT .. profName(baseLine(v.skill)) .. " " .. tostring(v.skillRank or "")
    end
    p.status:SetText(v.pending and "Loading the item's details..." or "")
    listAdd(list, "head", { icon = iconOf(id), text = colored(qualityColor(v.quality), v.name), right = kind,
        link = v.link })
    if v.bop then
        listAdd(list, "note", { text = "Binds when picked up: only the character who gets it can use it. Your alts are shown for reference." })
    elseif v.quest then
        listAdd(list, "note", { text = "A quest item: it can't be mailed to another character." })
    end
    local anyMake = next(v.makers or {}) ~= nil or next(v.knowers or {}) ~= nil
    local capCols = itemCols({ "LV", "CAN USE", v.gear and "UPGRADE" or "", anyMake and (v.recipe and "KNOWS" or "MAKE") or "", "HAS",
        v.recipe and "READ" or (v.gear and "GEAR" or "") })
    listAdd(list, "caption", { text = "THIS CHARACTER", cols = capCols })
    if v.you then verdictRow(list, a, v.you) end
    listAdd(list, "gap")
    listAdd(list, "caption", { text = "YOUR OTHER CHARACTERS", cols = capCols })
    for _, r in ipairs(v.alts) do verdictRow(list, a, r) end
    if #v.alts == 0 then
        listAdd(list, "note", { text = "No other characters yet - log in on each once, or link an account (Core \194\187 Your characters)." })
    end
    if #v.crafters > 0 then
        listAdd(list, "gap")
        listAdd(list, "caption", { text = "CRAFTING MATERIAL FOR" })
        for _, c in ipairs(v.crafters) do
            listAdd(list, "row", { indent = 4,
                text = (c.isMe and colored(M.color.accent, "You") or c.name) .. "   " .. tostring(c.prof)
                    .. (c.s and (" " .. colored(M.color.textDim, tostring(c.s))) or "") })
        end
    end
    listEnd(list)
end

-------------------------------------------------------------- ROSTER

PANES.roster = {}

-- Column shares of the list's width. The name area on the left holds the
-- name, the focus tag, the role chips, then class and level (the last to be
-- cut off when it runs out of room: the row's hover starts with them).
local ROSTER_COLS = {
    { x = 0.36, w = 0.07 },   -- GOLD
    { x = 0.43, w = 0.06 },   -- FREE
    { x = 0.49, w = 0.12 },   -- GUILD
    { x = 0.61, w = 0.11 },   -- HEARTH (WORLD-13)
    { x = 0.72, w = 0.12 },   -- WAITING (SRCH-04)
    { x = 0.84, w = 0.08 },   -- PLAYED
    { x = 0.92, w = 0.08 },   -- SEEN
}
local OLD_DAYS = 30

-- Roles a character can have (plan GAP-28, F.Alts:SetRole). The bank one
-- already shows as "(Bank)" after the name, so it gets no chip.
local ROLE_ORDER = { "main", "bank", "de", "crafter" }
local ROLE_CHIP = { main = "Main", de = "Disenchanter", crafter = "Crafter" }

--- "Main, Crafter" - the roles set for a character (not Bank), or nil.
local function roleChips(a, key)
    if not a.Roles then return nil end
    local roles = call(a.Roles, a, key)
    if type(roles) ~= "table" then return nil end
    local out = {}
    for _, r in ipairs(ROLE_ORDER) do
        if roles[r] and ROLE_CHIP[r] then out[#out + 1] = ROLE_CHIP[r] end
    end
    return #out > 0 and table.concat(out, ", ") or nil
end
AF.RoleChips = function(key) local a = alts() return a and roleChips(a, key) or nil end

-- The WAITING column's short words for F.Alts:Waiting's kinds.
local function waitShort(w)
    local n = type(w.text) == "string" and tonumber(w.text:match("^(%d+)"))
    if w.kind == "requests" and n then return n .. " asked" end
    if w.kind == "queued" and n then return n .. " set aside" end
    if w.kind == "mail" then return "mail" end
    return type(w.text) == "string" and w.text or nil
end

--- "rested 80%, 6 set aside" - what waits for a character next time it
--- plays (plan SRCH-04), or "-". The row's hover has it in full.
local function waitingText(a, key)
    local list = a.Waiting and call(a.Waiting, a, key)
    local parts = {}
    for _, w in ipairs(type(list) == "table" and list or {}) do
        local t = type(w) == "table" and waitShort(w)
        if t then parts[#parts + 1] = t end
    end
    return #parts > 0 and table.concat(parts, ", ") or "-"
end
AF.WaitingText = function(key) local a = alts() return a and waitingText(a, key) or "-" end

local function rosterCols(texts, colors)
    local out = {}
    for i, c in ipairs(ROSTER_COLS) do out[i] = { x = c.x, w = c.w, text = texts[i] or "", color = colors and colors[i] } end
    return out
end

local function shortMoney(c)
    c = tonumber(c)
    if not c then return "-" end
    local g = math.floor(c / 10000)
    if g >= 1 then return g .. "g" end
    local sv = math.floor(c / 100) % 100
    if sv >= 1 then return sv .. "s" end
    return (c % 100) .. "c"
end

--- Can this PC's guild take `row` (a linked account's character, online
--- now, not in your guild)?
local function canInvite(a, row)
    if not (row and row.account and not row.isMe) then return false end
    local can = (C_GuildInfo and C_GuildInfo.CanInvite and call(C_GuildInfo.CanInvite))
        or (_G.CanGuildInvite and call(_G.CanGuildInvite))
    if not can then return false end
    local mine = a.Guild and call(a.Guild, a, a:Me())
    local theirs = a.Guild and call(a.Guild, a, row.key)
    if theirs and mine and theirs == mine then return false end
    return true
end

--- Ask a character to your guild by its "First Surname" (no realm).
function AF:Invite(key)
    local a = alts()
    local v = a and a:Get(key)
    if not (v and v.name) then return false end
    local fn = (C_GuildInfo and C_GuildInfo.Invite) or _G.GuildInvite
    if type(fn) ~= "function" then return false end
    local ok = pcall(fn, v.name)
    if ok and F.Print then F.Print("Asked " .. v.name .. " to join your guild.") end
    return ok
end

--- The roster's rows: { me = row, groups = { { title, rows, account } },
--- old = { rows }, leftOut = n } - included characters of your faction.
function AF:Roster()
    local out = { groups = {}, old = {}, leftOut = 0 }
    local a = alts()
    if not a then return out end
    local days = tonumber(opt("alts.includeDays", OLD_DAYS)) or OLD_DAYS
    if days <= 0 then days = OLD_DAYS end
    local cutoff = now() - days * 86400
    local own = { title = "THIS ACCOUNT", rows = {} }
    out.groups[1] = own
    local byAccount = {}
    for _, row in ipairs(scopeRows(a)) do
        if row.isMe then
            out.me = row
        elseif type(row.seen) == "number" and row.seen < cutoff then
            out.old[#out.old + 1] = row
        elseif row.account then
            local g = byAccount[row.account]
            if not g then
                g = { title = string.upper(row.account), account = row.account, rows = {} }
                byAccount[row.account] = g
                out.groups[#out.groups + 1] = g
            end
            g.rows[#g.rows + 1] = row
        else
            own.rows[#own.rows + 1] = row
        end
    end
    local okAll, all = pcall(a.List, a, { includeExcluded = true })
    if okAll and type(all) == "table" then
        for _, row in ipairs(all) do
            if not row.isMe and not row.included then out.leftOut = out.leftOut + 1 end
        end
    end
    return out
end

function PANES.roster.build(p)
    if W.AltPicker then
        p.picker = W:AltPicker(p, { width = 280, prefix = "Focus: ",
            tooltipBody = "The alt the suite thinks of first: its upgrade arrows in the bags, the tooltips' first row, quest rewards. FOCUS on a row picks one too." })
        p.picker:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
    end
    p.status = statusLine(p, 32)
    p.list = newList(p)
    p.list.fallbackWidth = fallbackWidth
    -- THIS CHARACTER: what isn't read yet here (Core/AltCheck.lua), above
    -- the list, which moves down while it shows.
    local C = F.AltCheck
    if C and C.Strip then
        p.check = C:Strip(p, { onHeight = function() AF.PlaceRosterList(p) end })
        if p.check then
            p.check:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -52)
            p.check:SetPoint("RIGHT", p, "RIGHT", 0, 0)
        end
    end
    AF.PlaceRosterList(p)
end

--- The ROSTER list under the THIS CHARACTER strip (or where it would be).
function AF.PlaceRosterList(p)
    local h = 0
    if p.check and p.check:IsShown() then h = (p.check.shownHeight or p.check:GetHeight() or 0) + 6 end
    p.list.scroll:ClearAllPoints()
    p.list.scroll:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -(52 + h))
    p.list.scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
end

--- The ROSTER row's MORE menu: what the character is for (ticks, plan
--- GAP-28: Main and Bank one per faction, Disenchanter and Crafter any
--- number), "Copy its ignore list" (plan GAP-09: the names it ignores and
--- you don't, added with this click) and "Invite to your guild" for a
--- linked account's character your guild can take (GAP-08). Read again
--- after each tick.
function AF.RosterMenuItems(row)
    local a = alts()
    local items = {}
    if not (a and row and row.key) then return items end
    local key = row.key
    if a.SetRole and a.Role and type(a.ROLE_TEXT) == "table" then
        items[#items + 1] = { header = true, text = "WHAT IT'S FOR" }
        for _, r in ipairs(ROLE_ORDER) do
            if a.ROLE_TEXT[r] then
                items[#items + 1] = { text = a.ROLE_TEXT[r], checked = call(a.Role, a, key, r) and true or false,
                    fn = function(on)
                        call(a.SetRole, a, key, r, on and true or false)
                        AF:Refresh()
                    end }
            end
        end
    end
    if not row.isMe and a.IgnoreMissing and a.CopyIgnores then
        local missing = call(a.IgnoreMissing, a, key)
        local n = type(missing) == "table" and #missing or 0
        if n > 0 then
            items[#items + 1] = { divider = true }
            items[#items + 1] = { text = "Copy its ignore list (" .. n .. (n == 1 and " name)" or " names)"),
                fn = function()
                    local added = call(a.CopyIgnores, a, key) or 0
                    if F.Print then
                        F.Print(added > 0 and ("Added " .. added .. (added == 1 and " name" or " names")
                            .. " from " .. nameText(a, key, true) .. "'s ignore list to yours.")
                            or "No names could be added to your ignore list right now.")
                    end
                end }
        end
    end
    if canInvite(a, row) then
        items[#items + 1] = { divider = true }
        items[#items + 1] = { text = "Invite to your guild", fn = function() AF:Invite(key) end }
    end
    return items
end

--- Whether a roster row gets a MORE button, without building the menu
--- (no ignore-list reads on every redraw).
function AF.RosterHasMenu(a, row)
    if not (a and row and row.key) then return false end
    if a.SetRole and a.Role and type(a.ROLE_TEXT) == "table" then return true end
    if not row.isMe and a.IgnoreMissing and a.CopyIgnores then return true end
    return canInvite(a, row)
end

--- Open the MORE menu for a roster row, at the mouse.
function AF:RosterMenu(row)
    if not W.Menu then return nil end
    local a = alts()
    return W:Menu(nil, function() return AF.RosterMenuItems(row) end,
        { title = a and nameText(a, row.key, true) or nil, width = 220 })
end

local function rosterRow(list, a, row, focus)
    local v = a:Get(row.key) or {}
    local f = type(v.free) == "table" and v.free or nil
    local free = (f and tonumber(f.bags) and tonumber(f.bagsTotal) and f.bagsTotal > 0) and (f.bags .. "/" .. f.bagsTotal) or "-"
    local guild = "-"
    if a.Guild then
        local g = call(a.Guild, a, row.key)
        if g then guild = tostring(g) elseif g == false then guild = colored(M.color.textFaint, "none") end
    end
    local played = "-"
    if AF:On("played") then
        local t = AF:Played(row.key)
        if t then played = playedText(t) or "-" end
    end
    local hearth = "-"
    if a.Hearth then
        local place = call(a.Hearth, a, row.key)
        if type(place) == "string" and place ~= "" then hearth = place end
    end
    local waiting = row.isMe and "-" or waitingText(a, row.key)
    local seen = row.isMe and colored(M.color.accent, "playing") or ageText(a, row.key, "seen", false)
    if seen == "" then seen = "-" end
    local who = row.isMe and (colored(M.color.accent, "You") .. " " .. nameText(a, row.key)) or nameText(a, row.key)
    if row.key == focus then who = who .. " " .. colored(M.color.amber or M.color.accent, "focus") end
    local chips = roleChips(a, row.key)
    local acts = {}
    if not row.isMe then
        if row.key ~= focus and a.SetFocus and row.mailable ~= false then
            acts[#acts + 1] = { text = "FOCUS", width = 64,
                tip = "Make " .. nameText(a, row.key, true) .. " your focus alt: the one the suite thinks of first.",
                fn = function()
                    pcall(a.SetFocus, a, row.key)
                    AF:Refresh()
                end }
        end
        if AF:On("view") then
            acts[#acts + 1] = { text = "LOOK", width = 54, tip = "Look through this character's bags, bank and mail.",
                fn = function() AF:Open("view", row.key) end }
        end
    end
    -- MORE: its role, copying its ignore list, a guild invite - one menu,
    -- so a row never needs more than three buttons.
    -- Decided cheaply: the menu's own items (with the ignore-list count)
    -- are only built when MORE is clicked.
    if AF.RosterHasMenu(a, row) then
        acts[#acts + 1] = { text = "MORE", width = 54,
            tip = canInvite(a, row) and "Set what this character is for, or invite it to your guild."
                or "Set what this character is for (Main, Bank alt, Disenchanter, Crafter), and more.",
            fn = function() AF:RosterMenu(row) end }
    end
    listAdd(list, "row", {
        indent = 4,
        text = who .. (chips and (" " .. colored(M.color.textFaint, chips)) or "")
            .. " " .. colored(M.color.textDim, classLevel(row.class, row.level)),
        cols = rosterCols({ shortMoney(v.money), free, guild, hearth, waiting, played, seen }),
        tipTitle = nameText(a, row.key, true),
        tipBody = function()
            local P = F.AltsPage
            local lines = { classLevel(row.class, row.level) }
            if row.account then lines[#lines + 1] = "On your linked account " .. row.account .. "." end
            for _, l in ipairs(P and P.FactLines and P.FactLines(row.key) or {}) do lines[#lines + 1] = l end
            return table.concat(lines, "\n")
        end,
        actions = #acts > 0 and acts or nil,
    })
end

function PANES.roster.render(p)
    local a = alts()
    local list = p.list
    listBegin(list)
    if p.picker and p.picker.Refresh then p.picker:Refresh() end
    if not a then
        p.status:SetText("Alt-aware features are off (Core \194\187 Your characters).")
        listEnd(list)
        return
    end
    if p.check then
        pcall(p.check.Refresh, p.check)
        AF.PlaceRosterList(p)
    end
    local r = AF:Roster()
    p.result = r
    local focus = call(a.FocusValue, a)
    local count = (r.me and 1 or 0) + #r.old
    for _, g in ipairs(r.groups) do count = count + #g.rows end
    p.status:SetText(count .. (count == 1 and " character" or " characters") .. " on this faction"
        .. (r.leftOut > 0 and (DOT .. r.leftOut .. " left out (Core \194\187 Your characters)") or ""))

    -- Played on another PC (plan GAP-36).
    local missed = a.Missed and call(a.Missed, a) or {}
    if type(missed) == "table" and #missed > 0 then
        local P = F.AltsPage
        for i, e in ipairs(missed) do
            if i > 3 then
                listAdd(list, "note", { text = "+" .. (#missed - 3) .. " more played on another PC" })
                break
            end
            listAdd(list, "note", {
                text = colored(M.color.amber or M.color.text, "Played on another PC: ")
                    .. (P and P.MissedText and P.MissedText(e) or nameText(a, e.key, true)),
                action = i == 1 and { text = "GOT IT", width = 64, tip = "Hide this until another PC plays them again.",
                    fn = function()
                        if a.ClearMissed then pcall(a.ClearMissed, a) end
                        AF:Refresh()
                    end } or nil,
            })
        end
        listAdd(list, "gap")
    end

    local caps = rosterCols({ "GOLD", "FREE", "GUILD", "HEARTH", "WAITING", AF:On("played") and "PLAYED" or "", "SEEN" })
    listAdd(list, "caption", { text = "THIS CHARACTER", cols = caps })
    if r.me then rosterRow(list, a, r.me, focus) end
    local totalPlayed = r.me and AF:Played(r.me.key) or nil
    for _, g in ipairs(r.groups) do
        if #g.rows > 0 then
            listAdd(list, "gap")
            listAdd(list, "caption", { text = g.title .. " (" .. #g.rows .. ")", cols = caps })
            for _, row in ipairs(g.rows) do
                rosterRow(list, a, row, focus)
                local t = AF:Played(row.key)
                if t then totalPlayed = (totalPlayed or 0) + t end
            end
        end
    end
    if #r.old > 0 then
        listAdd(list, "gap")
        listAdd(list, "caption", {
            text = "NOT SEEN LATELY (" .. #r.old .. ")",
            action = { text = p.showOld and "HIDE" or "SHOW", width = 60,
                tip = "Characters you haven't played for a while.",
                fn = function()
                    p.showOld = not p.showOld
                    AF:Refresh(true)
                end },
        })
        if p.showOld then
            for _, row in ipairs(r.old) do rosterRow(list, a, row, focus) end
        end
    end
    if r.me == nil and #r.groups[1].rows == 0 and #r.old == 0 then
        listAdd(list, "note", { text = "No other characters yet - log in on each once, or link an account (Core \194\187 Your characters)." })
    end
    listAdd(list, "gap")
    if totalPlayed and AF:On("played") then
        listAdd(list, "note", { text = "Played on these characters: " .. (playedText(totalPlayed) or "?") })
    end
    local P = F.AltsPage
    local size = P and P.SizeText and P.SizeText()
    if size then listAdd(list, "note", { text = size }) end
    listEnd(list)
end

-------------------------------------------------------------- FOR YOU

PANES.foryou = {}

function PANES.foryou.build(p)
    p.status = statusLine(p, 2)
    p.list = newList(p)
    p.list.fallbackWidth = fallbackWidth
    p.list.scroll:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -22)
    p.list.scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
end

local WHERE_WORD = { bags = "bags", bank = "bank", mail = "mail" }

--- What you asked your alts to mail you and is still open (plan MAIL-07,
--- the asker's side): { { from, items = { { id, n, at, src } }, at (the
--- newest ask) } }, newest first - this character's own asks, from
--- REMIND ME, ASK TO MAIL and the modules' own buttons.
function AF:Waiting()
    local a = alts()
    local out = {}
    if not (a and a.Requests) then return out end
    local list = call(a.Requests, a, { to = a:Me() })
    local byFrom = {}
    for _, e in ipairs(type(list) == "table" and list or {}) do
        if e.from and e.id then
            local g = byFrom[e.from]
            if not g then
                g = { from = e.from, items = {}, at = e.at }
                byFrom[e.from] = g
                out[#out + 1] = g
            end
            g.items[#g.items + 1] = { id = e.id, n = e.n, at = e.at, src = e.src }
            if (tonumber(e.at) or 0) > (tonumber(g.at) or 0) then g.at = e.at end
        end
    end
    return out
end

--- "Waiting on Walord Bank: 2 Coarse Stone, 1 Linen Cloth (asked 1d ago)".
function AF.WaitingLine(g)
    local a = alts()
    if not (a and g) then return nil end
    local parts = {}
    for i, e in ipairs(g.items) do
        if i > 3 then
            parts[#parts + 1] = "+" .. (#g.items - 3) .. " more"
            break
        end
        parts[#parts + 1] = tostring(e.n or 1) .. " " .. (nameOf(e.id) or ("item " .. e.id))
    end
    local at = type(g.at) == "number" and a:Ago(g.at) or nil
    return "Waiting on " .. nameText(a, g.from, true) .. ": " .. table.concat(parts, ", ")
        .. (at and (" (asked " .. at .. ")") or "")
end

--- The asks at the top of FOR YOU, one caption per alt, CANCEL on each.
local function waitingRows(list, a)
    if not AF:On("waiting") then return 0 end
    local groups = AF:Waiting()
    if #groups == 0 then return 0 end
    for i, g in ipairs(groups) do
        if i > 1 then listAdd(list, "gap") end
        listAdd(list, "caption", { text = "WAITING ON " .. nameText(a, g.from, true):upper(),
            right = type(g.at) == "number" and ("asked " .. a:Ago(g.at)) or "" })
        for _, e in ipairs(g.items) do
            local name, _, quality = itemInfo(e.id)
            listAdd(list, "row", {
                indent = 4,
                text = colored(qualityColor(quality), name or nameOf(e.id) or ("item " .. e.id))
                    .. ((tonumber(e.n) or 1) > 1 and (" x" .. e.n) or ""),
                right = type(e.at) == "number" and a:Ago(e.at) or "",
                link = "item:" .. e.id,
                actions = { { text = "CANCEL", width = 70,
                    tip = "Stop asking " .. nameText(a, g.from, true) .. " for this. Its mailbox won't mention it again.",
                    fn = function()
                        if a.RemoveRequest then call(a.RemoveRequest, a, g.from, a:Me(), e.id) end
                        AF:Refresh(true)
                    end } },
            })
        end
    end
    listAdd(list, "gap")
    return #groups
end

function PANES.foryou.render(p)
    local a = alts()
    local list = p.list
    listBegin(list)
    if not (a and a.UpgradesForMe) then
        p.status:SetText(a and "Needs a newer ForeverForge core." or "Alt-aware features are off (Core \194\187 Your characters).")
        listEnd(list)
        return
    end
    p.waiting = waitingRows(list, a)
    if p.waiting > 0 then listAdd(list, "caption", { text = "UPGRADES YOUR ALTS HOLD FOR YOU" }) end
    local okU, ups, pend = pcall(a.UpgradesForMe, a)
    if not okU or type(ups) ~= "table" then ups, pend = {}, false end
    if pend then waitFor(nil) end
    -- By alt, then by place: UpgradesForMe sorts by gain, so bucket the
    -- rows (alts and places in the order their best upgrade comes; the gain
    -- order kept inside each place).
    do
        local altOrder, byAlt = {}, {}
        for _, e in ipairs(ups) do
            local k = tostring(e.key)
            local g = byAlt[k]
            if not g then
                g = { order = {}, byWhere = {} }
                byAlt[k] = g
                altOrder[#altOrder + 1] = k
            end
            local w = tostring(e.where)
            local rows = g.byWhere[w]
            if not rows then
                rows = {}
                g.byWhere[w] = rows
                g.order[#g.order + 1] = w
            end
            rows[#rows + 1] = e
        end
        local sorted = {}
        for _, k in ipairs(altOrder) do
            local g = byAlt[k]
            for _, w in ipairs(g.order) do
                for _, e in ipairs(g.byWhere[w]) do sorted[#sorted + 1] = e end
            end
        end
        ups = sorted
    end
    p.result = ups
    p.status:SetText(#ups == 0 and (pend and "Loading your alts' gear..." or "None of your alts holds gear that's better for you.")
        or (#ups .. (#ups == 1 and " upgrade" or " upgrades") .. " for you on your alts" .. (pend and (DOT .. "still loading") or "")))
    -- By alt, then by place, each place with when it was read.
    local lastHead
    for _, e in ipairs(ups) do
        local head = e.key .. "|" .. tostring(e.where)
        if head ~= lastHead then
            if lastHead then listAdd(list, "gap") end
            lastHead = head
            local at = type(e.at) == "number" and ago(a, e.at) or ""
            listAdd(list, "caption", { text = nameText(a, e.key, true):upper() .. DOT .. (WHERE_WORD[e.where] or tostring(e.where or "")):upper(),
                right = at ~= "" and ("read " .. at) or "" })
        end
        local id = itemIDOf(e.link or e.s)
        local name, _, quality = itemInfo(e.link or e.s)
        local acts
        if id and canAskItem(a, e.key, id) then
            acts = { { text = "ASK TO MAIL", width = 96,
                tip = "Ask " .. nameText(a, e.key, true) .. " to mail it to you: its mailbox says so next time you play it.",
                fn = function() AF:Ask(e.key, id, 1, "foryou") end } }
        end
        listAdd(list, "row", {
            indent = 4, icon = nil,
            text = colored(qualityColor(quality), name or (id and nameOf(id)) or "item")
                .. ((e.n or 1) > 1 and (" x" .. e.n) or "") .. "   " .. deltaText(e.deltas),
            link = e.link,
            actions = acts,
        })
    end
    if #ups == 0 then
        listAdd(list, "note", { text = "Only gear that isn't bound, in your alts' bags, bank and mail as last read." })
    end
    listEnd(list)
end

-------------------------------------------------------------- PROFESSIONS

PANES.profs = {}

local CHAR_COLS = {
    { x = 0.38, w = 0.40 },   -- professions
    { x = 0.78, w = 0.22 },   -- played
}

function PANES.profs.build(p)
    p.status = statusLine(p, 2)
    p.list = newList(p)
    p.list.fallbackWidth = fallbackWidth
    p.list.scroll:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -22)
    p.list.scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
end

function PANES.profs.render(p)
    local a = alts()
    local list = p.list
    listBegin(list)
    if not a then
        p.status:SetText("Alt-aware features are off (Core \194\187 Your characters).")
        listEnd(list)
        return
    end
    local cov = AF:Coverage()
    p.result = cov
    local have = 0
    for _, e in ipairs(cov.profs) do if #e.who > 0 then have = have + 1 end end
    p.status:SetText(have .. " of " .. #cov.profs .. " professions on your characters" .. DOT
        .. #cov.chars .. (#cov.chars == 1 and " character" or " characters"))

    listAdd(list, "caption", { text = "PROFESSIONS", right = "best first" })
    for _, e in ipairs(cov.profs) do
        local parts = {}
        for i, w in ipairs(e.who) do
            if i > 3 then
                parts[#parts + 1] = "+" .. (#e.who - 3)
                break
            end
            local s = (w.isMe and colored(M.color.accent, "You") or nameText(a, w.key)) .. " "
                .. colored(M.color.textDim, tostring(w.s or "?") .. "/" .. tostring(w.m or "?"))
            if not w.isMe and w.at then s = s .. " (" .. ago(a, w.at) .. ")" end
            parts[#parts + 1] = s
        end
        local whoText = #parts > 0 and table.concat(parts, DOT) or colored(M.color.textFaint, "nobody")
        listAdd(list, "row", {
            indent = 4,
            text = (#e.who > 0 and e.name or colored(M.color.textFaint, e.name))
                .. (e.gathering and colored(M.color.textFaint, "  gathering") or ""),
            cols = { { x = 0.30, w = 0.70, text = whoText, color = M.color.text } },
            tipTitle = e.name,
            tipBody = function()
                local lines = {}
                for _, w in ipairs(e.who) do
                    lines[#lines + 1] = (w.isMe and "You" or nameText(a, w.key, true)) .. ": " .. tostring(w.s or "?") .. " / "
                        .. tostring(w.m or "?") .. ((not w.isMe and w.at) and (", read " .. a:Ago(w.at)) or "")
                end
                if #lines == 0 then lines[1] = "None of your characters has it." end
                return table.concat(lines, "\n")
            end,
        })
    end
    if #cov.missing > 0 then
        listAdd(list, "note", { text = "Nobody has: " .. table.concat(cov.missing, ", ") })
    end
    for _, k in ipairs(cov.notSeen) do
        listAdd(list, "note", { text = nameText(a, k, true) .. ": professions not seen yet - log in on them once." })
    end

    listAdd(list, "gap")
    listAdd(list, "caption", { text = "YOUR CHARACTERS",
        cols = { { x = CHAR_COLS[1].x, w = CHAR_COLS[1].w, text = "PROFESSIONS" },
                 { x = CHAR_COLS[2].x, w = CHAR_COLS[2].w, text = AF:On("played") and "PLAYED" or "" } } })
    local anyPlayed = false
    for _, c in ipairs(cov.chars) do
        local profs = {}
        for _, pr in ipairs(c.profs) do profs[#profs + 1] = pr.name .. " " .. tostring(pr.s or "?") end
        local played = ""
        if AF:On("played") and c.played then
            anyPlayed = true
            played = playedText(c.played) .. (c.playedAt and (" (" .. ago(a, c.playedAt) .. ")") or "")
        end
        local who = c.row.isMe and (colored(M.color.accent, "You") .. " " .. nameText(a, c.key)) or nameText(a, c.key)
        listAdd(list, "row", {
            indent = 4,
            text = who .. " " .. colored(M.color.textDim, classLevel(c.row.class, c.row.level)),
            cols = {
                { x = CHAR_COLS[1].x, w = CHAR_COLS[1].w, text = #profs > 0 and table.concat(profs, DOT) or "-",
                  color = M.color.text },
                { x = CHAR_COLS[2].x, w = CHAR_COLS[2].w, text = played, color = M.color.textMuted },
            },
            tipTitle = nameText(a, c.key, true),
            tipBody = function()
                local lines = { classLevel(c.row.class, c.row.level) }
                if c.played then
                    lines[#lines + 1] = "Played: " .. playedText(c.played)
                        .. (c.levelPlayed and (" (this level " .. playedText(c.levelPlayed) .. ")") or "")
                        .. (c.playedAt and (", read " .. a:Ago(c.playedAt)) or "")
                end
                if not c.row.isMe then
                    local seen = ageText(a, c.key, "seen", true)
                    if seen ~= "" then lines[#lines + 1] = "Last seen: " .. seen end
                end
                return table.concat(lines, "\n")
            end,
            action = (not c.row.isMe and AF:On("view")) and {
                text = "LOOK", width = 54,
                tip = "Look through this character's bags, bank and mail.",
                fn = function() AF:Open("view", c.key) end,
            } or nil,
        })
    end
    if AF:On("played") and not anyPlayed then
        listAdd(list, "note", { text = "Played time shows once you type /played on each character." })
    end
    listEnd(list)
end

---------------------------------------------------------------- Build

local function showPane(key)
    for k, p in pairs(panes) do p:SetShown(k == key) end
end

local function updateTabs()
    if not tabs then return end
    for _, t in ipairs(AF.TABS) do tabs:SetTabShown(t[1], tabOn(t[1])) end
end

local listener

local function listen(on)
    if not listener then return end
    if on then
        F.RegisterEvents(listener, "GET_ITEM_INFO_RECEIVED")
    else
        listener:UnregisterAllEvents()
    end
end

local function build()
    frame = W:Window({
        name = "ForeverForgeCharacters",
        title = "Characters", icon = M.texture and M.texture.logo,
        width = WIDTH, height = HEIGHT,
        strata = "DIALOG",
        posFormat = "point",
        defaultPos = { "CENTER", "CENTER", 0, 40 },
        getPos = function()
            local s = saved()
            return type(s.pos) == "table" and s.pos or nil
        end,
        setPos = function(pos) saved().pos = pos end,
        scale = { module = "core", path = "general.scale", preset = "settings" },
        resizable = true, minWidth = MIN_W, minHeight = MIN_H, maxWidth = 1100,
        getSize = function()
            local s = saved()
            return tonumber(s.w), tonumber(s.h)
        end,
        setSize = function(w, h)
            local s = saved()
            s.w, s.h = w, h
        end,
        gripTip = "Drag to make the window bigger or smaller.",
        onResized = function() AF:Refresh(true) end,
        onShow = function()
            listen(true)
            updateTabs()
        end,
        onHide = function()
            listen(false)
            for _, p in pairs(panes) do
                if p.search and p.search.list and p.search.list:IsShown() then p.search.list:Hide() end
            end
            if W.ClosePopup then pcall(W.ClosePopup) end
        end,
    })
    frame:AddHeaderButton("SETTINGS", 80, function()
        if F.AltsPage and F.AltsPage.Open then F.AltsPage:Open() end
    end, "Your characters", "Which characters count, your bank character, and which parts of this window are on.")

    local content = frame.content
    tabs = W:Tabs(content, AF.TABS, function(key) AF:Show(key) end, { height = TABS_H - 2 })
    tabs:SetPoint("TOPLEFT", content, "TOPLEFT", PAD, -PAD)
    for _, t in ipairs(AF.TABS) do
        local key = t[1]
        local p = paneArea(content)
        panes[key] = p
        PANES[key].build(p)
    end
    -- Item details arriving: what waited for them is drawn again. Only an item this screen waits for redraws it; one the server has no
    -- such item for stops being asked about ("item 12345" stays). A wait
    -- with no ID (an alt's gear still loading for UPGRADE) gets a few
    -- redraws, renewed whenever the player does something.
    listener = F.NewFrame("Frame", nil, frame)
    listener:SetScript("OnEvent", function(_, _, itemID, success)
        if not waiting then return end
        itemID = tonumber(itemID)
        if itemID and pending[itemID] then
            pending[itemID] = nil
            if success == false then failed[itemID] = true end
            AF:Refresh(false, true)
        elseif anyWait and waitAny > 0 and success ~= false then
            waitAny = waitAny - 1
            AF:Refresh(false, true)
        end
    end)
    AF.frame, AF.tabs, AF.panes = frame, tabs, panes
    return frame
end

------------------------------------------------------------------- API

--- Show one tab (the window must be open).
function AF:Show(key)
    if not frame then return end
    if not tabOn(key) then key = self:EnabledTabs()[1] end
    if not key then return end
    current = key
    saved().tab = key
    tabs:Select(key)
    showPane(key)
    if key ~= "view" and frame.SetTitle then frame:SetTitle("Characters") end
    self:Refresh(true)
end

--- Look at one alt in the CHARACTER tab.
function AF:View(key)
    local p = panes.view
    if not p then return end
    p.key = key
    p.leftOut = nil
    if frame and frame:IsShown() and current == "view" then self:Refresh(true) end
end

--- A character key from a key or a full "First Surname" (any case), among
--- your included characters of this faction. A first name alone never
--- matches.
function AF:KeyFor(text)
    local a = alts()
    if not (a and type(text) == "string") then return nil end
    local want = norm(text)
    for _, row in ipairs(altRows(a)) do
        if row.key == text or norm(row.key) == want or norm(row.name) == want then return row.key end
    end
    return nil
end

--- One of your characters of this faction whose Include is off, by key or
--- full name: its plain name ("Kara Stone"), else nil.
function AF:LeftOut(text)
    local a = alts()
    if not (a and a.List and type(text) == "string") then return nil end
    local ok, rows = pcall(a.List, a, { includeExcluded = true })
    if not (ok and type(rows) == "table") then return nil end
    local want = norm(text)
    for _, row in ipairs(rows) do
        if not row.isMe and (row.key == text or norm(row.key) == want or norm(row.name) == want) then
            local inc = not a.IsIncluded or call(a.IsIncluded, a, row.key)
            if not inc then return nameText(a, row, true) end
        end
    end
    return nil
end

--- An item ID from what was typed or passed: an ID, a link, "item:123"
--- or a whole item name.
local function itemFromArg(arg)
    if type(arg) == "number" then return arg end
    if type(arg) ~= "string" or arg == "" then return nil end
    local id = tonumber(arg:match("|Hitem:(%d+)") or arg:match("^%s*item:(%d+)") or arg:match("^%s*#?(%d+)%s*$"))
    if id then return id end
    local IX = F.ItemIndex
    return IX and IX.NameToID and call(IX.NameToID, IX, arg) or nil
end

--- Open the Characters window. tab: "find" (arg: text, item ID or
--- link), "view" (arg: a key or full name), "item" (arg: an item), "profs";
--- nil: the tab used last. Returns the window, or nil when it's off.
function AF:Open(tab, arg)
    if not alts() then
        if F.Print then F.Print("Alt-aware features are off - turn them on in Core \194\187 Your characters.") end
        if F.AltsPage and F.AltsPage.Open then F.AltsPage:Open() end
        return nil
    end
    local enabled = self:EnabledTabs()
    if #enabled == 0 then
        if F.Print then F.Print("Every part of the Characters window is off - see Core \194\187 Your characters.") end
        if F.AltsPage and F.AltsPage.Open then F.AltsPage:Open() end
        return nil
    end
    if not frame then build() end
    tab = tab or saved().tab
    if not tabOn(tab) then tab = enabled[1] end
    current = tab
    local p = panes[tab]
    if arg ~= nil and p then
        if tab == "find" and p.search then
            local id = type(arg) == "number" and arg or (type(arg) == "string" and arg:find("item:") and itemFromArg(arg))
            p.dropped = nil
            if id and p.search.SetItem then p.search:SetItem(id, true)
            elseif p.search.SetText then
                -- New text: an item picked before mustn't stay in charge.
                if p.search.Clear then p.search:Clear() end
                p.search:SetText(tostring(arg))
            end
            if p.search.list and p.search.list:IsShown() then p.search.list:Hide() end
        elseif tab == "view" then
            local key = self:KeyFor(arg)
            -- A left-out character: said so, not quietly another one.
            p.leftOut = not key and self:LeftOut(tostring(arg)) or nil
            p.key = key or arg
        elseif tab == "item" and p.search then
            local id = itemFromArg(arg)
            if id and p.search.SetItem then p.search:SetItem(id, true) end
        end
    end
    if F.Search and F.Search.Close then pcall(F.Search.Close, F.Search) end
    frame:Show()
    if frame.Raise then frame:Raise() end
    self:Show(tab)
    return frame
end

function AF:Toggle(tab)
    if frame and frame:IsShown() and (tab == nil or tab == current) then
        frame:Hide()
        return
    end
    self:Open(tab)
end

function AF:Hide()
    if frame then frame:Hide() end
end

function AF:IsShown() return frame ~= nil and frame:IsShown() end

function AF:Current() return current end

------------------------------------------------------------------ Slash

-- "/forge find linen", "/forge alts find linen", "/forge alts view Brandy
-- Mae", "/forge alts item Linen Cloth", "/forge alts profs". Returns true
-- when it was one of ours.
function AF.Slash(msg)
    local input = type(msg) == "string" and msg:gsub("^%s+", ""):gsub("%s+$", "") or ""
    local lower = input:lower()
    local sub, rest
    if lower == "find" or lower:match("^find%s") then
        sub, rest = "find", input:match("^%S+%s+(.+)$")
    elseif lower == "make" or lower:match("^make%s") then
        -- "/forge make Linen Bandage": who of your characters can make it.
        sub, rest = "find", input:match("^%S+%s+(.+)$")
    elseif lower:match("^alts?%s+%S") or lower:match("^characters%s+%S") or lower:match("^chars%s+%S") then
        local word = lower:match("^%S+%s+(%S+)")
        rest = input:match("^%S+%s+%S+%s+(.+)$")
        if word == "find" or word == "search" then sub = "find"
        elseif word == "view" or word == "look" then sub = "view"
        elseif word == "item" or word == "which" then sub = "item"
        elseif word == "profs" or word == "professions" or word == "played" then sub = "profs"
        elseif word == "roster" or word == "list" then sub = "roster"
        elseif word == "foryou" or word == "upgrades" then sub = "foryou"
        elseif word == "size" then sub = "size"
        elseif word == "window" or word == "open" then sub = "window"
        end
    end
    if not sub then return false end
    if sub == "window" then
        AF:Open()
    elseif sub == "size" then
        -- How much alt data is saved, and the characters over the budget.
        local P = F.AltsPage
        local text = P and P.SizeText and P.SizeText()
        if F.Print then F.Print(text or "No alt data saved yet.") end
    elseif sub == "view" and rest and not AF:KeyFor(rest) then
        local out = AF:LeftOut(rest)
        if F.Print then
            if out then F.Print(leftOutLine(out))
            else F.Print("No character called \"" .. rest .. "\" among your characters - type the full name (First Surname).") end
        end
        AF:Open("view")
    else
        AF:Open(sub, rest)
    end
    return true
end

-- /forge is Core/Init.lua's command, set up after this file loads. It
-- calls AF.Slash itself (F.slashFindNative); for a core without that, wrap
-- it at login and pass everything that isn't ours straight through.
local function hookSlash()
    if F.slashFindNative then return end
    if AF.slashHooked or type(SlashCmdList) ~= "table" then return end
    local orig = SlashCmdList.FOREVERFORGE
    if type(orig) ~= "function" then return end
    AF.slashHooked = true
    SlashCmdList.FOREVERFORGE = function(msg, ...)
        if AF.Slash(msg) then return end
        return orig(msg, ...)
    end
end

------------------------------------------------------------------ Wiring

--- The player typed /played (or something else asked): keep the answer
--- for this character. The game is never asked from here.
function AF.OnTimePlayed(total, levelTime)
    if not AF:On("played") then return false end
    if type(total) ~= "number" then return false end
    local a = F.Alts
    if not (a and a.SetSection) then return false end
    local ok, done = pcall(a.SetSection, a, nil, "played",
        { t = math.floor(total), l = type(levelTime) == "number" and math.floor(levelTime) or nil }, now())
    return ok and done and true or false
end

local function changed()
    heldDirty = true
    makesDirty = true
    if frame and frame:IsShown() then
        updateTabs()
        if current and not tabOn(current) then
            local first = AF:EnabledTabs()[1]
            if first then AF:Show(first) else frame:Hide() end
            return
        end
        AF:Refresh()
    end
end

if F.Registry and F.Registry.On then
    F.Registry:On("FG_ALTS_CHANGED", function(_, section)
        if section == "intents" then return end
        changed()
    end)
    F.Registry:On("FG_ALT_SETTINGS_CHANGED", changed)
    F.Registry:On("FG_ALT_FORGOTTEN", changed)
    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        if moduleKey == nil or (moduleKey == "core" and (path == nil or string.find(path, "^alts%."))) then changed() end
    end)
end

--- At login, when "Remind me at login" is on (off by default, plan
--- MAIL-07): one chat line per alt you're still waiting on, three at most.
--- Needs FOR YOU on too, like the setting's row (greyed out without it),
--- since the overflow line points there. How many lines were printed.
function AF.LoginWaiting()
    if not (AF:On("foryou") and AF:On("waiting") and AF:On("waitingLogin") and F.Print) then return 0 end
    local groups = AF:Waiting()
    local n = 0
    for i, g in ipairs(groups) do
        if i > 3 then
            F.Print("+" .. (#groups - 3) .. " more - see FOR YOU in the Characters window (/forge alts foryou).")
            break
        end
        local line = AF.WaitingLine(g)
        if line then
            F.Print(line)
            n = n + 1
        end
    end
    return n
end

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_LOGIN", "TIME_PLAYED_MSG")
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        hookSlash()
        heldDirty = true
        -- After the login chat settles (item names have had time to load).
        if C_Timer and C_Timer.After then C_Timer.After(12, function() pcall(AF.LoginWaiting) end) end
    elseif event == "TIME_PLAYED_MSG" then
        AF.OnTimePlayed(...)
    end
end)
AF.eventFrame = ev

----------------------------------------------------- A key for the window

-- Olli (CurseForge, 11-08): one key to bring up the Characters window.
-- Ctrl-C by default (opens it on ROSTER; again closes it), unless the game
-- already has something on Ctrl-C. (Shift-C first, but Blizzard binds it to
-- "Item comparison cycling" - Walord 11-08.) Any key can be picked in Core » Your
-- characters » Characters window; a key already in use asks first (OK /
-- Cancel) and is only taken while it's set here - an override binding, so
-- Blizzard's own binding comes back the moment ours is cleared or moved.
-- Saved account-wide (ForeverForgeDB.altsWindowKey: nil = the default,
-- "" = no key).

AF.KEY_DEFAULT = "CTRL-C"
local KEY_BUTTON = "ForeverForgeCharactersKey"
local keyOwner = CreateFrame("Frame")
local keyButton = CreateFrame("Button", KEY_BUTTON, UIParent)
keyButton:SetScript("OnClick", function() AF:Toggle("roster") end)
local OURS = "CLICK " .. KEY_BUTTON .. ":LeftButton"
local appliedKey, keyPending = false, false

local function keyDB() return type(ForeverForgeDB) == "table" and ForeverForgeDB or nil end

--- What a binding action is called, as Blizzard's key bindings list says.
function AF.BindingName(action)
    if type(action) ~= "string" or action == "" then return nil end
    local button = action:match("^CLICK ([^:]+)")
    if button then return "another addon's button (" .. button .. ")" end
    return _G["BINDING_NAME_" .. action] or action
end

--- A key as the game shows it ("Shift-C").
function AF.KeyText(combo)
    if not combo or combo == "" then return "Not set" end
    return (GetBindingText and GetBindingText(combo)) or combo
end

--- The key that opens the window now, or nil.
function AF.WindowKey()
    local db = keyDB()
    local k = db and db.altsWindowKey
    if k == "" then return nil end
    if k then return k end
    -- The default only while the game has nothing else on it.
    local was = GetBindingAction and GetBindingAction(AF.KEY_DEFAULT)
    if was and was ~= "" and was ~= OURS then return nil end
    return AF.KEY_DEFAULT
end

--- Bind it (out of combat; waits for the fight to end).
function AF.ApplyKey()
    if InCombatLockdown and InCombatLockdown() then keyPending = true return end
    keyPending = false
    local want = AF.WindowKey()
    if want == appliedKey then return end
    if ClearOverrideBindings then ClearOverrideBindings(keyOwner) end
    if want and SetOverrideBindingClick then SetOverrideBindingClick(keyOwner, false, want, KEY_BUTTON) end
    appliedKey = want
end

--- Pick a key: combo, or "" for none. A key the game uses for something
--- else asks first; onDone(true) once it's set.
function AF.SetWindowKey(combo, onDone)
    local db = keyDB()
    if not db then return end
    local function set()
        db.altsWindowKey = combo
        AF.ApplyKey()
        if onDone then onDone(true) end
    end
    if combo == "" or combo == AF.WindowKey() then set() return end
    local was = GetBindingAction and GetBindingAction(combo, true)
    if was and was ~= "" and was ~= OURS then
        local text = AF.KeyText(combo)
        local what = AF.BindingName(was)
        local q = string.format("%s is already used for:\n%s\n\nUse %s for the Characters window instead?", text, what, text)
            .. "\n\n" .. M.ccRole("textDim") .. "While it's set here, " .. text .. " won't do that. Pick another key or clear this one and it works again.|r"
        if W and W.Confirm then
            W:Confirm(q, set, function() if onDone then onDone(false) end end, { title = "Key already in use", yesText = "OK" })
        end
        return
    end
    set()
end

local capture
--- Wait for a key (Escape cancels), then AF.SetWindowKey.
function AF.CaptureKey(onDone)
    if not capture then
        capture = CreateFrame("Frame", nil, UIParent)
        capture:SetAllPoints(UIParent)
        capture:SetFrameStrata("FULLSCREEN_DIALOG")
        capture:EnableMouse(true)
        capture:EnableKeyboard(true)
        capture.bg = capture:CreateTexture(nil, "BACKGROUND")
        capture.bg:SetAllPoints()
        capture.bg:SetColorTexture(0, 0, 0, 0.45)
        capture.text = capture:CreateFontString(nil, "OVERLAY")
        if M.ApplyFont then M:ApplyFont(capture.text, "display", 20, "OUTLINE") else capture.text:SetFontObject("GameFontNormalLarge") end
        capture.text:SetPoint("CENTER")
        capture.text:SetText("Press the key for the Characters window\n(Shift, Ctrl or Alt with it is fine. Escape cancels)")
        local MODS = { LSHIFT = 1, RSHIFT = 1, LCTRL = 1, RCTRL = 1, LALT = 1, RALT = 1, LMETA = 1, RMETA = 1 }
        capture:SetScript("OnKeyDown", function(self, key)
            if MODS[key] then return end
            self:Hide()
            if key == "ESCAPE" then return end
            local combo = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
                .. (IsShiftKeyDown() and "SHIFT-" or "") .. key
            AF.SetWindowKey(combo, self.onDone)
        end)
        capture:SetScript("OnMouseDown", function(self, button)
            local map = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }
            self:Hide()
            if map[button] then AF.SetWindowKey(map[button], self.onDone) end
        end)
    end
    capture.onDone = onDone
    capture:Show()
end

local keyEv = CreateFrame("Frame")
F.RegisterEvents(keyEv, "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "UPDATE_BINDINGS")
keyEv:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" and not keyPending then return end
    -- A binding set in Blizzard's window takes Ctrl-C back from the default.
    pcall(AF.ApplyKey)
end)
