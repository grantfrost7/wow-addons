--[[---------------------------------------------------------------------------
    ForeverForge - Core/AltTooltip.lua

    The "who has it" block on an item tooltip: you first, then your alts,
    never added together without a label, then any alt the item is an
    upgrade for.

        You: 60 (bags 20 · bank 40)
        Alts · 63 on 4 characters                    oldest 9d
          Brandy Mae (Bank): 40 (bank)                      6d
          Kael Stone: 15 (bags 10 · bank 5 9d)              2h
          Moss Hill [Account 2]: 6 (bags)                   1d
          +1 more (2) · Shift for all
        Upgrade for Kael Stone (Warlock 24): +6 Int | +4 Sta   gear 2h

    One renderer for every tooltip that shows it (F.Alts:DrawItemBlock): the
    UI module's tooltip, the Auction tooltip, the item tooltip builder's
    "Your other characters" row (Core/ItemTooltip.lua) and, on a tooltip
    none of them drew on, Core/Inventory.lua's lines at the bottom. Each
    tooltip gets it once (tip.fgInventoryDrawn).

    You: live counts, no age - except your bank while it's closed when the
    game can't count it: then the saved count, with its age.

    Alts: same faction and included characters only (Core » Your
    characters), the focus alt first, then by count. Each row: where it is
    in a fixed order (worn, bags, bank, keyring, mail, AH; only places that
    have some), the age of the row on the right (when that character was
    last seen), and a place's own age only when it differs from the row's by
    more than an hour (the bank, mostly). Ages older than "Mark alt info
    older than" (alts.staleDays) turn red - only the age, never the name or
    the count. Characters on your other accounts are tagged with the
    account's name and listed after this account's.

    Mail and auctions (Core/Mail.lua, F.AltMail:Places): "mail 20" is the
    alt's mailbox as last read there (only while its letters can still be
    there), "AH 3" its running auctions as last read at the auction house,
    and mail you sent it that it hasn't read yet is its own place with the
    send's age: "Brandy Mae: 200 (sent 5m ago, not seen)". With the alt key
    held: "mail: 50 of 73 letters read" for a partial read, and "AH ended
    (sold or returned)" for listings past their end time (never counted).
    Each follows its own setting (alts.mail, alts.mailSent, alts.tipAH).

    Compact: alts.rows rows (3), then "+N more (count)". Holding the alt
    key (alts.detailKey, Shift; F.Alts:KeyHeld) shows up to 25, grouped
    by account with when each was synced, places never read in words
    ("bank not seen yet"), what isn't counted, and the total for all your
    characters. The tooltip redraws as the key goes down or up.

    Upgrades: "Upgrade for <alt>" for gear that beats what that alt wears,
    within its level window (F.Alts:BestUpgrades). Two, then "+N more
    alts"; with the key held up to 8, and the alts it can't be sent to
    (soulbound...) as one dim line each.

    Upgrades for an item you can't send: the item's kind (bind on pickup,
    quest) or, for the one under the mouse, whether it's already soulbound
    (opts.bound, else the tooltip's own binding line).

    Drawn on GameTooltip and ItemRefTooltip only; redrawn on both.

    More lines (wave 4), each its own part with its own switch, drawn only
    when there's something to say (unknown is never yes, every alt fact
    with its age):
      have      "· has one (Unique)" on rows of alts that hold a unique
                item; "(2 hidden)" on the header when characters are left
                out; "worth 6g 30s" when the caller passes opts.worth
      banks     the account bank and guild banks, once each, outside the
                You / Alts rows (only once the client has shown them)
      set       with the key held: the set's pieces your alts hold
      upgrade   expanded: alts it beats but can't have yet ("needs Mail",
                "level 26"), "(binds when picked up)", the alt's weapon
                skill, and "Enchant first: <enchanter alt>"
      bag       "Bigger bag for: Brandy Mae (empty slot) · Kael (6 -> 10)"
      use       when YOUR "Requires" line is red: which alts can use it
      quest     "4/10 for Walord Smith (Paw Tribute)"
      open      lockboxes: which rogue alt can open it
      collect   mounts: which alts learned it (only when mounts are per
                character on this client)
      rep       turn-in items (Core/Reputation.lua R.TurnInLines)
      learn     recipes: who can learn it (only without ForeverForge
                Training, which draws its own)
      made      with the key held: "Made by: Brandy Mae (knows it)" and
                "Used by Brandy (Tailoring 120): 8 recipes"
    The item tooltip builder (Core/ItemTooltip.lua) places them as rows:
    x:alts (have, banks, set), x:altupgrade (upgrade, bag), x:altuse (use,
    quest, open, collect, rep), x:altrecipe (learn, made). A part placed
    there isn't drawn again at the bottom (tip.fgAltSkip).

    Currencies (GAP-12): a currency's tooltip lists the alts holding it,
    only for currencies saved per character (alts.tipCurrency).

    A clicked item link (ItemRefTooltip) gets a WHICH ALT? button that opens
    the Characters window on it (alts.itemDrawer).

    Settings (core): alts.enabled, alts.tooltip (a 1.x inventory.tooltip
    turned off is copied to it once), alts.rows, alts.maxExpanded,
    alts.staleDays, alts.detailKey, upgrades.altLine, alts.tipBanks,
    alts.tipSets, alts.tipBags, alts.tipUse, alts.questNeeds, alts.tipLockbox,
    alts.tipCollect, alts.repTurnIns, alts.tipRecipe, alts.tipMade,
    alts.tipCurrency, alts.itemDrawer.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local Alts = F.Alts
if not Alts then return end

local AT = {}
F.AltTooltip = AT

local ROWS = 3                 -- alt rows before "+N more" (alts.rows)
local ROWS_EXPANDED = 25       -- with the alt key held (alts.maxExpanded)
local UPGRADES = 2             -- upgrade lines before "+N more alts"
local UPGRADES_EXPANDED = 8
local HOUR = 3600

local DOT = " \194\183 "       -- " · "
local TAG_COLOR = "|cff9488C0" -- the other-account tag (as Core/Inventory.lua's gold list)
local ONLINE = "|cff40ff40"
local GOOD, BAD = "|cff40ff40", "|cffff4040"

-- Where an item can be, in the order rows list them: the count's field,
-- the word, and the part whose age it has.
local PLACES = {
    { "equip", "worn", "equip" },
    { "bags", "bags", "bags" },
    { "bank", "bank", "bank" },
    { "keys", "keyring", "keys" },
    { "mail", "mail", "mail" },
    { "ah", "AH", "ah" },
}

-- The tooltips the block draws on (the item tooltip and a clicked link's,
-- as Core/Inventory.lua's lines before 2.0), and redraws on when the alt
-- key moves. Never the comparison tooltips, another addon's or the
-- embedded reward ones.
local TIPS = { GameTooltip = true, ItemRefTooltip = true }

local WORN_FIRST, WORN_LAST = 1, 19   -- INVSLOT_HEAD .. INVSLOT_TABARD

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

local function store()
    local C = F.Config
    if not (C and C.GetStore) then return nil end
    return C:GetStore("core")
end

local function opt(path, fallback)
    local s = store()
    if not s then return fallback end
    local v = s:Get(path, fallback)
    if v == nil then return fallback end
    return v
end

--- Before 2.0 "Show items on your other characters in tooltips" was
--- inventory.tooltip. Someone who turned that off gets the new switch
--- (alts.tooltip) saved off once, so Your characters shows it the way it
--- really is; after that only alts.tooltip counts. Runs at login and on
--- the first read before it.
function AT.MigrateSetting()
    local s = store()
    if not (s and s.IsSaved) then return false end
    if s:IsSaved("alts.tooltip") or not s:IsSaved("inventory.tooltip") then return false end
    if s:Get("inventory.tooltip", true) ~= false then return false end
    s:Set("alts.tooltip", false)
    return true
end

--- "Show your characters in item tooltips" (alts.tooltip).
function AT.TooltipOn()
    local s = store()
    if not s then return true end
    AT.MigrateSetting()
    return s:Get("alts.tooltip", true) ~= false
end

-- The block's parts, in the order they're drawn, and the switch each one
-- follows (UI/AltsPage.lua; "have" is alts.tooltip).
AT.PART_ORDER = { "have", "banks", "set", "upgrade", "bag", "use", "quest", "open", "collect", "rep", "learn", "made" }
AT.PART_SETTING = {
    banks = "alts.tipBanks", set = "alts.tipSets", upgrade = "upgrades.altLine", bag = "alts.tipBags",
    use = "alts.tipUse", quest = "alts.questNeeds", open = "alts.tipLockbox", collect = "alts.tipCollect",
    rep = "alts.repTurnIns", learn = "alts.tipRecipe", made = "alts.tipMade",
}
-- The item tooltip builder's rows (Core/ItemTooltip.lua) and the parts
-- each one draws.
AT.ROW_PARTS = {
    ["x:alts"] = { "have", "banks", "set" },
    ["x:altupgrade"] = { "upgrade", "bag" },
    ["x:altuse"] = { "use", "quest", "open", "collect", "rep" },
    ["x:altrecipe"] = { "learn", "made" },
}

--- Is one part of the block switched on? (The master switch is asked
--- apart.)
function AT.PartOn(part)
    if part == "have" then return AT.TooltipOn() end
    local path = AT.PART_SETTING[part]
    if not path then return true end
    local s = store()
    if not s then return true end
    return s:Get(path, true) ~= false
end

--- The bags' alt dots (alts.pips, for ForeverForge Bags): "included",
--- "focus" or "off". "auto" (the default) is "focus" once 8 or more alts
--- are included, else "included".
function Alts:PipsMode()
    local v = opt("alts.pips", "auto")
    if v == "included" or v == "focus" or v == "off" then return v end
    local ok, list = pcall(self.List, self, {})
    local n = (ok and type(list) == "table") and #list or 0
    return n >= 8 and "focus" or "included"
end

local function count(n) return math.max(0, math.floor(tonumber(n) or 0)) end

local function hexOf(c)
    return string.format("|cff%02x%02x%02x", math.floor((c[1] or 1) * 255 + 0.5),
        math.floor((c[2] or 1) * 255 + 0.5), math.floor((c[3] or 1) * 255 + 0.5))
end

------------------------------------------------------------------- Colors

--- The block's colors: the caller's (opts.colors: label, value, dim,
--- accent, title as { r, g, b }), else the skin's tooltip roles.
local function colorsFor(opts)
    local M = F.Media
    local function role(name, r, g, b)
        if M and M.TipRGB then
            local ok, x, y, z = pcall(M.TipRGB, M, name)
            if ok and x then return { x, y, z } end
        end
        return { r, g, b }
    end
    local c = {
        label = role("tipBody", 0.6, 0.7, 0.76),
        value = role("tipTitle", 1, 1, 1),
        dim = role("tipMuted", 0.53, 0.65, 0.71),
        accent = role("tipAccent", 0.31, 0.84, 0.82),
        title = role("tipBody", 0.6, 0.7, 0.76),
    }
    local mine = type(opts) == "table" and type(opts.colors) == "table" and opts.colors or nil
    if mine then
        for k in pairs(c) do
            local x = mine[k]
            if type(x) == "table" and tonumber(x[1] or x.r) then
                c[k] = { x[1] or x.r, x[2] or x.g, x[3] or x.b }
            end
        end
        if not mine.title and mine.label then c.title = c.label end
    end
    return c
end

------------------------------------------------------------------- Ages

--- When stamp `t` was, as short text ("6d", "~2h" for an estimate), red
--- when it's older than alts.staleDays, else in `dim`.
local function ageText(t, state, dim)
    if type(t) ~= "number" then return nil end
    local text = Alts:Ago(t, true)
    if state == "est" then text = "~" .. text end
    local hex = dim and hexOf(dim) or ""
    if Alts:IsStale(t) then
        local _, _, _, red = Alts:AgeColor(t)
        hex = red
    end
    return hex .. text .. "|r"
end

--- Mail sent at `at` that its alt hasn't read yet: "5m ago, not seen", the
--- age red when stale, the rest back in `label`.
local function sentText(at, c)
    local short = Alts:Ago(at, true)
    local text = (short == "now") and "just now" or (short .. " ago")
    local hex = hexOf(c.dim)
    if Alts:IsStale(at) then
        local _, _, _, red = Alts:AgeColor(at)
        hex = red
    end
    return hex .. text .. "|r" .. hexOf(c.label) .. ", not seen"
end

------------------------------------------------------------------ Names

local function className(class)
    if type(class) ~= "string" then return nil end
    local names = _G.LOCALIZED_CLASS_NAMES_MALE
    local n = type(names) == "table" and names[class]
    if type(n) == "string" and n ~= "" then return n end
    return class:sub(1, 1) .. class:sub(2):lower()
end

-- The linked accounts: who's online on each, and when each last synced.
local function accountsInfo()
    local out = {}
    local ACC = F.Accounts
    if not (ACC and ACC.List) then return out end
    for _, l in ipairs(call(ACC.List, ACC) or {}) do
        if type(l) == "table" and l.name then
            out[l.name] = { online = type(l.online) == "string" and l.online:lower() or nil, updated = l.updated }
        end
    end
    return out
end

--- "Brandy Mae (Bank)" in the class color, with the account tag when it's
--- on another account.
local function rowName(e)
    local name = Alts:Name(e.key) or tostring(e.name or e.key)
    if e.account then name = name .. " " .. TAG_COLOR .. "[" .. e.account .. "]|r" end
    return name
end

------------------------------------------------------------- The rows

--- One alt's row: left text, right text (its age) and whether something in
--- it was never read (for the hint).
local function altRow(e, c, expanded, indent, accounts, unique)
    local seenSecs, seenState = Alts:Age(e.key, "seen")
    local seenAt = seenSecs and (F.Now() - seenSecs) or nil

    local parts = {}
    for _, p in ipairs(PLACES) do
        local n = count(e[p[1]])
        if n > 0 then
            local secs, state = Alts:Age(e.key, p[3])
            local at = secs and (F.Now() - secs) or nil
            local age
            if at and (not seenAt or math.abs(at - seenAt) > HOUR) then age = ageText(at, state, c.dim) end
            parts[#parts + 1] = { word = p[2], n = n, age = age }
        end
    end
    -- Mail you sent it that it hasn't read: always with the send's age.
    if count(e.sent) > 0 and e.sentAt then
        parts[#parts + 1] = { word = "sent", n = count(e.sent), sent = sentText(e.sentAt, c) }
    end

    local hexL, hexV = hexOf(c.label), hexOf(c.value)
    local where
    if #parts == 1 then
        local p = parts[1]
        if p.sent then
            where = hexL .. "(sent " .. p.sent .. ")|r"
        else
            where = hexL .. "(" .. p.word .. (p.age and (" " .. p.age .. hexL) or "") .. ")|r"
        end
    elseif #parts > 1 then
        local list = {}
        for _, p in ipairs(parts) do
            if p.sent then
                list[#list + 1] = "sent " .. p.n .. " " .. p.sent
            else
                list[#list + 1] = p.word .. " " .. p.n .. (p.age and (" " .. p.age .. hexL) or "")
            end
        end
        where = hexL .. "(" .. table.concat(list, DOT) .. ")|r"
    end

    local left = indent .. rowName(e) .. hexL .. ":|r " .. hexV .. count(e.total) .. "|r"
        .. (where and (" " .. where) or "")

    -- Notes: the places never read (in words, never as a 0), counts only
    -- (an older sync), online on its account, can't be mailed.
    local notes, behind = {}, false
    -- A unique item: this alt can't take another one.
    if unique and count(e.total) > 0 then notes[#notes + 1] = "has one (Unique)" end
    for _, src in ipairs({ "bags", "bank" }) do
        local _, state = Alts:Age(e.key, src)
        if state == "never" and count(e[src]) == 0 then
            behind = true
            if expanded then notes[#notes + 1] = src .. " not seen yet" end
        end
    end
    if e.countsOnly then
        behind = true
        if expanded then notes[#notes + 1] = "counts only" end
    end
    -- Mail read in part (the client shows 50 letters), auctions past their
    -- end time (sold or back in the mail: never counted).
    if type(e.mailPartial) == "table" and count(e.mail) > 0 then
        behind = true
        if expanded and e.mailPartial[1] and e.mailPartial[2] then
            notes[#notes + 1] = "mail: " .. count(e.mailPartial[1]) .. " of " .. count(e.mailPartial[2]) .. " letters read"
        end
    end
    if count(e.ahEnded) > 0 then
        behind = true
        if expanded then notes[#notes + 1] = "AH ended (sold or returned)" end
    end
    if e.account and accounts[e.account] and accounts[e.account].online
        and accounts[e.account].online == tostring(e.name or ""):lower() then
        notes[#notes + 1] = ONLINE .. "online|r"
    end
    if expanded and e.mailable == false and e.reason and e.reason ~= "self" then
        notes[#notes + 1] = Alts.REASON_TEXT[e.reason] or e.reason
    end
    if #notes > 0 then left = left .. hexOf(c.dim) .. DOT .. table.concat(notes, DOT) .. "|r" end

    local right = seenSecs and ageText(seenAt, seenState, c.dim) or nil
    return left, right, behind
end

--- The rows in order: the focus alt first, then by count. Expanded: this
--- account's characters, then each linked account's together.
local function sortRows(list, focus, grouped)
    table.sort(list, function(a, b)
        if focus and (a.key == focus) ~= (b.key == focus) then return a.key == focus end
        if grouped and (a.account ~= nil) ~= (b.account ~= nil) then return a.account == nil end
        if grouped and a.account and b.account and a.account ~= b.account then return a.account < b.account end
        if a.total ~= b.total then return a.total > b.total end
        return tostring(a.name) < tostring(b.name)
    end)
end

------------------------------------------------------------- Upgrades

local function deltaText(deltas)
    local out = {}
    for _, d in ipairs(deltas or {}) do
        local v = tonumber(d.delta) or 0
        if math.abs(v) > 0.001 then
            local num = (math.abs(v - math.floor(v)) > 0.001) and string.format("%+.1f", v) or string.format("%+d", v)
            out[#out + 1] = (v > 0 and GOOD or BAD) .. num .. (d.short and d.short ~= "" and (" " .. d.short) or "") .. "|r"
        end
    end
    return table.concat(out, " | ")
end

local function isGear(link)
    local loc
    if C_Item and C_Item.GetItemInfoInstant then
        local ok, _, _, _, equipLoc = pcall(C_Item.GetItemInfoInstant, link)
        if ok then loc = equipLoc end
    end
    if loc == nil and F.API and F.API.GetItemInfo then
        local ok, name, _, _, _, _, _, _, _, equipLoc = pcall(F.API.GetItemInfo, link)
        if ok and name then loc = equipLoc end
    end
    return type(loc) == "string" and loc ~= "" and loc ~= "INVTYPE_NON_EQUIP_IGNORE" and loc ~= "INVTYPE_BAG"
        and loc ~= "INVTYPE_QUIVER"
end

-- The item's kind in the game's words ("Mail", "Maces") and class ID.
local function itemSub(link)
    if not (C_Item and C_Item.GetItemInfoInstant) then return nil end
    local ok, _, _, sub, _, _, classID = pcall(C_Item.GetItemInfoInstant, link)
    if ok and type(sub) == "string" and sub ~= "" then return sub, classID end
    return nil, ok and classID or nil
end

--- Why an alt the item beats can't wear it yet, in words ("needs Mail",
--- "needs level 26 (now 24)"), or nil.
local function blockedText(e, link, v)
    if e.blocked == "level" then
        local ok, name, _, _, _, req = pcall(F.API.GetItemInfo, link)
        req = ok and name and tonumber(req) or nil
        if not req then return "a higher level" end
        return "needs level " .. req .. (v.level and (" (now " .. tostring(v.level) .. ")") or "")
    elseif e.blocked == "armor" then
        local sub = itemSub(link)
        return sub and ("needs " .. sub) or "can't wear that armor"
    elseif e.blocked == "weapon" then
        local sub = itemSub(link)
        return sub and ("needs " .. sub .. " skill") or "can't use that weapon"
    elseif e.blocked == "class" then
        return "not for its class"
    end
    return nil
end

--- Why the item can't be sent to an alt, in words: "binds when picked
--- up" for bind-on-pickup loot, "soulbound, can't send" for a bound copy.
local function reachText(why, detail)
    if why == "soulbound" and detail == "pickup" then
        return (Alts.REASON_TEXT and Alts.REASON_TEXT.pickup) or "binds when picked up"
    end
    local text = (Alts.REASON_TEXT and Alts.REASON_TEXT[why]) or why or "can't send"
    if why == "soulbound" or why == "quest" then text = text .. ", can't send" end
    return text
end

-- Bind on equip, not yet bound (an enchant goes on before it binds).
local function unboundBoE(link, bound)
    if bound or not (F.API and F.API.GetItemInfo) then return false end
    local ok, name, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(F.API.GetItemInfo, link)
    return ok and name and bindType == 2 or false
end

--- "Enchant first: Brandy Mae (Enchanting 142) knows Enchant Bracer -
--- Minor Stamina" (plan GAP-03): for unbound bind-on-equip gear that's an
--- upgrade for an alt, the enchanters among your characters.
local function enchantLine(out, link, c)
    if not Alts.EnchantersFor then return end
    local ok, list = pcall(Alts.EnchantersFor, Alts, link, { includeMe = true })
    if not ok or type(list) ~= "table" or #list == 0 then return end
    local me = Alts:Me()
    local e = list[1]
    local who = e.key == me and "You" or Alts:Name(e.key)
    local what = e.enchants and e.enchants[1] or "an enchant for it"
    local more = (e.enchants and #e.enchants > 1) and (" +" .. (#e.enchants - 1)) or ""
    local left = hexOf(c.label) .. "Enchant first:|r " .. who
        .. hexOf(c.dim) .. (e.skill and (" (Enchanting " .. e.skill .. ")") or "") .. "|r "
        .. hexOf(c.label) .. (e.key == me and "know " or "knows ") .. what .. more .. "|r"
    if #list > 1 then left = left .. hexOf(c.dim) .. DOT .. "+" .. (#list - 1) .. " more|r" end
    local right = (e.key ~= me and type(e.at) == "number") and ageText(e.at, nil, c.dim) or nil
    out[#out + 1] = { left, right, c.label, c.dim }
end

--- "Upgrade for ..." lines into `out`; returns whether some wait behind
--- the alt key. bound: this copy is already soulbound (a bind-on-equip
--- piece you wore), so no alt can get it whatever its kind. Expanded: the
--- alts it beats but can't have (sent, worn or not yet - with why), the
--- alt's weapon skill, and who can enchant it first.
local function upgradeLines(out, link, c, expanded, keyName, bound)
    if not (link and opt("upgrades.altLine", true) ~= false) then return false end
    if not isGear(link) then return false end
    local list = Alts:BestUpgrades(link, { reach = false })
    local me = Alts:Me()
    local reach, cant, listed = {}, {}, {}
    for _, u in ipairs(list) do
        listed[u.key] = true
        local ok, why, detail = Alts:CanReach(me, u.key, bound and { link = link, bound = true } or link)
        if ok == true then reach[#reach + 1] = u
        elseif ok == false then cant[#cant + 1] = { u = u, why = why, detail = detail } end
    end
    -- Alts it would beat but can't wear (yet): only behind the key.
    local blocked = {}
    if Alts.UpgradeCandidates then
        local okC, cands = pcall(Alts.UpgradeCandidates, Alts, link)
        for _, e in ipairs(okC and type(cands) == "table" and cands or {}) do
            if not listed[e.key] and e.verdict ~= "up" and e.blocked then blocked[#blocked + 1] = e end
        end
    end
    if #list == 0 and #blocked == 0 then return false end
    local hexL, hexD = hexOf(c.label), hexOf(c.dim)
    local cap = expanded and UPGRADES_EXPANDED or UPGRADES
    local sub = expanded and itemSub(link) or nil
    local shown = 0
    for _, u in ipairs(reach) do
        if shown >= cap then break end
        shown = shown + 1
        local r = u.result or {}
        local v = Alts:Get(u.key) or {}
        local who = Alts:Name(u.key)
        local cls = className(v.class)
        local tag = (cls or v.level) and (" (" .. (cls or "") .. ((cls and v.level) and " " or "") .. tostring(v.level or "") .. ")") or ""
        local left = hexL .. "Upgrade for|r " .. who .. hexL .. tag .. ":|r " .. deltaText(r.deltas)
        if (tonumber(r.later) or 0) > 0 and r.reqLevel then
            left = left .. hexD .. DOT .. "at " .. r.reqLevel .. " (now " .. tostring(v.level or "?") .. ")|r"
        end
        -- Its skill with this kind of weapon, while it's still short of
        -- the most it can have (plan GEAR-08).
        if expanded and Alts.WeaponSkill then
            local okS, rank, max = pcall(Alts.WeaponSkill, Alts, u.key, link)
            if okS and rank and max and rank < max then
                left = left .. hexD .. DOT .. (sub or "skill") .. " " .. rank .. "/" .. max .. "|r"
            end
        end
        local secs, state = Alts:Age(u.key, "equip")
        local right = secs and (hexD .. "gear|r " .. ageText(F.Now() - secs, state, c.dim)) or nil
        out[#out + 1] = { left, right, c.label, c.dim }
    end
    local more = #reach - shown
    local behind = more > 0 or ((#cant > 0 or #blocked > 0) and not expanded)
    if expanded then
        for _, x in ipairs(cant) do
            if shown >= cap then more = more + 1
            else
                shown = shown + 1
                out[#out + 1] = { hexD .. "Better for " .. Alts:Name(x.u.key, { plain = true }) .. " - "
                    .. reachText(x.why, x.detail) .. "|r", nil, c.dim }
            end
        end
        for _, e in ipairs(blocked) do
            local v = Alts:Get(e.key) or {}
            local why = blockedText(e, link, v)
            if e.unreachable then why = (why and (why .. ", ") or "") .. reachText(e.unreachable, e.reachDetail) end
            if why then
                if shown >= cap then more = more + 1
                else
                    shown = shown + 1
                    local secs, state = Alts:Age(e.key, "equip")
                    out[#out + 1] = { hexD .. "Better for " .. Alts:Name(e.key, { plain = true }) .. " - " .. why .. "|r",
                        secs and (hexD .. "gear|r " .. ageText(F.Now() - secs, state, c.dim)) or nil, c.dim, c.dim }
                end
            end
        end
        if #reach > 0 and unboundBoE(link, bound) then enchantLine(out, link, c) end
    end
    if more > 0 then
        local text = "+" .. more .. " more " .. (more == 1 and "alt" or "alts")
        if not expanded and keyName then text = text .. DOT .. keyName .. " for all" end
        out[#out + 1] = { hexD .. text .. "|r", nil, c.dim }
    end
    return behind
end

--------------------------------------------------------- More lines

-- Each part below: fn(ctx) adds its lines to ctx.out and returns whether
-- something waits behind the alt key. ctx: id, item, link, c (colors),
-- expanded, keyName (nil when the key is Always), tip, bound, opts.

local MORE_ROWS = 2            -- each extra part's lines before "+N more"
local MORE_ROWS_EXPANDED = 8

local uniqueCache = {}

local function plainStr(v)
    return type(v) == "string" and not (issecretvalue and issecretvalue(v)) and v or nil
end

-- How many of item `id` you're wearing now (rings and trinkets can be two).
local function wornNow(id)
    if type(_G.GetInventoryItemID) ~= "function" then return 0 end
    local n = 0
    for slot = WORN_FIRST, WORN_LAST do
        if call(_G.GetInventoryItemID, "player", slot) == id then n = n + 1 end
    end
    return n
end

--- Is it a unique item (one per character)? true / false; nil while the
--- client can't tell yet.
function AT.IsUnique(id)
    if type(id) ~= "number" then return nil end
    local hit = uniqueCache[id]
    if hit ~= nil then return hit end
    local yes
    if C_Item and C_Item.GetItemUniquenessByID then
        local ok, unique = pcall(C_Item.GetItemUniquenessByID, id)
        if ok and unique ~= nil then yes = unique and true or false end
    end
    if yes == nil and C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local data = call(C_TooltipInfo.GetItemByID, id)
        if type(data) == "table" and type(data.lines) == "table" then
            yes = false
            local one, multi = _G.ITEM_UNIQUE, _G.ITEM_UNIQUE_MULTIPLE
            local pat = type(multi) == "string" and ("^" .. multi:gsub("%(", "%%("):gsub("%)", "%%)"):gsub("%%d", "%%d+") .. "$") or nil
            for _, l in ipairs(data.lines) do
                local t = type(l) == "table" and plainStr(l.leftText) or nil
                if t and (t == one or (pat and t:match(pat))) then yes = true break end
            end
        end
    end
    if yes ~= nil then uniqueCache[id] = yes end
    return yes
end

local function addMore(ctx, n, word)
    if n <= 0 then return false end
    local text = "+" .. n .. " more" .. (word and (" " .. word) or "")
    if not ctx.expanded and ctx.keyName then text = text .. DOT .. ctx.keyName .. " for all" end
    ctx.out[#ctx.out + 1] = { ctx.indent .. hexOf(ctx.c.dim) .. text .. "|r", nil, ctx.c.dim }
    return not ctx.expanded
end

local function rowCap(ctx) return ctx.expanded and MORE_ROWS_EXPANDED or MORE_ROWS end

local function money(copper)
    copper = math.floor(tonumber(copper) or 0)
    local M = F.Media
    if M and M.FormatMoney then
        local ok, s = pcall(M.FormatMoney, M, copper)
        if ok and type(s) == "string" then return s end
    end
    if _G.GetCoinTextureString then
        local ok, s = pcall(_G.GetCoinTextureString, copper)
        if ok and type(s) == "string" then return s end
    end
    local g, s, cp = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if g > 0 then return g .. "g " .. s .. "s" end
    if s > 0 then return s .. "s " .. cp .. "c" end
    return cp .. "c"
end
AT.Money = money

local PART = {}

-- The account bank and your guild banks (plan GAP-18/19): one line each,
-- outside the You / Alts rows, only once the client has shown them.
PART.banks = function(ctx)
    local hexL, hexV = hexOf(ctx.c.label), hexOf(ctx.c.value)
    if Alts.AccountBank then
        local okB, n, at = pcall(Alts.AccountBank, Alts, ctx.id)
        if okB and (tonumber(n) or 0) > 0 then
            ctx.out[#ctx.out + 1] = { hexL .. "Account bank:|r " .. hexV .. count(n) .. "|r",
                type(at) == "number" and ageText(at, nil, ctx.c.dim) or nil, ctx.c.label, ctx.c.dim }
        end
    end
    if Alts.GuildBanks then
        local okG, list = pcall(Alts.GuildBanks, Alts, ctx.id)
        for _, g in ipairs(okG and type(list) == "table" and list or {}) do
            local tabs = (tonumber(g.numTabs) and tonumber(g.tabs) and g.tabs < g.numTabs)
                and (hexOf(ctx.c.dim) .. DOT .. g.tabs .. " of " .. g.numTabs .. " tabs seen|r") or ""
            ctx.out[#ctx.out + 1] = { hexL .. "Guild bank" .. (g.guild and (" (" .. tostring(g.guild) .. ")") or "") .. ":|r "
                .. hexV .. count(g.n) .. "|r" .. tabs,
                type(g.at) == "number" and ageText(g.at, nil, ctx.c.dim) or nil, ctx.c.label, ctx.c.dim }
        end
    end
    return false
end

-- The set's other pieces your alts hold (plan GAP-04), with the key held:
-- "Set: you have 2 of 5" and "Brandy Mae: Defias Gloves (bank)". Only when
-- the client lists the set's pieces.
PART.set = function(ctx)
    if not (ctx.link and C_LootJournal and C_LootJournal.GetItemSetItems and F.API and F.API.GetItemInfo) then return false end
    local ok, name, _, _, _, _, _, _, _, _, _, _, _, _, _, _, setID = pcall(F.API.GetItemInfo, ctx.link)
    setID = ok and name and tonumber(setID) or nil
    if not setID or setID <= 0 then return false end
    if not ctx.expanded then return true end
    local pieces = call(C_LootJournal.GetItemSetItems, setID)
    if type(pieces) ~= "table" or #pieces == 0 then return false end
    local mine, holders = 0, {}
    for _, p in ipairs(pieces) do
        local pid = type(p) == "table" and tonumber(p.itemID) or nil
        if pid then
            local n = C_Item and C_Item.GetItemCount and count(call(C_Item.GetItemCount, pid, true)) or 0
            if n == 0 then n = wornNow(pid) end
            if n > 0 then
                mine = mine + 1
            else
                local w = Alts:Who(pid)
                for _, e in ipairs(w.alts or {}) do
                    if count(e.total) > 0 then
                        holders[#holders + 1] = { key = e.key, id = pid, e = e }
                        break
                    end
                end
            end
        end
    end
    local hexL, hexD = hexOf(ctx.c.label), hexOf(ctx.c.dim)
    ctx.out[#ctx.out + 1] = { hexL .. "Set: you have " .. mine .. " of " .. #pieces .. "|r"
        .. (#holders > 0 and (hexD .. DOT .. "alts hold " .. #holders .. " more|r") or ""), nil, ctx.c.label }
    for i, h in ipairs(holders) do
        if i > MORE_ROWS_EXPANDED then break end
        local okN, pname = pcall(F.API.GetItemInfo, h.id)
        local where = {}
        for _, p in ipairs(PLACES) do
            if count(h.e[p[1]]) > 0 then where[#where + 1] = p[2] end
        end
        local secs, state = Alts:Age(h.key, "seen")
        ctx.out[#ctx.out + 1] = { ctx.indent .. Alts:Name(h.key) .. hexL .. ": " .. ((okN and pname) or ("item " .. h.id))
            .. (#where > 0 and (" (" .. table.concat(where, DOT) .. ")") or "") .. "|r",
            secs and ageText(F.Now() - secs, state, ctx.c.dim) or nil, ctx.c.label, ctx.c.dim }
    end
    return false
end

-- "Bigger bag for: Brandy Mae (empty slot) · Kael (6 -> 10)" (plan GEAR-07).
PART.bag = function(ctx)
    if not Alts.BiggerBagFor then return false end
    local ok, list = pcall(Alts.BiggerBagFor, Alts, ctx.link or ctx.id)
    if not ok or type(list) ~= "table" or #list == 0 then return false end
    local parts, oldest = {}, nil
    local n = math.min(#list, ctx.expanded and 5 or 2)
    for i = 1, n do
        local e = list[i]
        local what = e.from == 0 and "empty slot" or (e.from .. " -> " .. e.to)
        if e.where == "bank" then what = what .. ", bank" end
        parts[#parts + 1] = Alts:Name(e.key) .. hexOf(ctx.c.dim) .. " (" .. what .. ")|r"
        if type(e.at) == "number" and (not oldest or e.at < oldest) then oldest = e.at end
    end
    local left = hexOf(ctx.c.label) .. "Bigger bag for:|r " .. table.concat(parts, hexOf(ctx.c.dim) .. DOT .. "|r")
    if #list > n then
        left = left .. hexOf(ctx.c.dim) .. DOT .. "+" .. (#list - n)
            .. ((not ctx.expanded and ctx.keyName) and (DOT .. ctx.keyName .. " for all") or "") .. "|r"
    end
    ctx.out[#ctx.out + 1] = { left, oldest and (hexOf(ctx.c.dim) .. "bags|r " .. ageText(oldest, nil, ctx.c.dim)) or nil,
        ctx.c.label, ctx.c.dim }
    return #list > n and not ctx.expanded
end

local LT = (Enum and Enum.TooltipDataLineType) or {}

local function isRed(c)
    if type(c) ~= "table" then return false end
    local r, g, b = c.r or c[1], c.g or c[2], c.b or c[3]
    return type(r) == "number" and r > 0.85 and (g or 1) < 0.35 and (b or 1) < 0.35
end

--- Is the tooltip's own "Requires ..." line red (you don't meet it)? true
--- / false; nil when the tooltip has no line data to tell.
local function requiresUnmet(tip)
    local data = tip and type(tip.GetTooltipData) == "function" and call(tip.GetTooltipData, tip) or nil
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    local IT = F.ItemTooltip
    for _, l in ipairs(data.lines) do
        if type(l) == "table" and (isRed(l.leftColor) or isRed(l.rightColor)) then
            local req = (LT.UsageRequirement and l.type == LT.UsageRequirement)
                or (IT and IT.KindOf and call(IT.KindOf, l) == "requires")
            -- A client without the game's text templates: the English words.
            if not req and not _G.ITEM_MIN_LEVEL then
                local t = plainStr(l.leftText)
                req = t ~= nil and (t:find("^Requires ") or t:find("^Classes: ")) ~= nil
            end
            if req then return true end
        end
    end
    return false
end
AT.RequiresUnmet = requiresUnmet

local UNKNOWN_WORDS = {
    class = "class unknown", level = "level unknown", prof = "armor skill unknown", skill = "profession skill unknown",
}

-- When YOUR "Requires" line is red: which alts can use it (plan TIP-06),
-- "Brandy Mae can use this (27 · 2d)", or "Kael meets the level (armor
-- skill unknown)" when part of it can't be told.
PART.use = function(ctx)
    if not (Alts.UseCheck and ctx.link) then return false end
    local unmet = requiresUnmet(ctx.tip)
    if unmet == nil then
        local ok, mine = pcall(Alts.UseCheck, Alts, Alts:Me(), ctx.link)
        unmet = ok and type(mine) == "table" and mine.verdict == "no"
    end
    if not unmet then return false end
    -- Nothing an alt can be sent: bound, bind on pickup, a quest item.
    if ctx.bound then return false end
    local okB, bname, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(F.API.GetItemInfo, ctx.link)
    if not (okB and bname) or bindType == 1 or bindType == 4 then return false end
    local yes, partial = {}, {}
    for _, row in ipairs(Alts:List({})) do
        local ok, u = pcall(Alts.UseCheck, Alts, row.key, ctx.link)
        if ok and type(u) == "table" then
            if u.verdict == "yes" then yes[#yes + 1] = { row = row, u = u }
            elseif u.verdict == "partial" then partial[#partial + 1] = { row = row, u = u } end
        end
    end
    local hexL, hexD = hexOf(ctx.c.label), hexOf(ctx.c.dim)
    local shown, max = 0, rowCap(ctx)
    for _, x in ipairs(yes) do
        if shown >= max then break end
        shown = shown + 1
        local lvl = tonumber(x.row.level)
        ctx.out[#ctx.out + 1] = { Alts:Name(x.row.key) .. hexL .. " can use this|r" .. (lvl and (hexD .. " (" .. lvl .. ")|r") or ""),
            type(x.u.at) == "number" and ageText(x.u.at, nil, ctx.c.dim) or nil, ctx.c.label, ctx.c.dim }
    end
    for _, x in ipairs(partial) do
        if shown >= max then break end
        shown = shown + 1
        local met = x.u.level == "yes" and "meets the level" or (x.u.class == "yes" and "is the right class" or "may use this")
        ctx.out[#ctx.out + 1] = { Alts:Name(x.row.key) .. hexL .. " " .. met .. "|r"
            .. hexD .. " (" .. (UNKNOWN_WORDS[x.u.reason] or "not all known") .. ")|r",
            type(x.u.at) == "number" and ageText(x.u.at, nil, ctx.c.dim) or nil, ctx.c.label, ctx.c.dim }
    end
    return addMore(ctx, #yes + #partial - shown, "alts")
end

-- Your alts' open quests that need it (plan BAGS-08): "4/10 for Walord
-- Smith (Paw Tribute)".
PART.quest = function(ctx)
    if not Alts.QuestNeeds then return false end
    local ok, list = pcall(Alts.QuestNeeds, Alts, ctx.id)
    if not ok or type(list) ~= "table" or #list == 0 then return false end
    local hexL, hexD = hexOf(ctx.c.label), hexOf(ctx.c.dim)
    local max = rowCap(ctx)
    for i, q in ipairs(list) do
        if i > max then break end
        local n = (q.have and q.need) and (q.have .. "/" .. q.need .. " ") or ""
        ctx.out[#ctx.out + 1] = { hexL .. "Quest: " .. n .. "for|r " .. Alts:Name(q.key)
            .. (q.title and (hexD .. " (" .. tostring(q.title) .. ")|r") or ""),
            type(q.at) == "number" and ageText(q.at, nil, ctx.c.dim) or nil, ctx.c.label, ctx.c.dim }
    end
    return addMore(ctx, #list - max, #list - max == 1 and "quest" or "quests")
end

-- Lockboxes (plan TIP-08): "Brandy Mae (Lockpicking 85) can open this
-- (needs 70)".
PART.open = function(ctx)
    if not Alts.Openers then return false end
    local ok, list = pcall(Alts.Openers, Alts, ctx.id)
    if not ok or type(list) ~= "table" or #list == 0 then return false end
    local hexL, hexD = hexOf(ctx.c.label), hexOf(ctx.c.dim)
    local max = rowCap(ctx)
    for i, e in ipairs(list) do
        if i > max then break end
        local verb = e.can and " can open this" or " can't open this yet"
        ctx.out[#ctx.out + 1] = { Alts:Name(e.key) .. hexD .. " (Lockpicking " .. tostring(e.rank) .. ")|r"
            .. hexL .. verb .. "|r" .. hexD .. " (needs " .. tostring(e.need) .. ")|r",
            type(e.at) == "number" and ageText(e.at, nil, ctx.c.dim) or nil, ctx.c.label, ctx.c.dim }
    end
    return addMore(ctx, #list - max, "alts")
end

-- Mounts (plan GAP-13): which alts learned it - only when this client keeps
-- mounts per character (F.Alts:CollectionScope says so).
PART.collect = function(ctx)
    local MJ = C_MountJournal
    if not (MJ and MJ.GetMountFromItem and Alts.MountOwners and Alts.CollectionScope) then return false end
    if call(Alts.CollectionScope, Alts, "mounts") ~= "character" then return false end
    local mountID = call(MJ.GetMountFromItem, ctx.id)
    if not tonumber(mountID) then return false end
    local owners = call(Alts.MountOwners, Alts, mountID)
    if type(owners) ~= "table" then owners = {} end
    -- Unknown is never "no": count the alts whose mounts were read, and the
    -- oldest read for the age.
    local read, oldest = 0, nil
    local rows = Alts.List and call(Alts.List, Alts, {})
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local v = row.key and Alts.Get and call(Alts.Get, Alts, row.key)
        if type(v) == "table" and type(v.mounts) == "string" then
            read = read + 1
            local at = type(v.at) == "table" and v.at.mounts or nil
            if type(at) == "number" and (not oldest or at < oldest) then oldest = at end
        end
    end
    for _, o in ipairs(owners) do
        if type(o.at) == "number" and (not oldest or o.at < oldest) then oldest = o.at end
    end
    if #owners == 0 and read == 0 then return false end
    local hexL, hexD = hexOf(ctx.c.label), hexOf(ctx.c.dim)
    local names = {}
    for i, o in ipairs(owners) do
        if i > 4 then names[#names + 1] = "+" .. (#owners - 4) break end
        names[#names + 1] = Alts:Name(o.key)
    end
    ctx.out[#ctx.out + 1] = { hexL .. "Learned by:|r " .. (#names > 0 and table.concat(names, hexD .. DOT .. "|r")
        or (hexD .. "none of the " .. read .. (read == 1 and " alt" or " alts") .. " read|r")),
        oldest and ageText(oldest, nil, ctx.c.dim) or nil, ctx.c.label, ctx.c.dim }
    return false
end

-- Turn-in items (plan WORLD-12): "Turn-in for Argent Dawn", then "You:
-- Friendly 1,200/6,000 (needs it)" and "Alts: Brandy Mae Exalted (no use)
-- · 4d" - Core/Reputation.lua's R.TurnInLines (its curated table; it reads
-- alts.repTurnIns itself).
PART.rep = function(ctx)
    local R = F.Reputation
    if not (R and R.TurnInLines) then return false end
    local ok, list = pcall(R.TurnInLines, ctx.id, { max = ctx.expanded and 4 or 2, alts = ctx.expanded and 8 or 3 })
    if not ok or type(list) ~= "table" then return false end
    local hexL = hexOf(ctx.c.label)
    for _, e in ipairs(list) do
        if type(e) == "table" and (e.youText or e.altText) then
            ctx.out[#ctx.out + 1] = { hexL .. tostring(e.title or "Turn-in") .. "|r", nil, ctx.c.label }
            if e.youText then ctx.out[#ctx.out + 1] = { ctx.indent .. hexOf(ctx.c.accent) .. e.youText .. "|r", nil, ctx.c.accent } end
            if e.altText then ctx.out[#ctx.out + 1] = { ctx.indent .. hexL .. e.altText .. "|r", nil, ctx.c.label } end
        end
    end
    return false
end

-- Recipes: who can learn it. ForeverForge Training draws its own recipe
-- lines, so only without it.
PART.learn = function(ctx)
    if type(_G.ForeverForgeTraining) == "table" or not Alts.LearnersFor then return false end
    local ok, list = pcall(Alts.LearnersFor, Alts, ctx.id)
    if not ok or type(list) ~= "table" or #list == 0 then return false end
    local hexL, hexD = hexOf(ctx.c.label), hexOf(ctx.c.dim)
    local max = rowCap(ctx)
    for i, e in ipairs(list) do
        if i > max then break end
        local verb = e.state == "can" and "can learn this" or "has the skill"
        ctx.out[#ctx.out + 1] = { Alts:Name(e.key) .. hexL .. " " .. verb .. "|r"
            .. hexD .. " (" .. tostring(e.profession or "") .. " " .. tostring(e.skill or "?") .. ")|r",
            type(e.at) == "number" and ageText(e.at, nil, ctx.c.dim) or nil, ctx.c.label, ctx.c.dim }
    end
    return addMore(ctx, #list - max, "alts")
end

-- With the key held (plan PROF-08, PROF-13): who of your characters can
-- make it ("Made by: Brandy Mae (knows it)", from the recipes Training
-- saved) and the crafters whose recipes use it ("Used by Brandy
-- (Tailoring 120)").
PART.made = function(ctx)
    local AF = F.AltsFind
    local any = false
    if not ctx.expanded then
        -- Only say there's something behind the key when there is: a
        -- cached lookup (AF:Makes), never the catalog walk on each hover.
        if AF and AF.Makes then
            local okR, made = pcall(AF.Makes, AF, ctx.id)
            if okR and made then any = true end
        end
        if not any and Alts.CraftersFor then
            local okC, list = pcall(Alts.CraftersFor, Alts, ctx.id, { includeMe = true })
            if okC and type(list) == "table" and #list > 0 then any = true end
        end
        return any
    end
    local hexL, hexD = hexOf(ctx.c.label), hexOf(ctx.c.dim)
    local me = Alts:Me()
    if AF and AF.Recipes then
        local okR, list = pcall(AF.Recipes, AF, nil, ctx.id)
        local names, seen = {}, {}
        for _, r in ipairs(okR and type(list) == "table" and list or {}) do
            for _, k in ipairs(r.who and r.who.known or {}) do
                if not seen[k.key] then
                    seen[k.key] = true
                    names[#names + 1] = (k.key == me and "You" or Alts:Name(k.key))
                end
            end
        end
        if okR and type(list) == "table" and #list > 0 then
            ctx.out[#ctx.out + 1] = { hexL .. "Made by:|r " .. (#names > 0 and (table.concat(names, hexD .. DOT .. "|r") .. hexD .. " (knows it)|r")
                or (hexD .. "none of your characters knows it|r")), nil, ctx.c.label }
        end
    end
    if Alts.CraftersFor then
        local okC, list = pcall(Alts.CraftersFor, Alts, ctx.id, { includeMe = true })
        for i, e in ipairs(okC and type(list) == "table" and list or {}) do
            if i > MORE_ROWS then
                ctx.out[#ctx.out + 1] = { ctx.indent .. hexD .. "+" .. (#list - MORE_ROWS) .. " more crafters|r", nil, ctx.c.dim }
                break
            end
            local who = e.key == me and "You" or Alts:Name(e.key)
            ctx.out[#ctx.out + 1] = { hexL .. "Used by|r " .. who .. hexD .. " (" .. tostring(e.name or "?")
                .. (e.s and (" " .. e.s) or "") .. ")|r", nil, ctx.c.label }
        end
    end
    return false
end
AT.PART = PART

------------------------------------------------------------- The block

--- Should the "You" line show when nobody says (opts.you == nil)? The UI
--- module's tooltip decides while it's on (its "How many you have"), and
--- the Auction tooltip when it has the tooltip in customize mode (its own
--- You have line). Otherwise "How many you have, on every item"
--- (alts.tipYou, on by default): always, or only next to your alts' counts.
local function youDefault(tip)
    local A = _G.ForeverForgeAuction and _G.ForeverForgeAuction.Tooltip
    if A and A.Owns then
        local ok, owns = pcall(A.Owns, tip)
        if ok and owns then return false end
    end
    local R = F.Registry
    if R and R.Get and R:Get("ui") then
        local ok, s = pcall(F.Config.GetStore, F.Config, "ui")
        if ok and s and s:Get("tooltip.style", true) and s:Get("tooltip.position", "auto") ~= "none" then
            return s:Get("tooltip.itemCount", true) and true or false
        end
    end
    return opt("alts.tipYou", true) ~= false and true or "withAlts"
end

--- How many of item `id` you're wearing now (rings and trinkets can be two).
local function wornCount(id)
    if type(_G.GetInventoryItemID) ~= "function" then return nil end
    local n = 0
    for slot = WORN_FIRST, WORN_LAST do
        local wid = call(_G.GetInventoryItemID, "player", slot)
        if wid == id then n = n + 1 end
    end
    return n
end

--- Your own counts: live (the game's count takes in what you wear: that's
--- split off as "worn", the alt rows' word for it), the bank when the game
--- can count it, else the saved bank with its age. The line (nil when you
--- have none) and your total.
local function youLine(id, w, c)
    local bags, all, worn = 0, 0, 0
    local live = true
    if C_Item and C_Item.GetItemCount then
        bags = count(call(C_Item.GetItemCount, id, false))
        all = count(call(C_Item.GetItemCount, id, true))
    elseif _G.GetItemCount then
        bags = count(call(_G.GetItemCount, id, false))
        all = count(call(_G.GetItemCount, id, true))
    else
        live = false
        bags = count(w.you.bags) + count(w.you.keys)
        worn = count(w.you.equip)
        all = bags
    end
    local bank, bankAge = math.max(0, all - bags), nil
    if live then
        worn = math.min(bags, wornCount(id) or count(w.you.equip))
        bags = bags - worn
    end
    local INV = F.Inventory
    local open = INV and INV.IsBankOpen and INV:IsBankOpen()
    if bank == 0 and not open and count(w.you.bank) > 0 then
        bank = count(w.you.bank)
        local secs, state = Alts:Age(Alts:Me(), "bank")
        if secs and state ~= "live" then bankAge = ageText(F.Now() - secs, state, c.dim) end
    end
    local total = worn + bags + bank
    if total <= 0 then return nil, 0 end
    local hexA = hexOf(c.accent)
    -- The alt rows' order: worn, bags, bank; a lone place without its number.
    local parts = {}
    if worn > 0 then parts[#parts + 1] = { "worn", worn } end
    if bags > 0 then parts[#parts + 1] = { "bags", bags } end
    if bank > 0 then parts[#parts + 1] = { "bank", bank } end
    local where
    if #parts == 1 then
        where = "(" .. parts[1][1] .. ")"
    else
        local list = {}
        for i, p in ipairs(parts) do list[i] = p[1] .. " " .. p[2] end
        where = "(" .. table.concat(list, DOT) .. ")"
    end
    local right = bankAge and (hexOf(c.dim) .. "bank|r " .. bankAge) or nil
    return { hexA .. "You:|r " .. hexOf(c.value) .. total .. "|r " .. hexA .. where .. "|r", right, c.accent, c.dim }, total
end

--- Mail, mail sent and not seen, and auctions (Core/Mail.lua) folded into
--- Who's alt rows: counted in each row's total and in the alts' total (all
--- of it is theirs), and an alt that has the item only there gets a row.
--- The places' read stamps count for "oldest"; a send isn't a read. Returns
--- the rows (w is changed in place: Who makes it new for each call).
local function addPlaces(id, w)
    local AM = F.AltMail
    if not (AM and AM.Places) then return w.alts end
    local ok, places = pcall(AM.Places, AM, id)
    if not ok or type(places) ~= "table" then return w.alts end
    local byKey = {}
    for _, e in ipairs(w.alts) do byKey[e.key] = e end
    for key, p in pairs(places) do
        local add = count(p.mail) + count(p.sent) + count(p.ah)
        local e = byKey[key]
        if not e and add > 0 and type(p.row) == "table" then
            local r = p.row
            e = {
                key = key, name = r.name, display = r.display, bags = 0, bank = 0, keys = 0, equip = 0, total = 0,
                account = r.account, faction = r.faction, mailable = r.mailable, reason = r.reason,
                countsOnly = r.countsOnly, ages = { seen = r.seen },
            }
            w.alts[#w.alts + 1] = e
            byKey[key] = e
        end
        if e then
            e.mail, e.ah, e.sent, e.sentAt = count(p.mail), count(p.ah), count(p.sent), p.sentAt
            e.mailPartial, e.ahEnded = p.partial, count(p.ahEnded)
            e.total = count(e.total) + add
            w.altTotal = count(w.altTotal) + add
            if e.ages then e.ages.mail, e.ages.ah = p.mailAt, p.ahAt end
            if count(p.mail) > 0 and p.mailAt and (not w.oldest or p.mailAt < w.oldest) then w.oldest = p.mailAt end
            if count(p.ah) > 0 and p.ahAt and (not w.oldest or p.ahAt < w.oldest) then w.oldest = p.ahAt end
        end
    end
    return w.alts
end

--- The block's lines for an item, without drawing them: { { left, right,
--- leftColor, rightColor }, ... }, expanded (the alt key held), whether
--- the key changes what shows, and whether a part waits behind it (some,
--- like Made by, add no line until it's held). opts as DrawItemBlock's, plus
--- parts / skip: { [part] = true } to draw only some parts or leave some
--- out (AT.PART_ORDER).
function Alts:ItemBlockLines(item, opts)
    opts = opts or {}
    local out = {}
    local id = F.AltStore and F.AltStore.ItemID and F.AltStore.ItemID(item)
    if type(id) ~= "number" then return out, false, false end
    local c = colorsFor(opts)
    local keyName, alwaysKey = self:KeyName(), self:DetailKey() == "always"
    local expanded = opts.expanded
    if expanded == nil then expanded = self:KeyHeld() end
    local behind = false
    local on = self:Enabled()
    local indent = opts.indent or "  "
    local function want(part)
        if type(opts.parts) == "table" and not opts.parts[part] then return false end
        if type(opts.skip) == "table" and opts.skip[part] then return false end
        return true
    end
    local wantHave = want("have")
    local showAlts = on and AT.TooltipOn() and wantHave

    -- Who has it, and your own line: only when the "have" part is drawn
    -- (a row of other parts alone never shows them).
    local w, rows, youTotal = nil, {}, nil
    if wantHave then
        w = self:Who(id)
        if showAlts then rows = addPlaces(id, w) end
        local y
        y, youTotal = youLine(id, w, c)
        if y and (opts.you == true or (opts.you == "withAlts" and #rows > 0)) then out[#out + 1] = y end
    end

    if #rows > 0 then
        local hexT, hexD = hexOf(c.title), hexOf(c.dim)
        local list = {}
        for i, e in ipairs(rows) do list[i] = e end
        local focus = call(self.Focus, self, "items")
        sortRows(list, focus, expanded)
        local unique = AT.IsUnique(id) == true

        local chars = #list
        local head = hexT .. "Alts" .. DOT .. self:ShortNumber(w.altTotal) .. " on " .. chars
            .. (chars == 1 and " character" or " characters") .. "|r"
        -- Characters left out or on the other faction: said, never counted.
        local hiddenChars = tonumber(w.hiddenChars) or 0
        if not expanded and hiddenChars > 0 then head = head .. hexD .. " (" .. hiddenChars .. " hidden)|r" end
        -- What the alts' copies are worth (the caller's price, Auction's).
        if tonumber(opts.worth) and opts.worth > 0 and count(w.altTotal) > 0 then
            head = head .. hexD .. DOT .. "worth " .. money(opts.worth * count(w.altTotal)) .. "|r"
        end
        local oldest = w.oldest and ageText(w.oldest, nil, c.dim)
        out[#out + 1] = { head, oldest and (hexD .. "oldest|r " .. oldest) or nil, c.title, c.dim }

        local cap = expanded and math.max(1, tonumber(opt("alts.maxExpanded", ROWS_EXPANDED)) or ROWS_EXPANDED)
            or math.max(1, tonumber(opt("alts.rows", ROWS)) or ROWS)
        local accounts = accountsInfo()
        local lastAccount = false
        local shown, restCount = 0, 0
        for i, e in ipairs(list) do
            if i > cap then
                restCount = restCount + count(e.total)
            else
                -- Expanded: a header above each linked account's characters.
                if expanded and e.account and e.account ~= lastAccount and e.key ~= focus then
                    local a = accounts[e.account]
                    local synced = a and tonumber(a.updated) and ("synced " .. self:Ago(a.updated, true)) or nil
                    out[#out + 1] = { indent .. hexD .. e.account .. (synced and (DOT .. synced) or "") .. "|r", nil, c.dim }
                    lastAccount = e.account
                end
                local left, right, never = altRow(e, c, expanded, indent, accounts, unique)
                out[#out + 1] = { left, right, c.label, c.dim }
                shown = shown + 1
                if never then behind = true end
            end
        end
        local rest = #list - shown
        if rest > 0 then behind = true end
        if not expanded and (w.hiddenTotal or 0) > 0 then behind = true end

        local hint = (not expanded and not alwaysKey) and (DOT .. keyName .. " for all") or ""
        if rest > 0 then
            local text = indent .. "+" .. rest .. " more (" .. self:ShortNumber(restCount) .. ")"
            if expanded then text = text .. DOT .. "see Your characters" end
            out[#out + 1] = { hexD .. text .. (behind and hint or "") .. "|r", nil, c.dim }
        elseif behind and hint ~= "" then
            -- The hint goes at the end of the last alt line, never a row of its own.
            local last = out[#out]
            last[1] = last[1] .. hexD .. hint .. "|r"
        end

        if expanded then
            if (w.hiddenTotal or 0) > 0 then
                local on_ = hiddenChars > 0 and (" on " .. hiddenChars .. (hiddenChars == 1 and " character" or " characters")) or ""
                out[#out + 1] = { indent .. hexD .. "Not counted: " .. self:ShortNumber(w.hiddenTotal) .. on_
                    .. " (other faction or left out)|r", nil, c.dim }
            end
            local mine = youTotal or count(w.you.total)
            out[#out + 1] = { hexOf(c.label) .. "All characters: " .. hexOf(c.value) .. self:ShortNumber(mine + w.altTotal)
                .. "|r" .. hexOf(c.label) .. " (you " .. mine .. DOT .. "alts " .. w.altTotal .. ")|r", nil, c.label }
        end
    end

    -- The other parts, each with its own switch (AT.PART_SETTING).
    if on then
        local link = opts.link
        if not link and type(item) == "string" and item:find("item:", 1, true) then link = item end
        if not link and F.API and F.API.GetItemInfo then
            local ok, name, l = pcall(F.API.GetItemInfo, id)
            if ok and name then link = l end
        end
        local ctx = { id = id, item = item, link = link, c = c, expanded = expanded, out = out, indent = indent,
            keyName = (not alwaysKey) and keyName or nil, tip = opts.tip, bound = opts.bound == true, opts = opts }
        for _, part in ipairs(AT.PART_ORDER) do
            if part ~= "have" and want(part) then
                if part == "upgrade" then
                    if opts.upgrades ~= false and upgradeLines(out, link, c, expanded, ctx.keyName, ctx.bound) then
                        behind = true
                    end
                elseif PART[part] and AT.PartOn(part) then
                    local ok, more = pcall(PART[part], ctx)
                    if ok and more then behind = true end
                    if not ok and not AT.partErrored then
                        AT.partErrored = true
                        F.Errors.Caught("alt tooltip (" .. tostring(part) .. ")", more)
                    end
                end
            end
        end
    end

    -- Keyed: the alt key changes what shows. Something waits behind it, or
    -- the alt rows are there (held, they add the totals and account
    -- headers), or it's held now (letting go folds the list back up). Never
    -- when the caller fixed the view (opts.expanded).
    local keyed = opts.expanded == nil and (behind or #rows > 0 or expanded)
    return out, expanded, keyed and not alwaysKey, (behind and not alwaysKey and opts.expanded == nil) or false
end

--- 1234 -> "1,234" (plain digits under 10000).
function Alts:ShortNumber(n)
    n = count(n)
    if n < 10000 then return tostring(n) end
    local s = tostring(n)
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

------------------------------------------------------------ Drawing

-- What each tooltip's block was drawn with: { item, expanded, keyed }.
local drawn = setmetatable({}, { __mode = "k" })

local function linkOn(tip)
    if type(tip.GetItem) ~= "function" then return nil end
    local ok, _, link = pcall(tip.GetItem, tip)
    if ok and type(link) == "string" and not (issecretvalue and issecretvalue(link)) then return link end
    return nil
end

local function plainText(v)
    return type(v) == "string" and not (issecretvalue and issecretvalue(v)) and v or nil
end

--- Whether the item a tooltip shows is already soulbound: its own binding
--- line ("Soulbound"), from the tooltip's data, else its text lines, else
--- the copy itself (the data's GUID). A bind-on-equip piece you wore says
--- so here, not in its item info.
local function boundOn(tip)
    local word = _G.ITEM_SOULBOUND
    local data = type(tip.GetTooltipData) == "function" and call(tip.GetTooltipData, tip) or nil
    if type(data) == "table" then
        if word and type(data.lines) == "table" then
            for _, l in ipairs(data.lines) do
                if type(l) == "table" and plainText(l.leftText) == word then return true end
            end
        end
        local guid = plainText(data.guid)
        if guid and C_Item and C_Item.GetItemLocation and C_Item.IsBound then
            local loc = call(C_Item.GetItemLocation, guid)
            if loc and call(C_Item.IsBound, loc) then return true end
        end
    end
    local name = word and type(tip.GetName) == "function" and call(tip.GetName, tip)
    if type(name) == "string" and type(tip.NumLines) == "function" then
        for i = 2, math.min(8, tonumber(call(tip.NumLines, tip)) or 0) do
            local fs = _G[name .. "TextLeft" .. i]
            if type(fs) == "table" and fs.GetText and plainText(call(fs.GetText, fs)) == word then return true end
        end
    end
    return false
end

--- Does the block draw on this tooltip? GameTooltip and ItemRefTooltip,
--- never one showing a comparison.
function AT.Draws(tip)
    if type(tip) ~= "table" or type(tip.GetName) ~= "function" or tip.isShopping then return false end
    local name = call(tip.GetName, tip)
    return type(name) == "string" and TIPS[name] == true
end

-- Clearing a tooltip forgets its block: hooked once on each tooltip it
-- draws on.
local clearHooked = setmetatable({}, { __mode = "k" })
local function hookClear(tip)
    if clearHooked[tip] or type(tip.HookScript) ~= "function" then return end
    clearHooked[tip] = true
    pcall(tip.HookScript, tip, "OnTooltipCleared", function(self)
        self.fgInventoryDrawn = nil
        self.fgAltSkip = nil
        drawn[self] = nil
        -- A clicked link's tooltip refilled with a spell, quest or other
        -- link: the WHICH ALT? button goes (the Item post-call shows it
        -- again for an item).
        if self == _G.ItemRefTooltip and AT.whichButton then
            AT.whichButton.fgLink = nil
            AT.whichButton:Hide()
        end
    end)
end

-- A part set ({ [part] = true }) as text, the same for the same parts.
local function setSig(t)
    if type(t) ~= "table" then return "-" end
    local keys = {}
    for k, v in pairs(t) do if v then keys[#keys + 1] = tostring(k) end end
    table.sort(keys)
    return table.concat(keys, ",")
end

-- Everything ItemBlockLines' answer rests on, for opts.memo: one tooltip
-- build asks the same block twice (its check, then its draw).
local function memoSig(self, item, o)
    local expanded = o.expanded
    if expanded == nil then expanded = self:KeyHeld() end
    return table.concat({ tostring(o.tip), tostring(F.AltStore.ItemID(item)), tostring(type(item) == "string" and item or ""),
        tostring(o.link), tostring(o.you), tostring(o.expanded), tostring(expanded), setSig(o.parts), setSig(o.skip),
        tostring(o.bound), tostring(o.upgrades), tostring(o.worth), tostring(o.indent), tostring(o.colors) }, "|")
end

--- The You / Alts block on a tooltip, once (tip.fgInventoryDrawn). item: an
--- ID or link. opts:
---   you        true, false, or "withAlts" (only next to alts' counts);
---              nil: as the UI / Auction tooltip have it (youDefault)
---   link       the item's link (for upgrades; else read from the tooltip)
---   colors     { label, value, dim, accent, title } as { r, g, b }
---   indent     before each alt row ("  ")
---   add        function(left, right, leftColor, rightColor): the caller adds
---              each line itself (Auction's own rows)
---   upgrades   false: no "Upgrade for" lines
---   expanded   true / false instead of the alt key
---   bound      true / false: this copy is soulbound (nil: read from the
---              tooltip when it shows this item)
---   check      only say whether it would draw anything (true / false)
---   worth      copper per item: the alts' header adds "worth 6g 30s"
---   parts      { [part] = true }: only these parts (AT.PART_ORDER)
---   row        true: one of the item tooltip builder's rows (with parts):
---              drawn even after the block, and doesn't mark it drawn
---   memo       a table kept for one tooltip build: a check and the draw
---              after it with the same options work the lines out once
--- Parts the item tooltip builder placed as rows (tip.fgAltSkip) are left
--- out of the block. Draws on GameTooltip and ItemRefTooltip only
--- (AT.Draws). Returns the number of lines drawn (check: a boolean).
function Alts:DrawItemBlock(tip, item, opts)
    opts = opts or {}
    local none = 0
    if opts.check then none = false end
    if type(tip) ~= "table" or type(tip.AddLine) ~= "function" then return none end
    if (tip.fgInventoryDrawn and not opts.row) or not AT.Draws(tip) then return none end
    local o = {}
    for k, v in pairs(opts) do o[k] = v end
    if o.you == nil then o.you = youDefault(tip) end
    o.tip = tip
    if not o.row and type(tip.fgAltSkip) == "table" and o.skip == nil then o.skip = tip.fgAltSkip end
    -- The tooltip's own item must be this one (a caller may ask about
    -- another) for its link or binding to count.
    local id = F.AltStore.ItemID(item)
    local shown = linkOn(tip)
    local same = shown and id and F.AltStore.ItemID(shown) == id
    if not o.link and same then o.link = shown end
    -- With a memo the check reads the binding too, so it shares its lines
    -- with the draw that follows (and says what that draw will show).
    if o.bound == nil and same and (not opts.check or type(opts.memo) == "table") then
        local okB, b = pcall(boundOn, tip)
        o.bound = okB and b or false
    end
    local ok, lines, expanded, keyed, behind
    local memo, sig = type(opts.memo) == "table" and opts.memo or nil, nil
    if memo then
        sig = memoSig(self, item, o)
        local hit = memo[sig]
        if hit then ok, lines, expanded, keyed, behind = true, hit[1], hit[2], hit[3], hit[4] end
    end
    if not ok then
        ok, lines, expanded, keyed, behind = pcall(self.ItemBlockLines, self, item, o)
        if ok and memo then memo[sig] = { lines, expanded, keyed, behind } end
    end
    if not ok then
        if not AT.errored then
            AT.errored = true
            F.Errors.Caught("alt tooltip", lines)
        end
        return none
    end
    if opts.check then
        -- Nothing to draw yet but something waits behind the alt key (the
        -- builder then skips the row): remember it, so pressing the key
        -- redraws the tooltip. Not marked drawn.
        if keyed and behind then
            local was = drawn[tip]
            if not (was and was.keyed and F.AltStore.ItemID(was.item) == id) then
                drawn[tip] = { item = item, expanded = expanded, keyed = true }
            end
            hookClear(tip)
        end
        return #lines > 0
    end
    for _, l in ipairs(lines) do
        local left, right, lc, rc = l[1], l[2], l[3] or { 1, 1, 1 }, l[4] or { 1, 1, 1 }
        if opts.add then
            opts.add(left, right, lc, rc)
        elseif right then
            tip:AddDoubleLine(left, right, lc[1], lc[2], lc[3], rc[1], rc[2], rc[3])
        else
            tip:AddLine(left, lc[1], lc[2], lc[3])
        end
    end
    -- A part row drawn earlier in this build (drawn is cleared with the
    -- tooltip) keeps its "behind the key" flag through a later draw of the
    -- same item that had nothing behind it.
    local was = drawn[tip]
    -- (A caller's fixed expanded never waits on the key.)
    local wasKeyed = opts.expanded == nil and was and was.keyed and F.AltStore.ItemID(was.item) == id
    if not opts.row then tip.fgInventoryDrawn = true end
    drawn[tip] = { item = item, expanded = expanded,
        keyed = (keyed and (#lines > 0 or behind)) or wasKeyed or false }
    hookClear(tip)
    return #lines
end

--- What the block on a tooltip was drawn with (tests, redraw): { item,
--- expanded, keyed } or nil.
function AT.State(tip) return drawn[tip] end

------------------------------------------------------------------ Hooks

-- The alt key going down or up over an item with something behind it:
-- redraw (Core/ItemTooltip.lua's pattern).
local KEYS = {
    shift = { LSHIFT = true, RSHIFT = true },
    alt = { LALT = true, RALT = true },
}

--- Redraws each shown tooltip (the item one and a clicked link's) whose
--- block the key changes and that was drawn the other way. True when one
--- was redrawn.
function AT.OnModifier(key)
    local which = Alts:DetailKey()
    local keys = KEYS[which]
    if not (keys and keys[key]) then return false end
    local held = Alts:KeyHeld() and true or false
    local any = false
    for name in pairs(TIPS) do
        local tip = _G[name]
        local st = tip and drawn[tip]
        if st and st.keyed and tip.IsShown and tip:IsShown()
            and held ~= (st.expanded and true or false) and type(tip.RefreshData) == "function" then
            pcall(tip.RefreshData, tip)
            any = true
        end
    end
    return any
end

------------------------------------------------------------- Currencies

--- Your alts holding a currency (plan GAP-12) on its tooltip: "Alts · 52
--- on 2 characters", then a row each with its age. Only currencies kept
--- per character (F.Alts:CurrencyHolders leaves account-wide ones out).
--- Returns the number of lines drawn.
function AT.DrawCurrency(tip, currencyID)
    if not (AT.Draws(tip) and tonumber(currencyID) and Alts.CurrencyHolders) then return 0 end
    if not (Alts:Enabled() and opt("alts.tipCurrency", true) ~= false) then return 0 end
    local ok, list = pcall(Alts.CurrencyHolders, Alts, tonumber(currencyID))
    if not ok or type(list) ~= "table" or #list == 0 then return 0 end
    local c = colorsFor(nil)
    local total = 0
    for _, e in ipairs(list) do total = total + count(e.n) end
    local lines = {}
    lines[#lines + 1] = { hexOf(c.title) .. "Alts" .. DOT .. Alts:ShortNumber(total) .. " on " .. #list
        .. (#list == 1 and " character" or " characters") .. "|r", nil, c.title }
    local max = Alts:KeyHeld() and ROWS_EXPANDED or math.max(1, tonumber(opt("alts.rows", ROWS)) or ROWS)
    for i, e in ipairs(list) do
        if i > max then
            lines[#lines + 1] = { "  " .. hexOf(c.dim) .. "+" .. (#list - max) .. " more|r", nil, c.dim }
            break
        end
        lines[#lines + 1] = { "  " .. Alts:Name(e.key) .. hexOf(c.label) .. ":|r " .. hexOf(c.value) .. count(e.n) .. "|r",
            type(e.at) == "number" and ageText(e.at, nil, c.dim) or nil, c.label, c.dim }
    end
    for _, l in ipairs(lines) do
        local lc, rc = l[3] or { 1, 1, 1 }, l[4] or { 1, 1, 1 }
        if l[2] then tip:AddDoubleLine(l[1], l[2], lc[1], lc[2], lc[3], rc[1], rc[2], rc[3])
        else tip:AddLine(l[1], lc[1], lc[2], lc[3]) end
    end
    return #lines
end

------------------------------------------------------ WHICH ALT? button

-- A clicked item link's tooltip gets a button under it that opens the
-- Characters window's WHICH ALT? on that item (plan SRCH-05) - a click,
-- no key.
local whichButton

local function whichOn()
    local AF = F.AltsFind
    return Alts:Enabled() and Alts.ShowItem and AF and AF.On and AF:On("item") and true or false
end

function AT.UpdateWhichButton(tip, link)
    tip = tip or _G.ItemRefTooltip
    if not tip or tip ~= _G.ItemRefTooltip then return false end
    local W = F.Widgets
    if not whichButton and W and W.Button then
        local ok, b = pcall(W.Button, W, tip, "WHICH ALT?", "ghost", 92, 20)
        if ok and b then
            whichButton = b
            b:SetPoint("TOPRIGHT", tip, "BOTTOMRIGHT", 0, -2)
            b:SetScript("OnClick", function(self)
                if self.fgLink then pcall(Alts.ShowItem, Alts, self.fgLink) end
            end)
            if W.AttachTooltip then
                W.AttachTooltip(b, "Which alt is this good for?",
                    "Opens the Characters window: which of your characters can use it, who it's an upgrade for and how many each has.")
            end
            AT.whichButton = b
        end
    end
    if not whichButton then return false end
    hookClear(tip)
    local show = link ~= nil and whichOn()
    whichButton.fgLink = show and link or nil
    whichButton:SetShown(show)
    return show
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("MODIFIER_STATE_CHANGED")
ev:SetScript("OnEvent", function(_, event, key)
    if event == "PLAYER_LOGIN" then
        pcall(AT.MigrateSetting)
        for name in pairs(TIPS) do
            local tip = _G[name]
            if tip then hookClear(tip) end
        end
        local P = TooltipDataProcessor
        local T = Enum and Enum.TooltipDataType
        if P and P.AddTooltipPostCall and T then
            if T.Currency then
                P.AddTooltipPostCall(T.Currency, function(tip, data)
                    if type(data) ~= "table" then return end
                    local okD, n = pcall(AT.DrawCurrency, tip, data.id)
                    if okD and (n or 0) > 0 and tip.Show then tip:Show() end
                end)
            end
            if T.Item then
                P.AddTooltipPostCall(T.Item, function(tip)
                    if tip ~= _G.ItemRefTooltip then return end
                    pcall(AT.UpdateWhichButton, tip, linkOn(tip))
                end)
            end
        end
        local ref = _G.ItemRefTooltip
        if ref and ref.HookScript then
            pcall(ref.HookScript, ref, "OnHide", function() if whichButton then whichButton:Hide() end end)
        end
    else
        AT.OnModifier(key)
    end
end)
