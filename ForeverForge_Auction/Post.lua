--[[---------------------------------------------------------------------------
    ForeverForge Auction - Post.lua

    Scan the bags, price everything with the posting conditions, and post
    one item per click (or key press) - the server needs a real click for
    every post, as it does for Blizzard's own Post button.

    Anything that can't or shouldn't be posted is kept in a separate list
    with the reason, instead of silently vanishing.

    Your other characters (ForeverForge 2.0, alt-aware, through A.AltAH in
    UI/MyAuctions.lua): "Don't undercut your own alts" (post.treatAltsAsMine,
    on by default) matches an alt's cheapest listing instead of going under
    it ("Matches your other character"), the way "Don't undercut yourself"
    does for this character. Each line also knows how many more of the
    item your alts hold (the "more on alts" hint), and every post goes on
    this character's saved list at once.

    Wave 4 (each its own switch in Auction » Your alts): what an alt wants
    (an upgrade, its quest item, recipe or request - core's
    F.Alts:Wants), or a copy ForeverForge Bags set aside for an alt
    (Post.SetAsideFor), is held back in WON'T POST with who wants it, until
    you post it anyway (Post:PostAnyway / Post:PostHeld); Post.AltStock lists
    what your alts could sell for the ON ALTS tab, and Post.AskAlt (MAIL
    ME) leaves a request for one of them to mail it to you.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local AH = C_AuctionHouse

-- added: items you added straight from your bags (Post:AddFromBag), by item.
local Post = { entries = {}, skipped = {}, refusedGroups = {}, added = {} }
A.Post = Post

local NUM_BAGS = NUM_BAG_SLOTS or 4
-- The backpack, the bags and the profession (reagent) bag, where reagents
-- to post live on the newer client.
local POST_BAGS = {}
for bag = 0, NUM_BAGS do POST_BAGS[#POST_BAGS + 1] = bag end
do
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if reagent and reagent > NUM_BAGS then POST_BAGS[#POST_BAGS + 1] = reagent end
end
local QUEST_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Questitem) or 12
local COMMODITY = (Enum and Enum.ItemCommodityStatus and Enum.ItemCommodityStatus.Commodity) or 2

------------------------------------------------------------------ Pricing

------------------------------------------------------------ Your alts

--- "Don't undercut your own alts" (Auction » Posting), with core's alt
--- features on.
function Post.TreatAltsAsMine()
    local L = A.AltAH
    return A.Get("post.treatAltsAsMine", true) and L and L.On and L.On() and true or false
end

-- Which of your alts a listing belongs to (owner names in the results, or
-- an alt's saved listing at that exact price), or nil. `used`: one table per
-- set of results, so an alt's saved count at a price is only spent once.
-- `suffix`: the listing's random suffix - only your alts' listings of that
-- suffix count (2.8.10: an alt's Tiger at a price isn't a Monkey there).
local function altOf(itemID, unit, qty, owners, total, used, suffix)
    local L = A.AltAH
    if not (L and L.AltFor and itemID and unit) then return nil end
    local ok, key = pcall(L.AltFor, itemID, unit, qty, owners, total, used, suffix)
    return ok and key or nil
end

--- How many of an item an alt could sell: bags, keyring and bank. Worn
--- gear is soulbound - it can't be mailed, traded or posted.
function Post.AltSellable(a)
    if type(a) ~= "table" then return 0 end
    return (tonumber(a.bags) or 0) + (tonumber(a.keys) or 0) + (tonumber(a.bank) or 0)
end

--- How many of an item your other characters could sell (bags, bank,
--- keyring; not worn), and core's answer with each of them (F.Alts:Who).
--- 0 with the alt features off.
function Post.OnAlts(itemID)
    local X = F.Alts
    if not (X and X.Enabled and X.Who and itemID) then return 0, nil end
    local ok, on = pcall(X.Enabled, X)
    if not (ok and on) then return 0, nil end
    local ok2, w = pcall(X.Who, X, itemID)
    if not ok2 or type(w) ~= "table" then return 0, nil end
    local n = 0
    if type(w.alts) == "table" then
        for _, a in ipairs(w.alts) do n = n + Post.AltSellable(a) end
    end
    return n, w
end

-- Held back for an alt (plan AH-19, Auction » Your alts: "alts.holdBack"):
-- what one of your alts wants - an upgrade for it, a quest or recipe of
-- its, or asked for - waits in WON'T POST with who wants it, until you
-- post it anyway (click it there, or POST THEM TOO). Crafting materials
-- are not held back: posting them is what the tab is for. Nor is "bought
-- for an alt": core matches that by item ID, so it would hold every copy
-- you already had, not the one bought (Bags files that copy for the alt,
-- and a copy Bags set aside is held back here: Post.SetAsideFor).
local HOLD_FOR = { upgrade = true, quest = true, recipe = true, request = true }
local HOLD_TEXT = { upgrade = "upgrade for", quest = "quest item for",
    recipe = "recipe for", request = "asked for by", aside = "set aside for" }

--- The copy in this bag slot is set aside for one of your alts in
--- ForeverForge Bags (its Alts section: put there by hand, by APPLY MATS,
--- or bought for that alt) -> the alt's key, or nil. The same hold-back
--- Bags gives its own auction-house sections, for SCAN BAGS here. Only
--- with Bags installed and Auction's "alts.holdBack" on; Bags decides who
--- (its alt groupings, mailable copies only). Not asked when Bags picked
--- what to post (A.AutoPost): Bags holds those back itself.
function Post.SetAsideFor(bag, slot, itemID)
    if not (A.AltOn and A.AltOn("holdBack")) then return nil end
    local FB = _G.ForeverForgeBags
    local AG = type(FB) == "table" and FB.AltGroups or nil
    local B = type(FB) == "table" and FB.Bags or nil
    if not (type(AG) == "table" and AG.Of and type(B) == "table" and type(B.content) == "table") then return nil end
    local content = B.content[bag]
    local d = type(content) == "table" and content[slot] or nil
    -- Bags' own read of that slot, and only while it still holds this item.
    if type(d) ~= "table" or d.itemId ~= itemID then return nil end
    local ok, key = pcall(AG.Of, AG, d)
    if not ok or type(key) ~= "string" or key == F.PlayerKey() then return nil end
    return key
end

--- Does one of your alts want this item? { key, why, detail } or nil.
function Post.AltWant(link, itemID)
    if not (A.AltOn and A.AltOn("holdBack")) then return nil end
    local X = F.Alts
    if not X.Wants then return nil end
    local ok, list = pcall(X.Wants, X, link or itemID)
    if not ok or type(list) ~= "table" then return nil end
    for _, w in ipairs(list) do
        if type(w) == "table" and w.key and (HOLD_FOR[w.why] or HOLD_FOR[w.rule]) then
            return { key = w.key, why = HOLD_FOR[w.why] and w.why or w.rule, detail = w.detail }
        end
    end
    return nil
end

-- What the other wants say (hover lines only).
local WANT_TEXT = { materials = "materials for", ammo = "ammo for", disenchant = "to disenchant on",
    ["class reagent"] = "class reagent for", ["for its level"] = "for the level of" }

--- QUEST ITEMS (westor3 11-26: five Hops for "Thunderbrew", and Posting
--- offered all five): how many of an item this character's open quests
--- still need - core's F.QuestKeep, from the game's own quest log, met
--- objectives too until the quest is handed in. -> need (0: none or the
--- setting is off), { { quest, title, need }, ... }. A read that fails
--- keeps them all (fails closed).
function Post.QuestKeep(itemID)
    if not itemID or not A.Get("post.questKeep", true) or type(F.QuestKeep) ~= "function" then return 0, {} end
    local ok, n, list = pcall(F.QuestKeep, itemID)
    if not ok then return math.huge, {} end
    return tonumber(n) or 0, type(list) == "table" and list or {}
end

--- "your quest Thunderbrew needs 5" / "your quests need 7 (Thunderbrew 5,
--- Hops for Brewing 2)".
function Post.QuestKeepText(list)
    list = type(list) == "table" and list or {}
    local function n(x) return (x == math.huge) and "them all" or tostring(x) end
    if #list == 1 then
        return string.format("your quest %s needs %s", tostring(list[1].title or "?"), n(list[1].need))
    end
    local total, parts = 0, {}
    for _, q in ipairs(list) do
        total = total + (tonumber(q.need) or 0)
        parts[#parts + 1] = tostring(q.title or "?") .. " " .. n(q.need)
    end
    if #parts == 0 then return "your quest needs them" end
    return string.format("your quests need %s (%s)", n(total), table.concat(parts, ", "))
end

--- One alt's want as words: "upgrade for Brandy Mae (+9 Int)" (F.Alts:Wants
--- row; plain = no class color).
function Post.WantText(w, plain)
    if type(w) ~= "table" or not w.key then return nil end
    if w.why == "myquest" then return Post.QuestKeepText(w.detail) end
    local X = F.Alts
    local name = (X and X.Name) and X:Name(w.key, plain and { plain = true } or nil) or tostring(w.key)
    local why = w.why or w.rule
    local text = (HOLD_TEXT[why] or WANT_TEXT[why] or "wanted by") .. " " .. name
    if why == "upgrade" and type(w.detail) == "table" and A.Upgrade and A.Upgrade.GainText then
        local gain = A.Upgrade.GainText(w.detail.deltas)
        if gain then text = text .. " (" .. gain .. ")" end
    end
    return text
end

--- "Held back: upgrade for Brandy Mae (+9 Int) - worth 1g 40s".
function Post.HeldText(e)
    local w = e and e.altWant
    if not w then return nil end
    local text = "Held back: " .. (Post.WantText(w) or "wanted by an alt")
    if e.suggested and e.suggested > 0 then
        text = text .. " - worth " .. A.MoneyPlain(e.suggested) .. (e.commodity and " each" or "")
    end
    return text
end

--- Post a held-back line anyway: it goes back in the list at its price.
function Post:PostAnyway(e)
    if not (e and e.heldForAlt) then return end
    local m = self.manual[e.group] or {}
    self.manual[e.group] = m
    m.forAlt = true
    e.postForAlt, e.heldForAlt = true, nil
    -- Kept by you until the auction house closes (Equinox 11-22).
    self:KeepByYou(e)
    self:Price(e)
    -- At the end of the list (Equinox 11-22).
    self:ToEnd(e)
    if e.state == "ready" then self.selected = self.selected or e end
    A:Fire("POST_CHANGED")
end

--- POST THEM TOO: every held-back line goes back in the list.
function Post:PostHeld()
    local n, back = 0, {}
    for _, e in ipairs(self.entries) do
        if e.heldForAlt then
            local m = self.manual[e.group] or {}
            self.manual[e.group] = m
            m.forAlt = true
            e.postForAlt, e.heldForAlt = true, nil
            self:KeepByYou(e)
            self:Price(e)
            back[#back + 1] = e
            n = n + 1
        end
    end
    -- At the end of the list, in the order they were (Equinox 11-22).
    for _, e in ipairs(back) do self:ToEnd(e) end
    if n > 0 then A:Fire("POST_CHANGED") end
    return n
end

--- How many lines are held back for your alts now.
function Post:HeldCount()
    local n = 0
    for _, e in ipairs(self.entries) do if e.heldForAlt then n = n + 1 end end
    return n
end

------------------------------------------------- ON YOUR ALTS (AH-17)

-- What your other characters could put on the auction house (or mail to
-- you): each included alt of your faction, its tradeable items from its
-- bags and bank as last read - never bound gear, bind-on-pickup or quest
-- items - with what they're worth at the going rate. Read only: nothing
-- here can be posted from this character. Asking an alt to mail you
-- something (MAIL ME) leaves a request its mailbox shows (core's
-- F.Alts:AddRequest).
local ALT_ITEMS_MAX = 40    -- items per character, most valuable first

-- Alt items asked for and not loaded yet: ON ALTS is made again only when
-- one of these arrives (Post.AltItemLoaded). One that fails to load is
-- given up on, so a removed item never keeps the tab rebuilding.
Post.altPending = Post.altPending or {}
local altGaveUp = {}

local function tradeable(id)
    local ok, name, _, quality, _, _, _, _, _, _, icon, _, classID, _, bindType = pcall(F.API.GetItemInfo, id)
    if not ok or not name then
        -- Not loaded: left out until it is.
        if type(id) == "number" and not altGaveUp[id] then Post.altPending[id] = true end
        return nil
    end
    if bindType == 1 or bindType == 4 or classID == QUEST_CLASS then return false end
    return true, name, quality, icon
end

local function worth(id, link)
    local Market = A.Market
    if not Market then return nil end
    -- Its own suffix's price (KeyFor reads it from the link's name): an
    -- item with a suffix that isn't known yet has none, never the plain
    -- item's. An alt's gear comes from its saved item string, which on
    -- Forever never carries the suffix (the link shows the plain name):
    -- an item known to come in suffixes then has no worth at all, even
    -- when its own suffix is priced - no worth beats a wrong one.
    local e = Market:Get((Market.KeyFor(id, link)))
    local each = e and (e.rate or e.low)
    return each
end

--- GET_ITEM_INFO_RECEIVED: true when ON ALTS was waiting on this item
--- and it loaded (so the tab should be made again).
function Post.AltItemLoaded(itemID, success)
    if type(itemID) ~= "number" or not Post.altPending[itemID] then return false end
    Post.altPending[itemID] = nil
    if success == false then
        altGaveUp[itemID] = true
        return false
    end
    return true
end

--- { { key, name, at = { bags, bank }, total (copper), items = { { itemID,
--- link, name, quality, icon, n, where ("bags" | "bank" | "both"), each }
--- }, more }, ... } - characters with something first, by value.
function Post.AltStock()
    local out = {}
    if not (A.AltOn and A.AltOn("postTab")) then return out end
    local X = F.Alts
    if not (X.List and X.Get) then return out end
    local okL, rows = pcall(X.List, X, { faction = "mine" })
    if not okL or type(rows) ~= "table" then return out end
    local me = F.PlayerKey()
    for _, row in ipairs(rows) do
        local v = (not row.isMe and row.key ~= me) and X:Get(row.key) or nil
        if v and not row.countsOnly then
            local c = { key = row.key, name = row.name, items = {}, total = 0,
                at = { bags = v.bagsStamp, bank = v.bankStamp } }
            local seen = {}
            local function add(id, n, where, link)
                if (tonumber(n) or 0) <= 0 then return end
                local k = link or id
                local it = seen[k]
                if it then
                    it.n = it.n + n
                    if it.where ~= where then it.where = "both" end
                    return
                end
                local ok, name, quality, icon = tradeable(id)
                if not ok then return end
                it = { itemID = id, link = link, name = name, quality = quality, icon = icon, n = n, where = where,
                    each = worth(id, link) }
                seen[k] = it
                c.items[#c.items + 1] = it
            end
            -- Gear by its own string (bound copies left out), then the rest.
            local gear = {}
            if X.GearOn then
                local okG, list = pcall(X.GearOn, X, row.key, { unbound = true })
                for _, g in ipairs(okG and type(list) == "table" and list or {}) do
                    if g.where == "bags" or g.where == "bank" then
                        gear[g.id] = true
                        add(g.id, g.n, g.where, X.LinkOf and X.LinkOf(g.s) or nil)
                    end
                end
            end
            for _, part in ipairs({ { v.bags, "bags" }, { v.bank, "bank" } }) do
                if type(part[1]) == "table" then
                    for id, n in pairs(part[1]) do
                        local isGear = A.Post.IsGearID and A.Post.IsGearID(id)
                        -- Weapons and armor only through their gear record
                        -- (which says what is bound); none read: left out.
                        if not isGear and not gear[id] then add(id, n, part[2]) end
                    end
                end
            end
            for _, it in ipairs(c.items) do
                if it.each then c.total = c.total + it.each * it.n end
            end
            table.sort(c.items, function(a, b)
                local va, vb = (a.each or 0) * a.n, (b.each or 0) * b.n
                if va ~= vb then return va > vb end
                return (a.name or "") < (b.name or "")
            end)
            if #c.items > ALT_ITEMS_MAX then
                c.more = #c.items - ALT_ITEMS_MAX
                for i = #c.items, ALT_ITEMS_MAX + 1, -1 do c.items[i] = nil end
            end
            if #c.items > 0 then out[#out + 1] = c end
        end
    end
    table.sort(out, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return (a.name or "") < (b.name or "")
    end)
    return out
end

--- Weapons and armor (their bound state is only known per copy).
function Post.IsGearID(id)
    local ok, name, _, _, _, _, _, _, _, _, _, _, classID = pcall(F.API.GetItemInfo, id)
    if not ok or not name then return false end
    return classID == 2 or classID == 4
end

--- Can this character ask `key` to mail it something (MAIL-07)?
function Post.CanAsk(key)
    if not (A.AltOn and A.AltOn("postTab")) then return false end
    local X = F.Alts
    if not X.AddRequest then return false end
    local AF = F.AltsFind
    if AF and AF.CanAsk then
        local ok, yes = pcall(AF.CanAsk, key)
        return ok and yes and true or false
    end
    if X.CanReach then
        local ok, yes = pcall(X.CanReach, X, key, F.PlayerKey(), nil)
        return ok and yes == true
    end
    return false
end

--- MAIL ME: ask `key` to mail this character `n` of an item - its mailbox
--- says so next time (core). One click, nothing is sent from here.
function Post.AskAlt(key, itemID, n)
    if not Post.CanAsk(key) then return false end
    local AF = F.AltsFind
    if AF and AF.Ask then
        local ok, done = pcall(AF.Ask, AF, key, itemID, n, "auction")
        return ok and done and true or false
    end
    local X = F.Alts
    local ok, done = pcall(X.AddRequest, X, { from = key, items = { [itemID] = n }, source = "auction" })
    if ok and done then
        A.Say("asked " .. ((X.Name and X:Name(key, { plain = true })) or key) .. " to mail you " .. n .. " "
            .. (select(2, tradeable(itemID)) or ("item " .. itemID)) .. " - its mailbox will say so.")
        return true
    end
    return false
end

--- What you already asked `key` for, by item: { [itemID] = n }.
function Post.Asked(key)
    local out = {}
    local X = F.Alts
    if not (X and X.Requests) then return out end
    local ok, list = pcall(X.Requests, X, { from = key, to = F.PlayerKey() })
    for _, r in ipairs(ok and type(list) == "table" and list or {}) do out[r.id] = (out[r.id] or 0) + (r.n or 0) end
    return out
end

local function supportsCopper()
    return not (AH and AH.SupportsCopperValues) or AH.SupportsCopperValues()
end

--- Round to what the server accepts. Without copper values, whole silver.
--- Items that don't stack (gear, bags, wands) are always whole silver:
--- Forever's server refuses a copper buyout on them with "Internal auction
--- error" even though the client says copper values work (Blizzard's own
--- sell window rounds them to silver too); only stackables take copper
--- (holyjezus + Walord, 10-04). `silver` = such an item.
-- Items that don't stack (gear, bags, wands): Forever's auction house
-- refuses a buyout under 1s ("Internal auction error", and posting can stay
-- stuck until a full restart). 1s 1c and up post fine, copper and all -
-- Walord's full test, 11-11 (it isn't whole silver, as we thought on
-- 10-04). So they keep their copper and only go up to the 1s floor.
-- `silver` = such an item.
Post.MIN_ITEM_PRICE = 100
local function roundTo(p, up, silver)
    p = math.floor(p + 0.5)
    if silver then return math.max(Post.MIN_ITEM_PRICE, p) end
    if supportsCopper() then return math.max(1, p) end
    if up then return math.max(100, math.ceil(p / 100) * 100) end
    return math.max(100, math.floor(p / 100) * 100)
end
Post.RoundTo = roundTo   -- (tests)

--- An item that doesn't stack: its price, at least the 1s floor.
local function silverPrice(p, entry, up)
    return roundTo(p, up, true)
end
Post.SilverPrice = silverPrice   -- (tests)

--- What you keep from selling one at `price` (an item that doesn't stack):
--- the price less the 5% cut and the deposits of the postings that don't
--- sell - the tooltip's own math (Market.AfterPostings, the advice style;
--- Parzival 11-17: this took one deposit, the tooltip three). A deposit
--- is at least 1s on Forever; the one that sells is refunded.
--- Returns keep, the deposits lost (copper), one deposit, how many lost.
--- nil when there's nothing to compare it with.
function Post.KeepAfterDeposit(entry, price)
    if not (entry and price) or entry.commodity then return nil end
    local M = A.Market
    local dep = M and M.Deposit and M.Deposit(entry.vendor, true) or Post.MIN_ITEM_PRICE
    if not (M and M.AfterPostings and M.LostDeposits) then
        return math.floor(price * 0.95 - dep + 0.5), dep, dep, 1
    end
    local suffix = entry.suffix
    if suffix == nil then suffix = entry.key and entry.key.itemSuffix or 0 end
    local key = entry.itemID and A.PriceKey(entry.itemID, suffix ~= "?" and suffix or 0) or nil
    local lost = M.LostDeposits(key)
    local keep = M.AfterPostings(price, entry.vendor, true, key, lost)
    return keep, math.floor(lost * dep + 0.5), dep, lost
end

--- An entry's random suffix: its ID, 0 for none, "?" when not known
--- (A.SuffixOf, worked out by Post:Scan).
local function suffixOf(entry)
    if entry.suffix ~= nil then return entry.suffix end
    return entry.key and entry.key.itemSuffix or 0
end

--- The value one condition gives for an entry, or nil when it has no data.
local function sourceValue(entry, c)
    local v
    if c.src == "lowest" then
        v = entry.lowest
    elseif c.src == "average" then
        local suffix = suffixOf(entry)
        v = suffix ~= "?" and A.Prices:Average(A.PriceKey(entry.itemID, suffix)) or nil
    elseif c.src == "vendor" then
        v = (entry.vendor and entry.vendor > 0) and entry.vendor or nil
    elseif c.src == "fixed" then
        v = c.amount
    end
    if not v then return nil end
    if c.src ~= "fixed" and c.mult then v = v * c.mult end
    return v
end

--- First condition in a column that has a price. Returns price, condition.
local function firstPrice(entry, list)
    for _, c in ipairs(list or {}) do
        local v = sourceValue(entry, c)
        if v and v > 0 then return v, c end
    end
end

--- Work out an entry's price, or why it can't be posted.
local SKIPPED_BY_YOU = "Skipped - click to put it back, or SCAN BAGS"
-- HOLD (Equinox 11-24): the view adds how long is left.
local HELD = "Held - click to post it again or change the hold"
Post.HELD = HELD

--- Raised to the 1s floor (an item that doesn't stack): say so on the line
--- (and remember the price it had, for the tooltip).
local SILVER_NOTE = " - raised to the 1s minimum"
local function noteSilver(entry, raw)
    entry.roundedFrom = nil
    if entry.commodity or not raw or not entry.price then return end
    raw = math.floor(raw + 0.5)
    if raw < entry.price then
        entry.roundedFrom = raw
        entry.rule = (entry.rule or "") .. A.ccRole("amber") .. SILVER_NOTE .. "|r"
    end
end

-- WON'T POST'S RULES SORT ONLY ON A REAL REFRESH (Equinox 11-22: "he can
-- never post an item that breaks a Won't rule"). A line on the list (it was
-- priced ready - entry.listed) or one you brought back from WON'T POST
-- (Post.keptByYou, by its group, until the auction house closes) is never
-- moved by a price change - MATCH / UNDERCUT / CAP, BAIT?, BUY, a typed
-- price, a new reading, REFRESH PRICES (Equinox 11-23). It stays, and
-- entry.breaks names the rule it breaks (the line's note and the POST hover
-- say it). SCAN BAGS sorts them again (keptByYou ones excepted).
Post.keptByYou = Post.keptByYou or {}

--- "Below your minimum: Vendor price x 1.1 (22s)" for a price you typed
--- that a WON'T POST rule would hold back - nil when none does.
local function typedBreaks(entry, price)
    local cond = A.Conditions:Get()
    local skipMin = A.Get("post.belowMin", "skip") == "skip"
    if skipMin then
        local minP, minRule = firstPrice(entry, cond.min)
        if minP and price < minP then
            return string.format("Below your minimum: %s (%s)", A.Conditions.Describe(minRule), A.MoneyPlain(math.ceil(minP)))
        end
    end
    if A.Get("post.aboveMax", "max") == "skip" then
        local maxP, maxRule = firstPrice(entry, cond.max)
        if maxP and price > maxP then
            return string.format("Above your maximum: %s (%s)", A.Conditions.Describe(maxRule), A.MoneyPlain(math.floor(maxP)))
        end
    end
    local vendor = tonumber(entry.vendor) or 0
    if skipMin and not entry.commodity and vendor > 0 then
        local keep = Post.KeepAfterDeposit(entry, price)
        if keep and keep < vendor then
            return string.format("Vendor it: you'd keep %s after the auction house's cut - a vendor pays %s",
                A.MoneyPlain(math.max(0, keep)), A.MoneyPlain(vendor))
        end
    end
    return nil
end
Post.TypedBreaks = typedBreaks   -- (tests)

local function priceByRules(entry)
    local silver = not entry.commodity
    local function roundPrice(p, up)
        if silver then return silverPrice(p, entry, up) end
        return roundTo(p, up, false)
    end
    -- On the list (or brought back by you): a WON'T POST rule warns, it
    -- doesn't move the line (Equinox 11-22).
    local kept = entry.group and Post.keptByYou[entry.group] and true or false
    local stay = (entry.listed or kept) and true or false
    entry.breaks, entry.keptByYou = nil, kept or nil
    entry.roundedFrom = nil
    entry.heldForAlt = nil
    -- Priced from "Lowest on the AH" (MATCH / UNDERCUT changes it).
    entry.fromLowest = nil
    -- What moved the price off the normal condition's ("min", "max",
    -- "vendor"), nil when nothing did. (2.8.10, Equinox 11-19: a line capped
    -- at its maximum still said "matching"; PostView.CutState asks.)
    entry.priceMoved = nil
    -- MATCH over your maximum (Equinox 11-19): the capped price this line
    -- would go back to (CAP), while it matches the cheapest over the max.
    entry.overMax = nil
    -- "Your price" (2.8.11, Equinox 11-20): a price you typed (or one set
    -- for you - a WON'T POST click, the one-at-a-time POST) prices the
    -- line, not your rules. The line's button then reads MATCH (AUTO when
    -- your rules don't price from the cheapest: autoFromLowest) and clears
    -- it (Post:ClearYourPrice).
    entry.yourPrice, entry.autoFromLowest = nil, nil
    -- Capped at your maximum: the maximum's condition, for the tooltip.
    entry.capWhy = nil
    -- SKIP moved it to the side panel until the next SCAN BAGS.
    if entry.userSkipped then
        entry.state, entry.reason = "skipped", SKIPPED_BY_YOU
        return
    end
    -- HELD (A.Hold): out of Posting until its timer runs out.
    if A.Hold and A.Hold:Has(entry.itemID) then
        entry.state, entry.reason, entry.held = "skipped", HELD, true
        return
    end
    entry.held = nil
    -- A price you typed in wins over every condition (the deposit check
    -- below too: post at 1s if you want - it doesn't cause an error).
    if entry.manualPrice and entry.manualPrice > 0 then
        entry.price = roundPrice(entry.manualPrice, true)
        entry.rule = "Your price"
        entry.state = "ready"
        entry.reason = nil
        entry.yourPrice = true
        local _, autoRule = firstPrice(entry, A.Conditions:Get().normal)
        entry.autoFromLowest = (autoRule and autoRule.src == "lowest") or nil
        noteSilver(entry, entry.manualPrice)
        -- A price you typed still posts; a rule it breaks is said.
        entry.breaks = typedBreaks(entry, entry.price)
        entry.listed = true
        return
    end
    local cond = A.Conditions:Get()
    local normal, rule = firstPrice(entry, cond.normal)
    entry.fromLowest = (rule and rule.src == "lowest") or nil
    if not normal then
        -- Kept on the list: at the price it had.
        if stay and tonumber(entry.price) and entry.price > 0 then
            entry.state, entry.reason = "ready", nil
            entry.breaks = "No price from your normal-price conditions now - kept at " .. A.MoneyPlain(entry.price)
            return
        end
        entry.state, entry.reason = "skipped", "No price: none of your normal-price conditions had data"
        return
    end
    local minP, minRule = firstPrice(entry, cond.min)
    local maxP, maxRule = firstPrice(entry, cond.max)
    local price, why = normal, A.Conditions.Describe(rule)
    -- Few readings (Equinox 11-23: a rare Ivycloth Mantle of Arcane Wrath,
    -- priced from the one cheap listing ever seen - the one he bought - and
    -- told "Vendor it"): nothing of it listed now and prices seen on fewer
    -- than THIN_DAYS days. Priced as your rules say, but flagged to check,
    -- and never moved to WON'T POST as "Vendor it" on such thin data.
    local thin = false
    if not entry.lowest and rule and rule.src ~= "fixed" and not entry.commodity then
        local sfx = suffixOf(entry)
        local days = (sfx ~= "?" and A.Prices.Days) and A.Prices:Days(A.PriceKey(entry.itemID, sfx)) or 0
        thin = days < Post.THIN_DAYS
    end
    entry.thinData = thin or nil
    -- The cheapest is your other character's and "Don't undercut your own
    -- alts" matched it: say so (unless a minimum or maximum moves it).
    if entry.altMatch and rule and rule.src == "lowest" and (not rule.mult or rule.mult == 1) then
        why = "Matches your other character"
    end

    if minP and price < minP then
        if A.Get("post.belowMin", "skip") == "skip" and stay then
            -- Kept on the list (Equinox 11-22): at this price, with a warning.
            entry.breaks = string.format("Below your minimum: %s (%s)", A.Conditions.Describe(minRule), A.MoneyPlain(roundPrice(minP, true)))
        elseif A.Get("post.belowMin", "skip") == "skip" then
            entry.state = "skipped"
            entry.suggested = roundPrice(price)
            entry.reason = string.format("Below minimum: %s is under %s (%s)",
                A.MoneyPlain(roundPrice(price)), A.MoneyPlain(roundPrice(minP, true)), A.Conditions.Describe(minRule))
            return
        else
            price, why = minP, "Raised to minimum: " .. A.Conditions.Describe(minRule)
            entry.priceMoved = "min"
        end
    end
    -- MATCH over your maximum (Equinox 11-19: "since the economy hasn't
    -- settled, I want to match the much higher posted item instead of
    -- sticking with my cap"): MATCH on a capped line lifts the maximum for
    -- that line only (manual[group].overMax, kept until SCAN BAGS). Only
    -- when the price comes from someone else's cheapest; the minimum and
    -- the vendor floor below still apply. Lines still start capped.
    local m = entry.group and Post.manual[entry.group]
    local lift = m and m.overMax and entry.cutMode and entry.fromLowest
    if maxP and price > maxP and lift then
        entry.overMax = roundPrice(maxP)
    elseif maxP and price > maxP and stay and A.Get("post.aboveMax", "max") == "skip" then
        -- Kept on the list (Equinox 11-22): at this price, with a warning.
        entry.breaks = entry.breaks or string.format("Above your maximum: %s (%s)", A.Conditions.Describe(maxRule), A.MoneyPlain(roundPrice(maxP)))
    elseif maxP and price > maxP then
        if A.Get("post.aboveMax", "max") == "skip" then
            entry.state = "skipped"
            entry.suggested = roundPrice(price)
            entry.reason = string.format("Above maximum: %s is over %s (%s)",
                A.MoneyPlain(roundPrice(price)), A.MoneyPlain(roundPrice(maxP)), A.Conditions.Describe(maxRule))
            return
        end
        price, why = maxP, "Capped at maximum: " .. A.Conditions.Describe(maxRule)
        entry.priceMoved = "max"
        entry.capWhy = A.Conditions.Describe(maxRule)
    end

    -- Gear, bags, wands: worth posting at all? After the 5% cut and the
    -- deposits of the postings that don't sell (at least 1s each; the
    -- advice style says how many - the tooltip's math), less than a vendor
    -- pays means vendor it - kept off the auction house as below-vendor
    -- items are (Walord 11-11). Clicking the line still posts it at that
    -- price (your price wins).
    local vendor = tonumber(entry.vendor) or 0
    if silver and vendor > 0 then
        local p = roundPrice(price, minP and price <= minP)
        local keep, lostCopper = Post.KeepAfterDeposit(entry, p)
        if keep and keep < vendor and thin then
            -- Too little seen to say "vendor it": kept, with the check note.
            entry.breaks = entry.breaks or string.format("Few auction house readings for this item - check the price before you post (a vendor pays %s)",
                A.MoneyPlain(vendor))
        elseif keep and keep < vendor and stay and A.Get("post.belowMin", "skip") == "skip" then
            -- Kept on the list (Equinox 11-22): at this price, with a warning.
            entry.breaks = entry.breaks or string.format("Vendor it: you'd keep %s after the auction house's cut - a vendor pays %s",
                A.MoneyPlain(math.max(0, keep)), A.MoneyPlain(vendor))
        elseif keep and keep < vendor then
            if A.Get("post.belowMin", "skip") == "skip" then
                entry.state = "skipped"
                entry.suggested = p
                entry.vendorBetter = true
                local fees = (lostCopper or 0) > 0
                    and string.format("the 5%% cut and %s in deposits for postings that don't sell", A.MoneyPlain(lostCopper))
                    or "the 5% cut"
                entry.reason = string.format("Vendor it: at %s you'd keep %s after %s - a vendor pays %s",
                    A.MoneyPlain(p), A.MoneyPlain(math.max(0, keep)), fees, A.MoneyPlain(vendor))
                return
            end
            -- "Post at the minimum": the lowest price that beats the vendor.
            price = math.ceil((vendor + (lostCopper or 0)) / 0.95)
            why = (lostCopper or 0) > 0 and "Raised to beat the vendor after deposits" or "Raised to beat the vendor after the cut"
            entry.priceMoved = "vendor"
        end
    end

    entry.price = roundPrice(price, minP and price <= minP)
    entry.rule = thin and (why .. A.ccRole("amber") .. " - few AH readings, check the price|r") or why
    entry.state = "ready"
    entry.reason = nil
    noteSilver(entry, price)
    -- One of your alts wants it (AH-19): WON'T POST, at the price it would
    -- have had, until you post it anyway.
    if entry.altWant and not entry.postForAlt
        and (entry.altWant.why == "myquest" or (A.AltOn and A.AltOn("holdBack"))) then
        if stay then
            -- Kept on the list (Equinox 11-22): said, not held.
            entry.breaks = entry.breaks or Post.HeldText(entry)
        else
            entry.state, entry.suggested, entry.heldForAlt = "skipped", entry.price, true
            entry.reason = Post.HeldText(entry)
        end
    end
    -- Priced onto the list: price changes keep it there from now on.
    if entry.state == "ready" then entry.listed = true end
end

--- Work out an entry's price with your conditions. An item you added from
--- your bags (Post:AddFromBag) isn't held back by them: what WON'T POST
--- would have said goes in its hover, and it joins the list at the price
--- those rules would have given (as clicking it in WON'T POST does) - a
--- price you can change on the line. Nothing to start from (no price of
--- any kind): it stays in WON'T POST, where a click still brings it in.
local ADDED_RULE = "Added from your bags"
local function addedLabel(entry)
    -- The rules' own price, brought in: not "Your price".
    entry.yourPrice = nil
    entry.rule = ADDED_RULE .. (entry.roundedFrom and (A.ccRole("amber") .. SILVER_NOTE .. "|r") or "")
end

function Post:Price(entry)
    priceByRules(entry)
    if not entry.added or entry.userSkipped or entry.refused then return end
    local m = entry.group and self.manual[entry.group]
    -- Already brought in at the rules' price (and not typed over since).
    if entry.state == "ready" and m and m.addedPrice and entry.manualPrice == m.addedPrice then
        entry.addedWhy = entry.addedWhy or m.addedWhy
        addedLabel(entry)
        return
    end
    if entry.state ~= "skipped" then return end
    local vendor = tonumber(entry.vendor) or 0
    local p = entry.suggested or entry.lowest or (vendor > 0 and vendor) or nil
    if not (p and p > 0) then return end
    local why = entry.reason
    m = m or {}
    if entry.group then self.manual[entry.group] = m end
    m.price, m.addedPrice, m.addedWhy = p, p, why
    entry.manualPrice = p
    priceByRules(entry)
    if entry.state == "ready" then
        entry.addedWhy = why
        addedLabel(entry)
    end
end
Post.ADDED_RULE = ADDED_RULE

-------------------------------------------------------------------- Scan

-- Profession tools are never posted: the skinning knife, mining pick,
-- enchanting rods and the rest a profession needs you to carry - the same
-- items the Bags module puts in its protected Professions section (by item
-- id where known, by name so this client's own tools are caught too).
local TOOL_IDS = {
    [7005] = true, [2901] = true, [5956] = true, [6218] = true, [6339] = true,
    [11130] = true, [11145] = true, [16207] = true, [6219] = true, [10498] = true,
    [6256] = true, [6365] = true, [6366] = true, [6367] = true, [12225] = true,
    [19022] = true, [19970] = true, [5060] = true, [4471] = true, [9149] = true,
    [15846] = true,
}
local TOOL_NAMES = {
    "skinning knife", "mining pick", "blacksmith hammer", "fishing pole",
    "arclight spanner", "micro-adjustor", "thieves' tools", "flint and tinder",
    "philosopher's stone", "salt shaker",
}

--- Whether tools are held back. With the Bags module installed this follows
--- it: protected while its Professions section AND its "Protect profession
--- tools" (Selling) are on, so turning either off there lets them post.
--- Without Bags, this module's own setting decides.
function Post.ProtectTools()
    if F.Registry and F.Registry:Get("bags") then
        local b = F.Config:GetStore("bags")
        return b:Get("filters.professions", true) and b:Get("selling.protectTools", true) and true or false
    end
    return A.Get("post.protectTools", true) and true or false
end

function Post.IsProfessionTool(itemID, name)
    if TOOL_IDS[itemID] then return true end
    name = name and string.lower(name)
    if not name then return false end
    if name:find("^runed .+ rod$") then return true end
    for _, w in ipairs(TOOL_NAMES) do
        if name:find(w, 1, true) then return true end
    end
    return false
end

local function itemLocation(bag, slot)
    if ItemLocation and ItemLocation.CreateFromBagAndSlot then
        return ItemLocation:CreateFromBagAndSlot(bag, slot)
    end
end

local function whyNot(loc, itemID)
    if C_Item and C_Item.IsBound and C_Item.IsBound(loc) then return "Soulbound" end
    local _, _, _, _, _, _, _, _, _, _, _, classID = F.API.GetItemInfo(itemID)
    if classID == QUEST_CLASS then return "Quest item" end
    return "The auction house won't take it"
end

--- How many of an item to put up, unless you change it on the line.
function Post.DefaultQty(count)
    if A.Get("post.allByDefault", true) then return count end
    return math.max(1, math.min(count, A.Get("post.defaultQty", 20)))
end

-- Prices and quantities you typed, kept by item across rescans.
Post.manual = {}

function Post:SetManualPrice(e, copper)
    local m = self.manual[e.group] or {}
    self.manual[e.group] = m
    m.price = (copper and copper > 0) and copper or nil
    -- A price you set: MATCH's UNDO (Post:ClearYourPrice) is done with.
    m.undo = nil
    e.manualPrice = m.price
    -- A price set on a held-back line (the one-at-a-time prompt's POST)
    -- means post it anyway, as PostAnyway does.
    if e.heldForAlt then m.forAlt, e.postForAlt = true, true end
    if e.state ~= "posted" then self:Price(e) end
end

function Post:SetQty(e, qty)
    local m = self.manual[e.group] or {}
    self.manual[e.group] = m
    qty = tonumber(qty)
    -- Never into what your quests need (unless you said post it anyway).
    local cap = e.count
    if e.questKeep and not e.postForAlt then cap = math.max(1, e.count - e.questKeep) end
    if qty then qty = math.max(1, math.min(cap, math.floor(qty))) end
    m.qty = qty
    e.qty = qty or Post.DefaultQty(e.count)
end

--- What makes two copies of an item that doesn't stack the same thing on
--- the auction house: the item, its enchant, its suffix and its item
--- level. Not the whole link: copies picked up at different times carry
--- other fields (the level you were, ...) and were split into a line each
--- (SkullCandyEdit, 10-10: four Pattern: Spider Silk Slippers lines).
--- The suffix is A.SuffixOf's: on Forever the link has none, and every
--- suffix of an item was one line at one suffix's price (tomzi1, 0.11.3).
local function sameItemKey(itemID, link, key, suffix)
    local enchant = 0
    local fields = type(link) == "string" and link:match("item:([%-%d:]+)")
    if fields then
        local i = 0
        for v in (fields .. ":"):gmatch("([%-%d]*):") do
            i = i + 1
            if i == 2 then enchant = tonumber(v) or 0 break end
        end
    end
    return itemID .. ":" .. enchant .. ":" .. tostring(suffix or 0) .. ":" .. ((key and key.itemLevel) or 0)
end

--- The item link at a bag location (nil when it can't be read).
local function linkAt(loc)
    if not loc then return nil end
    -- The same source SCAN BAGS reads (the bag slot's own hyperlink), so a
    -- copy compares as the very same text (AH-02's checks need an exact
    -- match); the item API only when the slot can't be told.
    if loc.GetBagAndSlot then
        local okB, bag, slot = pcall(loc.GetBagAndSlot, loc)
        if okB and bag and slot then
            local info = F.API.GetContainerItemInfo and F.API.GetContainerItemInfo(bag, slot)
            local h = type(info) == "table" and info.hyperlink
                or (F.API.GetContainerItemLink and F.API.GetContainerItemLink(bag, slot))
            if type(h) == "string" and h ~= "" then return h end
        end
    end
    if not (C_Item and C_Item.GetItemLink) then return nil end
    local ok, link = pcall(C_Item.GetItemLink, loc)
    return ok and type(link) == "string" and link or nil
end

--- The game's own ID for the very copy at a bag location, when this
--- client can say (nil otherwise).
local function guidAt(loc)
    if not (loc and C_Item and C_Item.GetItemGUID) then return nil end
    local ok, g = pcall(C_Item.GetItemGUID, loc)
    return (ok and type(g) == "string" and g ~= "") and g or nil
end
Post.GuidAt = guidAt   -- (tests)

-- THE LISTS KEEP THEIR ORDER (Equinox 11-22: "nothing should happen except
-- removing that row and inserting it into the other table at the end").
-- Every line has an `order`: given by name when it first shows (a SCAN BAGS
-- sorts the whole list), and a new one at the end when it moves to the other
-- list (right-click, SKIP, a click in WON'T POST). Name ties are broken by
-- the line's own key, so the same bags always give the same list.
local function nextOrder()
    Post.orderSeq = (Post.orderSeq or 0) + 1
    return Post.orderSeq
end
local function byName(a, b)
    local an, bn = a.name or "", b.name or ""
    if an ~= bn then return an < bn end
    return tostring(a.listKey or a.group or a.itemID or "") < tostring(b.listKey or b.group or b.itemID or "")
end
local function byOrder(a, b)
    local ao, bo = a.order or math.huge, b.order or math.huge
    if ao ~= bo then return ao < bo end
    return byName(a, b)
end
Post.ByName, Post.ByOrder = byName, byOrder   -- (tests)

-- Trade goods first (Equinox 11-23): their market moves fastest, so right
-- after SCAN BAGS they're the ones to post first. New lines are placed
-- trade goods first, then by name (setting post.tradeGoodsFirst, on).
local TRADE_GOODS = (Enum and Enum.ItemClass and Enum.ItemClass.Tradegoods) or 7
local function isTradeGoods(e)
    if e.tradeGoods ~= nil then return e.tradeGoods end
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local ok, _, _, _, _, _, classID = pcall(get or function() end, e.itemID)
    e.tradeGoods = (ok and classID == TRADE_GOODS) and true or false
    return e.tradeGoods
end
local function byPlace(a, b)
    if A.Get("post.tradeGoodsFirst", true) then
        local ta, tb = isTradeGoods(a), isTradeGoods(b)
        if ta ~= tb then return ta end
    end
    return byName(a, b)
end
Post.ByPlace, Post.IsTradeGoods = byPlace, isTradeGoods   -- (tests)
local function sortLists(self)
    table.sort(self.entries, byOrder)
    table.sort(self.skipped, byOrder)
end

--- A line that just moved to the other list (WON'T POST and back, CAN'T
--- POST): it goes to that list's end; nothing else moves.
function Post:ToEnd(e)
    if type(e) ~= "table" then return end
    e.order = nextOrder()
    sortLists(self)
end

--- Read the bags into ready-to-price entries. Identical items are one entry.
--- @param keep  (an item brought back from WON'T POST - Equinox 11-18)
---   lines already priced keep their reading: only a line that had none
---   (the item coming back) has its price checked - one search, or none
---   when its reading is fresh. Without it (SCAN BAGS, an item moving)
---   every line is read again as always.
--- @param onlyID  (an item taken off the ignore list - Equinox 11-22) read
---   just that item's slots and add its lines at the list's end; every
---   other line stays exactly as it is (nothing re-read or re-sorted).
--- Lines already on the list keep their place; new ones go at the end in
--- name order; posted lines stay (with their mark) until SCAN BAGS.
function Post:Scan(keep, onlyID)
    -- A full auction house scan running: the auction house can't take
    -- your bags now (nearly every line went to CAN'T POST - Equinox
    -- 11-19). Waits, and runs by itself once the scan is done.
    if Post.FullScanBusy() then
        Post.WaitForFullScan(keep and "keep" or "scan")
        return
    end
    -- The readings to hand on, by line (group). Not a line still waiting
    -- on its answer or one already posted: those are checked as usual.
    local kept
    if keep then
        kept = {}
        for _, e in ipairs(self.entries) do
            if e.group and e.hasReading and e.state ~= "pricing" and e.state ~= "posted" then
                kept[e.group] = e
            end
        end
    end
    local wasSelected = self.selected
    -- Each line's place, by its key; posted lines are kept as they are
    -- (their items are gone from your bags) - Equinox 11-22.
    local oldOrder, carried, oldListed = {}, {}, {}
    local firstNew, allGroups = 1, nil
    if onlyID then
        firstNew = #self.entries + 1
        allGroups = self.byGroup or {}
        self.byGroup = {}
    else
        for _, e in ipairs(self.entries) do
            if e.state == "posted" then
                carried[#carried + 1] = e
            elseif e.listKey or e.group then
                oldOrder[e.listKey or e.group] = e.order
                -- On the list: a rescan that keeps readings (an item
                -- added or ignored) keeps it there too (11-22); a full
                -- rescan sorts it by your rules again.
                if keep then oldListed[e.listKey or e.group] = e.listed end
            end
        end
        for _, e in ipairs(self.skipped) do
            if e.listKey then oldOrder[e.listKey] = e.order end
        end
        wipe(self.entries)
        wipe(self.skipped)
        self.byGroup = {}
        self.pendingPost = nil
    end
    local firstNewSkip = #self.skipped + 1
    self.scanned = true

    local protectTools = Post.ProtectTools()
    for _, bag in ipairs(POST_BAGS) do
        for slot = 1, (F.API.GetContainerNumSlots(bag) or 0) do
            local info = F.API.GetContainerItemInfo(bag, slot)
            local itemID = info and (info.itemID or F.API.GetContainerItemID(bag, slot))
            -- Posting only some items (Bags sections set to the auction
            -- house): everything else is left out, not listed as skipped.
            -- What you added from your bags always comes in; a list made
            -- only by adding (no SCAN BAGS yet) holds just those.
            local added = itemID and self.added[itemID]
            if itemID and not added and (self.onlyAdded or (self.only and not self.only(bag, slot))) then itemID = nil end
            if onlyID and itemID ~= onlyID then itemID = nil end
            if itemID then
                local loc = itemLocation(bag, slot)
                local link = info.hyperlink or F.API.GetContainerItemLink(bag, slot)
                local name, _, quality, _, _, _, _, _, _, icon, vendor = F.API.GetItemInfo(link or itemID)
                -- The vendor price your rules use: what a vendor really
                -- paid when you sold one (ForeverForge 1.29.0+), else the
                -- item data's. No safety margin here: a lower vendor price
                -- would only lower your minimum.
                vendor = (F.VendorPriceLearned and F.VendorPriceLearned(itemID)) or vendor

                local isTool = protectTools and Post.IsProfessionTool(itemID, name)
                if A.Ignore:Has(itemID) and not added then
                    -- On the ignore list: shown in the side panel, so it's
                    -- clear why it isn't in the list (click it to un-ignore).
                    local group = "g" .. itemID
                    if not self.byGroup[group] then
                        local e = { itemID = itemID, link = link, name = name or ("item " .. itemID),
                            quality = quality or info.quality or 1, icon = icon or info.iconFileID,
                            count = 0, state = "skipped", ignored = true, listKey = group,
                            reason = "On your posting ignore list - click to take it off" }
                        self.byGroup[group] = e
                        self.skipped[#self.skipped + 1] = e
                    end
                    self.byGroup[group].count = self.byGroup[group].count + (info.stackCount or 1)
                elseif A.Hold and A.Hold:Has(itemID) and not added then
                    -- HELD (Equinox 11-24): in WON'T POST with its timer,
                    -- not priced (no searches) until the hold ends.
                    local group = "h" .. itemID
                    if not self.byGroup[group] then
                        local e = { itemID = itemID, link = link, name = name or ("item " .. itemID),
                            quality = quality or info.quality or 1, icon = icon or info.iconFileID,
                            count = 0, state = "skipped", held = true, heldScan = true, listKey = group,
                            reason = HELD }
                        self.byGroup[group] = e
                        self.skipped[#self.skipped + 1] = e
                    end
                    self.byGroup[group].count = self.byGroup[group].count + (info.stackCount or 1)
                elseif isTool or not loc or not AH.IsSellItemValid(loc, false) then
                    local group = "x" .. itemID
                    if not self.byGroup[group] then
                        local e = { itemID = itemID, link = link, name = name or ("item " .. itemID),
                            quality = quality or info.quality or 1, icon = icon or info.iconFileID,
                            count = 0, state = "skipped", listKey = group,
                            reason = isTool and (F.Registry:Get("bags")
                                    and "Profession tool - protected (Bags \194\187 Professions)"
                                    or "Profession tool - protected (Auction \194\187 Posting)")
                                or (loc and whyNot(loc, itemID)) or "Can't read this bag slot" }
                        self.byGroup[group] = e
                        self.skipped[#self.skipped + 1] = e
                    end
                    self.byGroup[group].count = self.byGroup[group].count + (info.stackCount or 1)
                else
                    local key = AH.GetItemKeyFromItem(loc)
                    local commodity = AH.GetItemCommodityStatus(loc) == COMMODITY
                    local suffix = commodity and 0 or A.SuffixOf(itemID, link, { itemKey = key })
                    -- Commodities post as one stack of everything you have.
                    -- Other items group by enchant, suffix and item level.
                    local group = commodity and ("c" .. itemID) or ("i" .. sameItemKey(itemID, link, key, suffix))
                    -- A suffix that isn't known: one line per name, so two
                    -- suffixes (a Tiger and a Monkey) never share a line, its
                    -- price or its choices (2.8.10, Equinox 11-19).
                    if suffix == "?" then group = group .. "|" .. tostring(name or link or "") end
                    -- Set aside for an alt in your bags (AH-19): a line of
                    -- its own, held back in WON'T POST. Not when Bags
                    -- picked what to post (A.AutoPost): its filter already
                    -- keeps set-aside copies back, and lets them through
                    -- only after its own POST THEM TOO. One hold-back,
                    -- never two.
                    local aside = (not self.only) and Post.SetAsideFor(bag, slot, itemID) or nil
                    if aside then group = "a" .. aside .. "|" .. group end
                    local e = self.byGroup[group]
                    local refusedWhy = Post.refusedGroups[group]
                    if not e and refusedWhy then
                        -- Refused by the auction house earlier: CAN'T POST
                        -- until a SCAN BAGS tries it again.
                        e = { group = group, itemID = itemID, link = link, name = name or ("item " .. itemID),
                            quality = quality or info.quality or 1, icon = icon or info.iconFileID,
                            count = 0, state = "skipped", refused = true, reason = refusedWhy, listKey = group }
                        self.byGroup[group] = e
                        self.skipped[#self.skipped + 1] = e
                    elseif not e then
                        e = { group = group, itemID = itemID, key = key, suffix = suffix, loc = loc, link = link,
                            commodity = commodity,
                            name = name or ("item " .. itemID), quality = quality or info.quality or 1,
                            icon = icon or info.iconFileID, vendor = vendor, count = 0, state = "pricing",
                            locs = {}, links = {}, locIndex = 1, asideFor = aside, listKey = group,
                            -- What this line's price is for (Wohee audit
                            -- AH-02, 11-26): checked again at the post.
                            priced = (not commodity) and sameItemKey(itemID, link, key, suffix) or nil,
                            guids = (not commodity) and {} or nil }
                        self.byGroup[group] = e
                        self.entries[#self.entries + 1] = e
                    end
                    e.count = e.count + (info.stackCount or 1)
                    -- Every copy read for this line, when the game can say
                    -- which copy is which (AH-02: the post checks it's one).
                    if not e.commodity and e.guids then
                        local g = guidAt(loc)
                        if g then e.guids[g] = true end
                    end
                    -- The game posts only copies with the same full link in
                    -- one go: one slot per link, posted in turn (Post:Next).
                    if not e.commodity and e.locs then
                        local exact = link or A.KeyId(key)
                        if not e.links[exact] then
                            e.links[exact] = true
                            e.locs[#e.locs + 1] = loc
                        end
                    end
                end
            end
        end
    end

    -- Places (see nextOrder): a line already listed keeps its own; new ones
    -- go at the end in name order. Then the posted lines come back.
    -- (With onlyID: only the lines just read - the others stay as they are.)
    local newLines, fresh = {}, {}
    for i = firstNew, #self.entries do
        local e = self.entries[i]
        newLines[#newLines + 1] = e
        e.order = oldOrder[e.listKey]
        if not e.order then fresh[#fresh + 1] = e end
    end
    for i = firstNewSkip, #self.skipped do
        local e = self.skipped[i]
        e.order = oldOrder[e.listKey]
        if not e.order then fresh[#fresh + 1] = e end
    end
    table.sort(fresh, byPlace)
    for _, e in ipairs(fresh) do e.order = nextOrder() end
    for _, e in ipairs(carried) do self.entries[#self.entries + 1] = e end
    if allGroups then
        for k, e in pairs(self.byGroup) do allGroups[k] = e end
        self.byGroup = allGroups
    end
    sortLists(self)
    for _, e in ipairs(newLines) do
        local m = self.manual[e.group]
        e.listed = oldListed[e.listKey]
        -- Added from your bags: WON'T POST's rules don't hold it back.
        e.added = self.added[e.itemID] or nil
        e.manualPrice = m and m.price
        -- Skips last until SCAN BAGS (which starts clean); the automatic
        -- rescans after an ignore or a moved item keep them.
        e.userSkipped = m and m.skipped or nil
        e.qty = (m and m.qty and math.min(m.qty, e.count)) or Post.DefaultQty(e.count)
        -- "40 more on alts" (core 2.0, alt features on).
        e.altHave = Post.OnAlts(e.itemID)
        -- Wanted by one of your alts: held back unless you said post it.
        e.postForAlt = (m and m.forAlt) or e.added or nil
        e.altWant = Post.AltWant(e.link, e.itemID)
        -- Set aside for an alt in your bags: held for that one (core's
        -- answer kept when it names the same alt - it says more).
        if e.asideFor and not (e.altWant and e.altWant.key == e.asideFor) then
            e.altWant = { key = e.asideFor, why = "aside" }
        end
        -- Your own quests (westor3 11-26): what they need stays in your
        -- bags. All of it needed: WON'T POST, saying which quest; some to
        -- spare: only the spare is offered.
        local keep, quests = Post.QuestKeep(e.itemID)
        e.questKeep = keep > 0 and keep or nil
        if e.questKeep then
            if e.count - keep < 1 then
                e.altWant = { key = F.PlayerKey(), why = "myquest", detail = quests }
            elseif not e.postForAlt then
                e.qty = math.max(1, math.min(e.qty or e.count, e.count - keep))
            end
        end
    end

    -- Prices checked in the last two minutes are reused, so scanning again
    -- (after an ignore, say) doesn't spend the 100-a-minute search budget.
    local now = GetTime()
    for _, e in ipairs(newLines) do
        local hit = self.priceCache[e.itemID]
        local old = kept and kept[e.group]
        if old then
            -- Kept: the line's own reading, whatever its age.
            e.lowestAt = old.lowestAt
            self:ApplyLowest(e, old.rawLowest, old.rawMine, old.points, old.rawAlt)
        elseif hit and now - hit.at < 120 and suffixOf(e) == 0 then
            self:ApplyLowest(e, hit.lowest, hit.mine, hit.points, hit.alt)
        else
            A.Search:Request(e.key, "sell")
        end
    end
    -- The line you had picked stays picked (the same item, its new line).
    if keep and wasSelected and wasSelected.group then
        self.selected = self.byGroup[wasSelected.group] or wasSelected
    end
    A:Fire("POST_CHANGED")
end

--- RIGHT-CLICK A LINE (Equinox 11-22: "nothing should happen except
--- removing that row and inserting it into the other table at the end").
--- The item's lines leave the list and one WON'T POST line for it goes at
--- that list's end - no bag scan, no search, nothing else moves or is
--- priced again; posted lines stay. POST NEXT goes on from the line after.
--- (The caller puts the item on the ignore list.)
function Post:MoveToWont(e)
    local itemID = type(e) == "table" and e.itemID
    if not itemID then return false end
    local moving, first, count = {}, nil, 0
    for _, x in ipairs(self.entries) do
        if x.itemID == itemID and x.state ~= "posted" then
            moving[x] = true
            first = first or x
            count = count + (tonumber(x.count) or 0)
        end
    end
    if not first then
        A:Fire("POST_CHANGED")
        return false
    end
    local sel = self:Live(self.selected)
    if sel and moving[sel] then self.selected = self:ReadyAfter(sel, moving) end
    if self.pendingPost and moving[self.pendingPost.entry] then self.pendingPost = nil end
    for i = #self.entries, 1, -1 do
        local x = self.entries[i]
        if moving[x] then
            table.remove(self.entries, i)
            if x.group and self.byGroup[x.group] == x then self.byGroup[x.group] = nil end
        end
    end
    local group = "g" .. itemID
    local w = self.byGroup[group]
    if not (w and w.ignored) then
        w = { itemID = itemID, link = first.link, name = first.name, quality = first.quality, icon = first.icon,
            count = 0, state = "skipped", ignored = true, listKey = group,
            reason = "On your posting ignore list - click to take it off" }
        self.byGroup[group] = w
        self.skipped[#self.skipped + 1] = w
    end
    w.count = (w.count or 0) + count
    self:ToEnd(w)
    A:Fire("POST_CHANGED")
    return true
end

--- A CLICK ON AN IGNORED ITEM IN WON'T POST (Equinox 11-22): its line comes
--- off WON'T POST and the item's own lines go at the end of the list - only
--- its bag slots are read and only its price checked (one search, or none
--- when its reading is fresh). (The caller takes it off the ignore list.)
function Post:BringBack(e)
    local itemID = type(e) == "table" and e.itemID
    if not itemID then return false end
    -- A full scan running: the whole list is read once it's done (Scan).
    if Post.FullScanBusy() then self:Scan(true) return true end
    for i = #self.skipped, 1, -1 do
        if self.skipped[i] == e then table.remove(self.skipped, i) end
    end
    if self.byGroup and self.byGroup["g" .. itemID] == e then self.byGroup["g" .. itemID] = nil end
    -- A list of only what you added: it's added again.
    if self.onlyAdded then self.added[itemID] = true end
    self:Scan(true, itemID)
    return true
end

Post.priceCache = {}

-------------------------------------------------------- Cheapest prices

local POINTS = 5

--- The cheapest different prices, each with how many are listed at it:
--- { { price = each, qty = n, mine = true/nil }, ... } - five, plus one
--- more so a bait listing can be told from the next real price. Five
--- listings at one price are one line, so nobody can push the real
--- prices out of sight by posting the same thing five times.
local function toPoints(listings)
    table.sort(listings, function(a, b) return a.price < b.price end)
    local out = {}
    for _, l in ipairs(listings) do
        local last = out[#out]
        if last and last.price == l.price then
            last.qty = last.qty + l.qty
            last.mine = last.mine or l.mine
            -- One price, your alt's and someone else's: not all your alt's.
            if last.alt ~= l.alt then last.alt = nil end
        else
            if #out > POINTS then break end
            -- The first listing at each price (an item's auction ID, buyout
            -- and how many it holds), so BUY on a bait line can buy it.
            out[#out + 1] = { price = l.price, qty = l.qty, mine = l.mine, alt = l.alt,
                auctionID = l.auctionID, buyout = l.buyout, auctionQty = l.auctionID and l.qty or nil }
        end
    end
    return out
end
Post.ToPoints = toPoints

--- Bait: the cheapest price is a handful of items sitting well under the
--- next price - posted to make everyone undercut down to it. Settings
--- (Auction » Posting): how few, and how far under. It's a heads-up to
--- look at the prices (hover the line), not a verdict.
function Post.IsBait(points)
    if not (A.Get("post.baitFlag", true) and points and points[1] and points[2]) then return false end
    local first, second = points[1], points[2]
    if first.mine then return false end
    -- Your other character's few aren't bait either.
    if first.alt and Post.TreatAltsAsMine() then return false end
    if first.qty >= A.Get("post.baitQty", 10) then return false end
    return first.price <= second.price * (1 - A.Get("post.baitPct", 15) / 100)
end

--- BAIT? clicked: price this line from the next real price instead (with
--- MATCH / UNDERCUT as usual), or back again. Kept until SCAN BAGS.
function Post:TogglePastBait(e)
    if not e or e.state == "posted" then return end
    local m = self.manual[e.group] or {}
    self.manual[e.group] = m
    m.pastBait = not m.pastBait or nil
    self:ApplyLowest(e, e.rawLowest, e.rawMine, e.points, e.rawAlt)
    A:Fire("POST_CHANGED")
end

--- MATCH / UNDERCUT on a line (Equinox 11-18): post at the cheapest other
--- seller's price exactly, or under it so yours sits on a line of its own.
--- Every line starts on MATCH (Equinox 11-19: this auction house doesn't
--- sell the cheapest first - Blizzard's own window says so when you
--- undercut) and keeps your choice until SCAN BAGS, through every
--- re-price. Only when the cheapest is someone else's: yours (or your
--- alt's, with "Don't undercut your own alts") is always matched.
---
--- How far UNDERCUT goes (Auction » Posting, "UNDERCUT takes off"):
---   amount   "post.undercut" copper; 0 = the smallest step the server
---            takes (1c, or 1s when it only takes whole silver). A 0 saved
---            before 2.8.10 meant "always match": lines match now anyway.
---   percent  "post.undercutPct" (1-50%) of the cheapest price, rounded
---            to the posting rules (whole silver without copper values),
---            never less than that smallest step.
--- The price it gives never goes under 1c (ApplyLowest), and your minimum
--- / "Vendor it" still decide after it (priceByRules).
Post.CUT_PCT_MIN, Post.CUT_PCT_MAX = 1, 50

--- The smallest price step the server takes: 1c, or 1s without copper.
function Post.SmallestStep()
    return supportsCopper() and 1 or 100
end

--- Does UNDERCUT take off a percent (else an amount)?
function Post.CutByPercent()
    return A.Get("post.cutBy", "amount") == "percent"
end

--- The UNDERCUT percent (1-50).
function Post.CutPct()
    local pct = math.floor((tonumber(A.Get("post.undercutPct", 10)) or 10) + 0.5)
    return math.max(Post.CUT_PCT_MIN, math.min(Post.CUT_PCT_MAX, pct))
end

--- What UNDERCUT takes off `price` (copper; never 0). `zeroMatches`: the
--- amount setting at 0 gives 0 (match) instead of the smallest step - the
--- Market tab's Post and the sniper's sell finds, which always worked so.
function Post.CutOff(price, zeroMatches)
    local step = Post.SmallestStep()
    if Post.CutByPercent() then
        local off = math.floor((tonumber(price) or 0) * Post.CutPct() / 100 / step + 0.5) * step
        return math.max(step, off)
    end
    local cut = math.floor(tonumber(A.Get("post.undercut", 1)) or 1)
    if cut > 0 then return cut end
    return zeroMatches and 0 or step
end

--- (2.8.6's name) What UNDERCUT takes off `price`.
function Post.CutStep(price) return Post.CutOff(price) end

--- What the UNDERCUT button says it takes off `price`: "15% (1s 50c)" or
--- "1c" - for its tooltip.
function Post.CutText(price)
    local off = Post.CutOff(price)
    if Post.CutByPercent() then
        return Post.CutPct() .. "%" .. (price and (" (" .. A.MoneyPlain(off) .. ")") or "")
    end
    return A.MoneyPlain(off)
end

--- "match" or "undercut": your choice on the line; MATCH until you pick.
function Post:CutMode(e)
    local m = e and e.group and self.manual[e.group]
    if m and m.cut then return m.cut end
    return "match"
end

--- How much under `price` (the cheapest) this line goes (0 on MATCH).
local function lineCut(e, price)
    return Post:CutMode(e) == "match" and 0 or Post.CutOff(price)
end
Post.LineCut = lineCut   -- (tests)

--- MATCH / UNDERCUT clicked: the other one. Your minimum (and "Vendor it")
--- still decide: a switch that would send the line to WON'T POST isn't
--- made, and says why.
function Post:ToggleCut(e)
    if not e or e.state == "posted" or not e.rawLowest then return end
    local m = self.manual[e.group] or {}
    self.manual[e.group] = m
    local was, wasState, wasBreaks = self:CutMode(e), e.state, e.breaks
    m.cut = was == "match" and "undercut" or "match"
    self:ApplyLowest(e, e.rawLowest, e.rawMine, e.points, e.rawAlt)
    -- (A line kept on the list doesn't go to WON'T POST any more - it would
    -- break the rule instead: the switch is refused the same way.)
    local broke = e.state == "ready" and e.breaks and not wasBreaks
    if (e.state == "skipped" and wasState ~= "skipped") or broke then
        local why = broke and e.breaks or e.reason
        m.cut = was
        self:ApplyLowest(e, e.rawLowest, e.rawMine, e.points, e.rawAlt)
        A.Say((e.name or "That item") .. " stays at " .. (was == "match" and "MATCH" or "UNDERCUT")
            .. ": the other price won't post (" .. tostring(why or "your posting rules") .. ").")
    end
    A:Fire("POST_CHANGED")
end

--- What the MATCH / UNDERCUT button does on this line (it names the
--- click's action): "undercut" on a matching line, "match" on an undercut
--- one, "overmax" on a line your maximum capped under the cheapest other
--- seller (MATCH: post at their price, over your max - Equinox 11-19), and
--- "cap" on a line matching over its max (back to the capped price).
function Post:CutAction(e)
    if type(e) ~= "table" then return nil end
    -- "Your price" (2.8.11, Equinox 11-20): MATCH / AUTO clears it; just
    -- after, UNDO puts it back.
    if e.yourPrice and e.manualPrice then return "auto" end
    if self:CanUndoClear(e) then return "undo" end
    if e.overMax then return "cap" end
    if e.priceMoved == "max" and e.cutFrom and e.price and e.cutFrom > e.price then return "overmax" end
    return self:CutMode(e) == "match" and "undercut" or "match"
end

--- MATCH on a capped line: match the cheapest over your maximum, for this
--- line only (kept until SCAN BAGS); clicked again (CAP): back to the cap.
--- Your minimum and the vendor floor still apply.
function Post:ToggleOverMax(e)
    if not e or e.state == "posted" or not e.rawLowest then return end
    local m = self.manual[e.group] or {}
    self.manual[e.group] = m
    if m.overMax then
        m.overMax = nil
    else
        m.overMax, m.cut = true, "match"
    end
    self:ApplyLowest(e, e.rawLowest, e.rawMine, e.points, e.rawAlt)
    A:Fire("POST_CHANGED")
end

--- The line's MATCH / UNDERCUT button clicked: what CutAction says.
function Post:CutClick(e)
    local act = self:CutAction(e)
    if act == "auto" then
        self:ClearYourPrice(e)
    elseif act == "undo" then
        self:UndoClear(e)
    elseif act == "overmax" or act == "cap" then
        self:ToggleOverMax(e)
    else
        self:ToggleCut(e)
    end
end

--- "Your price" cleared (2.8.11, Equinox 11-20: "Once I have set one,
--- there seems no way to return to automated settings"). A price you typed
--- is kept on its line (Post.manual[group].price, this visit only: SCAN
--- BAGS, CLEAR, posting all of it or closing the auction house forget it).
--- MATCH / AUTO on the line clears it and the line is priced by your rules
--- again - matching the cheapest other seller, your minimum, maximum and
--- the vendor price as usual. For UNDO_SECS after, the button reads UNDO.
Post.UNDO_SECS = 10

function Post:CanUndoClear(e)
    local m = type(e) == "table" and e.group and self.manual[e.group]
    local u = m and m.undo
    if not u then return false end
    if e.state ~= "ready" or GetTime() - (u.at or 0) > Post.UNDO_SECS then return false end
    return true
end

--- MATCH / AUTO on a "Your price" line. Returns true when cleared.
function Post:ClearYourPrice(e)
    if not (e and e.group) or e.state == "posted" then return false end
    local m = self.manual[e.group]
    local old = (m and m.price) or e.manualPrice
    if not old then return false end
    m = m or {}
    self.manual[e.group] = m
    -- Back to the start: MATCH, under your maximum (as a new line is).
    m.price, m.cut, m.overMax = nil, nil, nil
    local u = { price = old, at = GetTime() }
    m.undo = u
    e.manualPrice = nil
    if e.hasReading then
        self:ApplyLowest(e, e.rawLowest, e.rawMine, e.points, e.rawAlt)
    else
        -- Its price check hasn't come back yet: it prices when it does.
        e.state, e.rule, e.yourPrice = "pricing", nil, nil
    end
    local name = e.name or "That item"
    local note = name .. ": your price " .. A.MoneyPlain(old) .. " cleared - back to automatic pricing"
    if e.state == "ready" and e.breaks then
        -- Kept on the list (Equinox 11-22): what it breaks, not moved.
        note = note .. " (" .. A.MoneyPlain(e.price or 0) .. "), kept on the list - " .. tostring(e.breaks) .. ". UNDO puts it back."
    elseif e.state == "ready" then
        note = note .. " (" .. A.MoneyPlain(e.price or 0) .. "). UNDO puts it back."
    elseif e.state == "skipped" then
        note = note .. "; your rules put it in WON'T POST (click it there to post it anyway)."
    else
        note = note .. "."
    end
    A.Say(note)
    -- The button goes back from UNDO by itself.
    if C_Timer and C_Timer.After then
        C_Timer.After(Post.UNDO_SECS + 0.1, function()
            if m.undo == u then
                m.undo = nil
                A:Fire("POST_CHANGED")
            end
        end)
    end
    A:Fire("POST_CHANGED")
    return true
end

--- UNDO just after MATCH / AUTO: your price back on the line.
function Post:UndoClear(e)
    local m = type(e) == "table" and e.group and self.manual[e.group]
    local u = m and m.undo
    if not u or e.state == "posted" then return false end
    m.undo = nil
    self:SetManualPrice(e, u.price)
    A.Say((e.name or "That item") .. ": your price " .. A.MoneyPlain(u.price) .. " is back.")
    A:Fire("POST_CHANGED")
    return true
end

--- Fewer days of prices seen than this, with nothing listed now: the
--- line's price is flagged to check, and never "Vendor it" (Equinox 11-23).
Post.THIN_DAYS = 2

--- BUY on a bait line only buys from a reading this fresh (seconds);
--- older, the listing is checked first (Post:CheckBait).
Post.BAIT_FRESH = 10

--- The bait listing BUY was about to buy, from a reading too old to trust:
--- a fresh, urgent search of the item, the line "checking" meanwhile. The
--- answer says whether it's still listed (click BUY again) or already sold
--- (left out of the line, which is priced from what's left).
function Post:CheckBait(e, p)
    self.baitCheck = { group = e.group, itemID = e.itemID, auctionID = p.auctionID, at = GetTime() }
    self.priceCache[e.itemID] = nil
    e.state = "pricing"
    A.Say("checking that " .. (e.name or "the bait") .. " is still listed - click BUY again once the line is priced.")
    A.Search:Request(e.key, "sell", true, nil, nil, { fresh = true })
    A:Fire("POST_CHANGED")
end

--- The bait check (CheckBait) for this line, while it waits.
function Post.CheckingBait(e)
    local c = Post.baitCheck
    if not (c and e and c.group == e.group) then return nil end
    if GetTime() - c.at > 30 then Post.baitCheck = nil return nil end
    return c
end

--- BUY on a bait line: buy the bait (the cheapest listing - for a
--- stackable, everything at that price), then check the price again and
--- price the line normally (Krowe, 10-05). Must be called from a click:
--- one click, one purchase, like every buy.
function Post:BuyBait(e)
    if not (e and e.bait and e.points and e.points[1]) or e.state == "posted" then return false end
    local p = e.points[1]
    if p.mine or p.alt or not A.Buy or A.Buy:IsBusy() then return false end
    local confirm = not A.Get("buy.noConfirm", true)
    local ok
    local was = A.From("Posting")
    if e.commodity then
        ok = A.Buy:Commodity(e.itemID, p.qty, p.qty * p.price, e.name, confirm, p.price)
    else
        if not p.auctionID or not p.buyout then
            A.Say("can't buy that one from here - its listing wasn't read. SCAN BAGS and try again.")
            A.From(was)
            return false
        end
        -- A reading older than BAIT_FRESH may show a listing someone else
        -- has bought since: the server only answers "Internal auction
        -- error." (Equinox 11-19). Checked first with a fresh search; the
        -- next BUY buys it if it's still there.
        local age = e.lowestAt and (GetTime() - e.lowestAt)
        if not age or age > Post.BAIT_FRESH then
            A.From(was)
            self:CheckBait(e, p)
            return false
        end
        ok = A.Buy:Item(p.auctionID, p.buyout, e.name, confirm)
    end
    A.From(was)
    if ok then
        -- What is being bought, so the next readings can leave it out: a
        -- stackable's whole tier, an item's one listing.
        self.baitBuy = { group = e.group, itemID = e.itemID, auctionID = (not e.commodity) and p.auctionID or nil,
            commodity = e.commodity and true or nil, price = p.price,
            qty = e.commodity and p.qty or (p.auctionQty or 1), at = GetTime() }
    end
    return ok
end

--- Bait bought: its listing left out of the line's readings for this long.
--- The game's own copy of the results (and a slow server) can still show
--- it for a moment after the purchase (Equinox 11-18).
Post.BOUGHT_HOLD = 30
Post.bought = {}

--- The bait bought for this line, while its readings may still show it.
function Post.BoughtFor(e)
    local b = e and e.group and Post.bought[e.group]
    if not b then return nil end
    if GetTime() - b.at > Post.BOUGHT_HOLD then Post.bought[e.group] = nil return nil end
    return b
end

--- Take the bought bait out of a list of listings or price points
--- ({ price, qty, auctionID, auctionQty }, cheapest first or not): an
--- item's listing by its auction ID (a price point keeps the rest listed
--- at that price), a stackable's quantity at its price - only when that
--- many are still shown there (otherwise the list is already without it).
--- Changes the list in place; true when something was taken out.
function Post.DropBought(b, list)
    if not (b and list) then return false end
    if b.auctionID then
        for i, l in ipairs(list) do
            if l.auctionID == b.auctionID then
                l.qty = l.qty - (l.auctionQty or l.qty)
                if l.qty <= 0 then
                    table.remove(list, i)
                else
                    l.auctionID, l.buyout, l.auctionQty = nil, nil, nil
                end
                return true
            end
        end
        return false
    end
    if not b.commodity then return false end
    local shown = 0
    for _, l in ipairs(list) do
        if l.price == b.price then shown = shown + (l.qty or 0) end
    end
    if shown < (b.qty or 0) or shown == 0 then return false end
    local left = b.qty
    for i = #list, 1, -1 do
        local l = list[i]
        if l.price == b.price and left > 0 then
            local take = math.min(left, l.qty or 0)
            l.qty, left = l.qty - take, left - take
            if l.qty <= 0 then table.remove(list, i) end
        end
    end
    return true
end

--- A reading with the bought bait taken out: lowest, mine, points, alt.
local function withoutBought(e, lowest, mine, points, alt)
    local b = Post.BoughtFor(e)
    if not (b and points) then return lowest, mine, points, alt end
    local copy = {}
    for i, p in ipairs(points) do
        copy[i] = { price = p.price, qty = p.qty, mine = p.mine, alt = p.alt,
            auctionID = p.auctionID, buyout = p.buyout, auctionQty = p.auctionQty }
    end
    if not Post.DropBought(b, copy) then return lowest, mine, points, alt end
    local first = copy[1]
    if not first then return nil, nil, nil, nil end
    return first.price, first.mine, copy, first.alt
end
Post.WithoutBought = withoutBought   -- (tests)

-- The bait purchase answered. Bought: the line is searched again - a fresh
-- search, so the game's own copy of the results (still showing the bait)
-- isn't taken for the answer - and priced from what's left with your rule
-- as usual; "checking the AH..." meanwhile. It used to search the plain
-- way: the refresh's at-once answer still held the bait, and the line was
-- priced under it again with BAIT? undone (Equinox 11-18). Not bought:
-- nothing changes.
-- Bait gone (bought, or sold to someone else): BAIT? isn't needed, and an
-- added line's rules price is worked out again. A price you typed stays.
local function baitCleared(e)
    local m = Post.manual[e.group]
    if m then
        m.pastBait = nil
        if m.addedPrice and m.price == m.addedPrice then
            m.price, m.addedPrice, m.addedWhy = nil, nil, nil
            e.manualPrice = nil
        end
    end
end

--- The bait listing BUY tried was refused: someone else bought it first
--- (Equinox 11-19: "Internal auction error." on a listing already sniped).
--- Left out of the line's readings (as a bought one is), the line priced
--- from what's left at once and searched again (fresh). "Busy" and "not
--- enough money" aren't about the listing: nothing changes. True = gone.
function Post.BaitGone(b, err)
    if not (b and b.auctionID) then return false end
    local E = (Enum and Enum.AuctionHouseError) or {}
    if err ~= nil and (err == E.IsBusy or err == E.NotEnoughMoney) then return false end
    local e = Post.byGroup and Post.byGroup[b.group]
    if not e or e.state == "posted" then return false end
    baitCleared(e)
    Post.bought[e.group] = { auctionID = b.auctionID, price = b.price, qty = b.qty, at = GetTime(), gone = true }
    if e.points then
        e.rawLowest, e.rawMine, e.points, e.rawAlt = withoutBought(e, e.rawLowest, e.rawMine, e.points, e.rawAlt)
    end
    Post.priceCache[e.itemID] = nil
    Post:ApplyLowest(e, e.rawLowest, e.rawMine, e.points, e.rawAlt)
    A.Say((e.name or "That item") .. ": already sold - someone else bought it. Checking the price again.")
    A.Search:Request(e.key, "sell", true, nil, nil, { fresh = true })
    A:Fire("POST_CHANGED")
    return true
end

A:On("PURCHASE_DONE", function(ok, itemID, qty, auctionID, err)
    local b = Post.baitBuy
    if not b then return end
    -- Only the answer about this purchase: a stackable says its item, an
    -- item its auction ID.
    if itemID and itemID ~= b.itemID then return end
    if auctionID and b.auctionID and auctionID ~= b.auctionID then return end
    if not itemID and not auctionID and GetTime() - b.at > 10 then Post.baitBuy = nil return end
    Post.baitBuy = nil
    if not ok then
        -- An item's listing refused: sold to someone else first.
        if b.auctionID then Post.BaitGone(b, err) end
        return
    end
    local e = Post.byGroup and Post.byGroup[b.group]
    if not e or e.state == "posted" then return end
    -- Bait gone: price it from what's left, with your rule as usual.
    baitCleared(e)
    Post.bought[e.group] = { auctionID = b.auctionID, commodity = b.commodity, price = b.price,
        qty = b.qty, at = GetTime() }
    -- What we hold now, without the bait: a reading that still shows it
    -- (and the timeout fallback) leaves it out.
    if e.points then
        e.rawLowest, e.rawMine, e.points, e.rawAlt = withoutBought(e, e.rawLowest, e.rawMine, e.points, e.rawAlt)
    end
    Post.priceCache[e.itemID] = nil
    e.state = "pricing"
    A.Say("bought the bait - checking " .. (e.name or "the price") .. " again.")
    A.Search:Request(e.key, "sell", true, nil, nil, { fresh = true })
    A:Fire("POST_CHANGED")
end)

-- Bait settings (or "Don't undercut your own alts", or what UNDERCUT takes
-- off: lines on UNDERCUT follow it) changed: look at every priced line again.
A:On("SETTINGS", function(path)
    if path ~= nil and not tostring(path):find("^post%.bait") and path ~= "post.treatAltsAsMine"
        and path ~= "post.undercut" and path ~= "post.cutBy" and path ~= "post.undercutPct" then return end
    local changed = false
    for _, e in ipairs(Post.entries) do
        if e.points and e.state ~= "posted" then
            Post:ApplyLowest(e, e.rawLowest, e.rawMine, e.points, e.rawAlt)
            changed = true
        end
    end
    if changed then A:Fire("POST_CHANGED") end
end)

--- Price a line from the cheapest listing: `mine` = it is yours, `alt` =
--- the key of your other character it belongs to (nil: someone else's).
function Post:ApplyLowest(e, lowest, mine, points, alt)
    e.rawLowest, e.rawMine, e.points, e.rawAlt = lowest, mine, points, alt
    -- Priced from a reading (an answer, a cached one, or none came back):
    -- a rescan that keeps readings (Post:Scan(true)) hands it on.
    e.hasReading = true
    e.altMatch = nil
    -- MATCH / UNDERCUT: set only when the cheapest is someone else's.
    e.cutMode, e.cutFrom = nil, nil
    local treatAlts = Post.TreatAltsAsMine()
    e.bait = Post.IsBait(points)
    local m = self.manual[e.group]
    e.pastBait = e.bait and m and m.pastBait or nil
    if e.pastBait then
        -- Auction » Posting "Past bait: price this far over the bait"
        -- (Krowe, 10-05): a % over the bait instead of the next real price,
        -- never above that price (less UNDERCUT when the line is on it).
        local over = A.Get("post.baitOver", 0) or 0
        if over > 0 then
            local next = points[2]
            local cap = ((next.mine and A.Get("post.matchOwn", true)) or (next.alt and treatAlts)) and next.price
                or math.max(1, next.price - lineCut(e, next.price))
            e.lowest = math.max(1, math.min(cap, math.floor(points[1].price * (1 + over / 100) + 0.5)))
            self:Price(e)
            return
        end
        lowest, mine, alt = points[2].price, points[2].mine, points[2].alt
    end
    if lowest then
        -- Don't undercut yourself: if the cheapest listing is yours, match it.
        if mine and A.Get("post.matchOwn", true) then
            e.lowest = lowest
        elseif alt and not mine and treatAlts then
            -- ...or your other character's (Don't undercut your own alts).
            e.lowest = lowest
            e.altMatch = { key = alt, price = lowest }
        else
            -- Someone else's: MATCH it, or UNDERCUT it (the line's choice).
            e.cutMode, e.cutFrom = self:CutMode(e), lowest
            -- (Never 0 or under: 1c at the least, the rounding lifts it to 1s.)
            e.lowest = math.max(1, lowest - lineCut(e, lowest))
        end
    else
        e.lowest = nil
    end
    self:Price(e)
end

--- Does a reply for `key` (nil for a commodity's) answer this entry? The
--- item, and the suffix the entry searched with: a reply for "of the Bear"
--- isn't one for "of the Eagle". (A key without a suffix may be any.)
local function answers(e, itemID, key)
    if e.itemID ~= itemID then return false end
    local replied = key and key.itemSuffix or 0
    return replied == 0 or replied == (e.key and e.key.itemSuffix or 0)
end

-- Replies are matched on the item and its suffix (answers). Which event
-- answered also settles whether it is a commodity: the bag check can say
-- "unknown" while the item's data is still loading, and a mismatch there
-- left it on "checking" for good.
--
-- Another window's searches answer here too (the live board's right-click,
-- the Market tab, the sniper). Their refreshes can come back empty for a
-- moment before the listings arrive, and a line priced a moment ago then
-- lost its price and blinked off the list and back (Parzival 11-15, while
-- right-clicking a tile). An empty answer for a line that isn't waiting on
-- its own search and had a price within EMPTY_HOLD seconds is ignored; the
-- list only redraws when an answer was for one of its lines.
Post.EMPTY_HOLD = 10
local function absorbListings(itemID, commodity, readAll, key)
    local touched = false
    for _, e in ipairs(Post.entries) do
        if e.state ~= "posted" and answers(e, itemID, key) then
            e.commodity = commodity
            -- (Bait bought a moment ago: left out if it still shows.)
            local lowest, mine, points, alt = withoutBought(e, readAll(e))
            local now = GetTime()
            local skip = not lowest and e.state ~= "pricing" and e.rawLowest
                and e.lowestAt and now - e.lowestAt < Post.EMPTY_HOLD
            if not skip then
                touched = true
                if lowest then e.lowestAt = now end
                Post:AbsorbOne(e, itemID, lowest, mine, points, alt)
            end
        end
    end
    if touched then
        Post:RefreshCheck()
        A:Fire("POST_CHANGED")
    end
end

--- One line's answer: remembered, recorded, priced.
function Post:AbsorbOne(e, itemID, lowest, mine, points, alt)
    local suffix = suffixOf(e)
    if suffix == 0 then
        Post.priceCache[itemID] = { lowest = lowest, mine = mine, points = points, alt = alt, at = GetTime() }
    end
    if lowest and suffix ~= "?" then A.Prices:Record(A.PriceKey(itemID, suffix), lowest) end
    self:ApplyLowest(e, lowest, mine, points, alt)
end

-- No answer from the server: price it without "Lowest on the AH" rather than
-- leave it waiting. Average seen or vendor price usually still applies.
A:On("SEARCH_TIMEOUT", function(key, kind)
    if kind ~= "sell" or not key then return end
    local changed = false
    for _, e in ipairs(Post.entries) do
        if answers(e, key.itemID, key) and e.state == "pricing" then
            if Post.CheckingBait(e) then
                -- The bait check got no answer: as it was; BUY checks again.
                Post.baitCheck = nil
                Post:ApplyLowest(e, e.rawLowest, e.rawMine, e.points, e.rawAlt)
                A.Say("no reply from the auction house about " .. (e.name or "that bait") .. " - click BUY to check again.")
            elseif Post.BoughtFor(e) then
                -- The check after a bait purchase: what we read before,
                -- without the bait (Equinox 11-18).
                Post:ApplyLowest(e, e.rawLowest, e.rawMine, e.points, e.rawAlt)
            elseif e.hasReading and Post:RefreshingLine(e) then
                -- REFRESH PRICES got no answer for it: the line keeps the
                -- reading it had, rather than losing "Lowest on the AH".
                Post:ApplyLowest(e, e.rawLowest, e.rawMine, e.points, e.rawAlt)
            else
                Post:ApplyLowest(e, nil)
            end
            if e.rule then e.rule = e.rule .. " (no AH reply)" end
            changed = true
        end
    end
    if changed then
        Post:RefreshCheck()
        A:Fire("POST_CHANGED")
    end
end)

A:On("COMMODITY_RESULTS", function(itemID)
    if not Post.scanned or not itemID then return end
    absorbListings(itemID, true, function()
        local r = AH.GetCommoditySearchResultInfo(itemID, 1)
        if not r then return end
        local listings, used = {}, {}
        local firstAlt
        for i = 1, math.min(AH.GetNumCommoditySearchResults(itemID) or 0, 60) do
            local x = AH.GetCommoditySearchResultInfo(itemID, i)
            if x and x.unitPrice then
                -- A tier only your other characters list (a mixed one is
                -- never treated as theirs).
                local alt
                if not x.containsOwnerItem then
                    alt = altOf(itemID, x.unitPrice, x.quantity or 1, x.owners, x.totalNumberOfOwners, used)
                end
                if i == 1 then firstAlt = alt end
                listings[#listings + 1] = { price = x.unitPrice, qty = x.quantity or 1,
                    mine = x.containsOwnerItem or nil, alt = alt }
            end
        end
        return r.unitPrice, r.containsOwnerItem, toPoints(listings), firstAlt
    end)
end)

--- The bait check's answer (ITEM_RESULTS, the server's - the search is
--- fresh): is the auction still listed? Said; one someone else bought is
--- left out of the line's later readings (the line was just priced from
--- this answer, which no longer has it).
local function settleBaitCheck(key)
    local c = Post.baitCheck
    if not (c and key and c.itemID == key.itemID) then return end
    local e = Post.byGroup and Post.byGroup[c.group]
    Post.baitCheck = nil
    if not e or e.state == "posted" then return end
    local still = false
    for i = 1, AH.GetNumItemSearchResults(key) or 0 do
        local r = AH.GetItemSearchResultInfo(key, i)
        if r and r.auctionID == c.auctionID then still = true break end
    end
    if still then
        A.Say((e.name or "The bait") .. " is still listed - click BUY to buy it.")
        return
    end
    baitCleared(e)
    Post.bought[e.group] = { auctionID = c.auctionID, at = GetTime(), gone = true }
    A.Say((e.name or "That item") .. ": already sold - someone else bought it. The line is priced from what's left.")
    if e.state ~= "pricing" then
        Post:ApplyLowest(e, e.rawLowest, e.rawMine, e.points, e.rawAlt)
        A:Fire("POST_CHANGED")
    end
end
Post.SettleBaitCheck = settleBaitCheck   -- (tests)

A:On("ITEM_RESULTS", function(key)
    if not Post.scanned or not key then return end
    absorbListings(key.itemID, false, function(e)
        -- Only listings of the same suffix ("of the Bear" vs "of the Eagle").
        -- None of its suffix listed: no lowest price (another suffix's is
        -- no guide - tomzi1, 0.11.3), so the next condition prices it.
        local best, bestMine
        local wantSuffix = suffixOf(e)
        local same, used = {}, {}
        -- The bait listing bought a moment ago, if the results still show it.
        local bought = Post.BoughtFor(e)
        local boughtID = bought and bought.auctionID
        for i = 1, AH.GetNumItemSearchResults(key) do
            local r = AH.GetItemSearchResultInfo(key, i)
            if r and r.buyoutAmount and r.buyoutAmount > 0 and not (boughtID and r.auctionID == boughtID) then
                local qty = A.ItemResultQty(r, key.itemID)
                local unit = r.buyoutAmount / qty
                -- A listing without a key of its own is of the key searched.
                local rKey = r.itemKey or key
                if (rKey.itemSuffix or 0) == wantSuffix then
                    -- How many are listed at it (bait is "only a few").
                    local avail = A.ItemResultAvail(r, key.itemID)
                    -- One of your other characters' (owner names, or its
                    -- saved listing at this exact price).
                    local alt = not r.containsOwnerItem
                        and altOf(key.itemID, unit, avail, r.owners, r.totalNumberOfOwners, used, wantSuffix) or nil
                    same[#same + 1] = { price = math.floor(unit + 0.5), qty = avail, mine = r.containsOwnerItem or nil,
                        alt = alt, auctionID = r.auctionID, buyout = r.buyoutAmount }
                    if not best or unit < best then best, bestMine = unit, r.containsOwnerItem end
                end
            end
        end
        -- Whose the cheapest is comes from its merged price line: a price
        -- your alt shares with someone else is someone else's (whichever
        -- came first in the results).
        if not best then return nil end
        local points = toPoints(same)
        return best, bestMine, points, points[1] and points[1].alt or nil
    end, key)
    -- BUY's check that the bait is still listed (Equinox 11-19).
    settleBaitCheck(key)
end)

-------------------------------------------------------------------- Post

local function durationIndex()
    return A.Get("post.duration", 2)
end

--- The line on the list for `e` (Equinox 11-22: POST NEXT keeps its place
--- by the item, not by where it was): `e` itself while listed, else the
--- line now holding its item (the same group, after a rescan) - or nil.
function Post:Live(e)
    if type(e) ~= "table" then return nil end
    for _, x in ipairs(self.entries) do if x == e then return e end end
    local g = e.group and self.byGroup and self.byGroup[e.group]
    if g then
        for _, x in ipairs(self.entries) do if x == g then return g end end
    end
    return nil
end

--- The entry POST NEXT posts: the one you clicked, or the first ready one.
--- A picked line still checking its price (REFRESH PRICES) stays picked;
--- one that can't post any more hands on to the next ready line after it.
function Post:Peek()
    local sel = self:Live(self.selected)
    if sel and (sel.state == "ready" or sel.state == "pricing") then
        self.selected = sel
        return sel
    end
    if sel then
        self.selected = self:ReadyAfter(sel)
        return self.selected
    end
    self.selected = nil
    for _, e in ipairs(self.entries) do
        if e.state == "ready" then return e end
    end
end

function Post:Select(e)
    self.selected = e
    A:Fire("POST_CHANGED")
end

--- The next ready line below `from`, wrapping round to the top. Working
--- down the list keeps going down, instead of jumping back up to lines you
--- skipped past. Found by its item (its group) when the line itself was
--- read again; `skip` (a set of lines) is passed over.
function Post:ReadyAfter(from, skip)
    local list, start = self.entries, 0
    for i, e in ipairs(list) do if e == from then start = i end end
    if start == 0 and type(from) == "table" and from.group then
        for i, e in ipairs(list) do if e.group == from.group then start = i break end end
    end
    for step = 1, #list do
        local e = list[(start + step - 1) % #list + 1]
        if e ~= from and not (skip and skip[e]) and e.state == "ready" then return e end
    end
end

--- SKIP: move the highlighted line to the WON'T POST panel (until
--- the next SCAN BAGS, or you click it there) and highlight the next one.
function Post:Skip()
    if not self:CanAct() then return end
    local cur = self:Peek()
    if not cur then return end
    local nxt = self:ReadyAfter(cur)
    local m = self.manual[cur.group] or {}
    self.manual[cur.group] = m
    m.skipped = true
    cur.userSkipped = true
    self:Price(cur)
    -- At the end of WON'T POST (Equinox 11-22).
    self:ToEnd(cur)
    self.selected = nxt
    A:Fire("POST_CHANGED")
end

--- HOLD (Equinox 11-24): like SKIP, but it lasts - the highlighted
--- line's item goes to WON'T POST for the hold length (settings: 2, 8 or
--- 24 hours), through SCAN BAGS and logins, and the sniper leaves it alone
--- meanwhile. Every line of that item (each suffix) is held. Returns the
--- line held, or nil.
function Post:Hold(e, seconds)
    if not self:CanAct() then return nil end
    local cur = e or self:Peek()
    if not (cur and cur.itemID) then return nil end
    local nxt = self:ReadyAfter(cur)
    A.Hold:Add(cur.itemID, seconds)
    for _, x in ipairs(self.entries or {}) do
        if x.itemID == cur.itemID then self:Price(x) end
    end
    self:ToEnd(cur)
    if self.selected == cur or not self.selected then self.selected = nxt end
    A:Fire("POST_CHANGED")
    return cur
end

--- A held line's hold, changed (seconds) or ended (nil): ended, its
--- lines come back to the list - priced again, at the end.
function Post:SetHold(e, seconds)
    if not (e and e.itemID) then return end
    if seconds then
        A.Hold:Add(e.itemID, seconds)
        A:Fire("POST_CHANGED")
        return
    end
    A.Hold:Remove(e.itemID)
    if e.heldScan then
        -- Read at SCAN BAGS while held (never priced): read its slots now.
        for i = #self.skipped, 1, -1 do
            if self.skipped[i] == e then table.remove(self.skipped, i) end
        end
        if self.byGroup and self.byGroup["h" .. e.itemID] == e then self.byGroup["h" .. e.itemID] = nil end
        if Post.FullScanBusy() then self:Scan(true) else self:Scan(true, e.itemID) end
        return
    end
    for _, x in ipairs(self.entries or {}) do
        if x.itemID == e.itemID then
            x.held = nil
            self:Price(x)
            self:ToEnd(x)
        end
    end
    A:Fire("POST_CHANGED")
end

--- Put a skipped line back in the list: at its end, and POST NEXT goes on
--- from the line it was on (Equinox 11-22: it used to jump to this one).
function Post:Unskip(e)
    local m = self.manual[e.group]
    if m then m.skipped = nil end
    e.userSkipped = nil
    self:Price(e)
    self:ToEnd(e)
    A:Fire("POST_CHANGED")
end

--- The lines that will (or did) post; skipped ones live in the side panel.
function Post:PostableList()
    local out = {}
    for _, e in ipairs(self.entries) do
        if e.state ~= "skipped" then out[#out + 1] = e end
    end
    return out
end

function Post:Counts()
    local ready, pricing, posted = 0, 0, 0
    for _, e in ipairs(self.entries) do
        if e.state == "ready" then ready = ready + 1
        elseif e.state == "pricing" then pricing = pricing + 1
        elseif e.state == "posted" then posted = posted + 1 end
    end
    local skipped = #self.skipped
    for _, e in ipairs(self.entries) do if e.state == "skipped" then skipped = skipped + 1 end end
    return ready, pricing, posted, skipped
end

--- The deposit for posting a line as it stands (its quantity, your
--- duration), from the auction house itself - the same numbers its own
--- sell window shows. Our estimate when it can't say. Kept per line until
--- the quantity or duration changes. (holyjezus, 10-04)
function Post:Deposit(e)
    if not e or not e.loc then return 0 end
    local duration = durationIndex()
    local qty = math.max(1, math.floor(tonumber(e.qty or e.count) or 1))
    local c = e.depositCache
    if c and c.duration == duration and c.qty == qty then return c.value end
    local value
    if e.loc:IsValid() then
        local ok, dep
        if e.commodity and AH.CalculateCommodityDeposit then
            ok, dep = pcall(AH.CalculateCommodityDeposit, e.itemID, duration, qty)
        elseif not e.commodity and AH.CalculateItemDeposit then
            ok, dep = pcall(AH.CalculateItemDeposit, e.loc, duration, qty)
        end
        if ok and type(dep) == "number" then value = dep end
    end
    if not value then
        local each = A.Market and A.Market.Deposit and A.Market.Deposit(e.vendor) or 0
        value = (tonumber(each) or 0) * qty
    end
    e.depositCache = { duration = duration, qty = qty, value = value }
    return value
end

--- The deposits for every line still to post.
function Post:DepositTotal()
    local total = 0
    for _, e in ipairs(self.entries) do
        if e.state == "ready" then total = total + self:Deposit(e) end
    end
    return total
end

--- TO POST (a CurseForge comment 11-19: "a similar gold tally for the
--- Posting tab that shows the amount before you post", as TSM has): the
--- lines that will post added up, each at its price x its quantity, as My
--- auctions' "N listed  ~X if they all sell" does for what's up. Only
--- lines ready to post with a price: not WON'T POST / CAN'T POST (ignored,
--- held for an alt, refused), not posted, and not ones still checking
--- prices (counted in `checking`). gross: prices x quantities; net: what
--- that brings if it all sells, after the auction house's 5% cut (an item
--- that doesn't stack is a listing per copy, each cut on its own);
--- deposit: what posting them all costs (Post:Deposit).
function Post:ReadyTotal()
    local t = { count = 0, gross = 0, net = 0, deposit = 0, checking = 0 }
    local Mail = A.Mail
    local function cut(total)
        return (Mail and Mail.Net and Mail.Net(total)) or math.floor(total * 0.95 + 0.5)
    end
    for _, e in ipairs(self.entries) do
        if e.state == "ready" then
            local price = tonumber(e.price)
            local qty = math.max(1, math.floor(tonumber(e.qty or e.count) or 1))
            if price and price > 0 then
                t.count = t.count + 1
                t.gross = t.gross + math.floor(price * qty + 0.5)
                if e.commodity then
                    t.net = t.net + cut(math.floor(price * qty + 0.5))
                else
                    t.net = t.net + cut(math.floor(price + 0.5)) * qty
                end
                local ok, dep = pcall(self.Deposit, self, e)
                if ok and tonumber(dep) then t.deposit = t.deposit + dep end
            end
        elseif e.state == "pricing" then
            t.checking = t.checking + 1
        end
    end
    return t
end

--- TO POST's line: "18 lines  ·  ~42g 10s if they all sell (after the 5%
--- cut)  ·  deposits 1g 2s" ("" before a scan; "nothing ready to post").
function Post.ReadyTotalText(t)
    local dim = A.ccRole("textDim")
    if not t then return "" end
    local text
    if t.count == 0 then
        text = dim .. "nothing ready to post|r"
    else
        text = t.count .. (t.count == 1 and " line" or " lines") .. "  \194\183  "
            .. A.ccRole("accent") .. "~" .. A.Money(t.net) .. "|r"
            .. dim .. " if they all sell (after the 5% cut)|r"
        if t.deposit > 0 then
            text = text .. "  \194\183  deposits " .. A.Money(t.deposit)
        end
    end
    if t.checking > 0 then
        text = text .. dim .. "  (" .. t.checking .. " still checking prices)|r"
    end
    return text
end

--- Every skipped entry: the ones the AH refuses and the ones the
--- conditions turned down.
function Post:SkippedList()
    local out = {}
    for _, e in ipairs(self.entries) do if e.state == "skipped" then out[#out + 1] = e end end
    for _, e in ipairs(self.skipped) do out[#out + 1] = e end
    return out
end

--- WON'T POST: what you (or your conditions, or your ignore list) held
--- back - each can be clicked back into the list.
--- A WON'T POST line's kind, for "Group WON'T POST by kind" (Equinox
--- 11-24): held for a while first, then skipped by you, then never
--- (your ignore list), then what your rules or your alts hold back.
local function wontKind(e)
    if e.held then return 1 end
    if e.userSkipped then return 2 end
    if e.ignored then return 3 end
    return 4
end
Post.WontKind = wontKind   -- (the view's headings, tests)

function Post:WontPostList()
    local out = {}
    for _, e in ipairs(self.entries) do if e.state == "skipped" then out[#out + 1] = e end end
    for _, e in ipairs(self.skipped) do if e.ignored or e.held then out[#out + 1] = e end end
    -- In the order they came (a line moved here goes at the end) - or by
    -- kind, that order within each kind.
    if A.Get("post.wontByKind", false) then
        table.sort(out, function(a, b)
            local ka, kb = wontKind(a), wontKind(b)
            if ka ~= kb then return ka < kb end
            return byOrder(a, b)
        end)
    else
        table.sort(out, byOrder)
    end
    return out
end

--- CAN'T POST: what the auction house won't take at all (soulbound, quest
--- items, your hearthstone) and protected profession tools.
function Post:CantPostList()
    local out = {}
    for _, e in ipairs(self.skipped) do if not e.ignored and not e.held then out[#out + 1] = e end end
    return out
end

--- Where the posting tab is, which decides what can be pressed:
---   "idle"      nothing scanned yet - only SCAN BAGS
---   "scanning"  prices still coming in - nothing, so no post goes out
---               before its price is known
---   "ready"     something to post - everything
---   "done"      the list is worked through - SCAN BAGS, or click a
---               WON'T POST item back in
function Post:Phase()
    if not self.scanned then return "idle" end
    local ready, pricing = self:Counts()
    if pricing > 0 then return "scanning" end
    if ready > 0 or self.pendingPost then return "ready" end
    return "done"
end

--- Posting or skipping allowed right now?
function Post:CanAct()
    return self:Phase() == "ready"
end

--- The copy of an item that doesn't stack at a bag location, read the way
--- SCAN BAGS read it: { link, priced = what its price was worked out for
--- (item, enchant, suffix, item level - sameItemKey), suffix, guid } -
--- or nil when any of it can't be read. (Wohee audit AH-02, 11-26.)
local function readCopy(loc, itemID)
    local link = linkAt(loc)
    if not link then return nil end
    local key
    if AH and AH.GetItemKeyFromItem then
        local okK, k = pcall(AH.GetItemKeyFromItem, loc)
        if not (okK and type(k) == "table") then return nil end
        key = k
    end
    local suffix = 0
    if A.SuffixOf then
        local okS, s = pcall(A.SuffixOf, itemID, link, { itemKey = key })
        if not okS or s == nil then return nil end
        suffix = s
    end
    return { link = link, priced = sameItemKey(itemID, link, key, suffix), suffix = suffix, guid = guidAt(loc) }
end
Post.ReadCopy = readCopy   -- (tests)

local function stillThere(e)
    if not e.loc or not e.loc:IsValid() then return false end
    if C_Item and C_Item.DoesItemExist and not C_Item.DoesItemExist(e.loc) then return false end
    -- Wohee audit (AH-02, 11-25): the same item but another random suffix
    -- (or an ID we can't read) in that slot was posted at this line's
    -- price. The copy there must be this line's item AND suffix.
    if not (C_Item and C_Item.GetItemID) then return true end
    local id = C_Item.GetItemID(e.loc)
    if id ~= e.itemID then return false end
    -- Stackables are all alike: any of them is this line's.
    if e.commodity then return true end
    -- Wohee audit (AH-02, 11-26): the ID and suffix weren't enough - a copy
    -- with another enchant or item level put in that slot after SCAN BAGS
    -- was posted at the price worked out for the first. Now the copy there
    -- must be one SCAN BAGS read for this line (one of its links, and its
    -- very copy when the game can say), priced for exactly this line
    -- (item, enchant, suffix, item level). Anything that can't be read:
    -- not posted - SCAN BAGS again.
    local c = readCopy(e.loc, id)
    if not c then return false end
    if not (type(e.links) == "table" and e.links[c.link] == true) then return false end
    if e.priced and c.priced ~= e.priced then return false end
    if type(e.guids) == "table" and next(e.guids) ~= nil and not (c.guid and e.guids[c.guid]) then return false end
    if not A.SuffixOf then return true end
    local want = e.suffix
    if want == nil then want = (e.key and e.key.itemSuffix) or 0 end
    local have = c.suffix
    -- Fail closed (Parzival 11-25): "?" (a suffix whose name isn't known)
    -- equals "?" whatever the two suffixes are. Then only a copy with one
    -- of the very links SCAN BAGS read for this line is this line's
    -- (checked above).
    if have == "?" or want == "?" then return true end
    return have == want
end
Post.StillThere = stillThere   -- (tests)

--- Is a post waiting on its confirm still about the copy it priced? The
--- slot holds the same item, and (anything that doesn't stack) the same
--- link it had when it was posted. (Parzival 11-25, fail closed.)
--- Wohee audit (AH-02, 11-26): an item that doesn't stack with no link
--- read at the post was confirmed unchecked, and another suffix, enchant
--- or item level under the same link wasn't seen. Now the copy must read
--- as it did at the post - its link, what it was priced as, and its very
--- copy when the game can say - or it isn't confirmed.
function Post.SameCopy(p)
    local loc = p and p.loc
    if not (loc and loc.IsValid and loc:IsValid()) then return false end
    if C_Item and C_Item.DoesItemExist and not C_Item.DoesItemExist(loc) then return false end
    local itemID = p.entry and p.entry.itemID
    if C_Item and C_Item.GetItemID then
        if not itemID or C_Item.GetItemID(loc) ~= itemID then return false end
    end
    if p.commodity then return true end
    if p.link == nil then return false end
    local c = readCopy(loc, itemID)
    if not c or c.link ~= p.link then return false end
    if p.priced and c.priced ~= p.priced then return false end
    if p.guid and c.guid ~= p.guid then return false end
    return true
end

--- Post the next ready entry. Must be called from a click or key press.
function Post:Next()
    if not A.IsOpen() then return end
    if self.busy and GetTime() - self.busy.at < 5 then return end
    self.busy = nil
    -- The key binding can't be greyed out like the button: hold it here.
    if self:Phase() == "scanning" then
        A.Say("still checking prices - one moment.")
        return
    end

    -- A post the server wanted confirmed goes first.
    if self.pendingPost then
        local p = self.pendingPost
        self.pendingPost = nil
        -- Fail closed (Parzival 11-25): the confirm box can sit open while
        -- you move things in your bags, and the confirm posts whatever is
        -- in that slot now at this price. Only the very copy it priced.
        if not Post.SameCopy(p) then
            A.Say(((p.entry and p.entry.name) or "That item") .. " moved in your bags while the confirm was up - not posted. Post it again.")
            A:Fire("POST_CHANGED")
            return
        end
        self.busy = { entry = p.entry, at = GetTime(), quantity = p.quantity, want = p.want }
        local was = A.From(A.hoodFrom or p.from or "Posting")
        if p.commodity then
            AH.ConfirmPostCommodity(p.loc, p.duration, p.quantity, p.price)
        else
            AH.ConfirmPostItem(p.loc, p.duration, p.quantity, nil, p.price)
        end
        A.From(was)
        return
    end

    local e = self:Peek()
    if not e then
        A.Say(self.scanned and "nothing left to post." or "scan your bags first.")
        return
    end
    -- A line kept after part of it posted: its slot may be empty now -
    -- the rest is found in your bags (Post:Relocate) instead of a rescan.
    if e.postedSome and not self:Relocate(e) then
        A.Say((e.name or "That item") .. " isn't in your bags any more - scanning again.")
        self:Scan()
        return
    end
    if not stillThere(e) then
        A.Say(e.name .. " moved in your bags - scanning again.")
        self:Scan()
        return
    end
    self:PostEntry(e)
end

--- A line's own POST button (Parzival 11-15): post that line now without
--- picking it first. The same path and checks as POST NEXT - it picks the
--- line and posts it, one click, one post. Returns true when it went.
function Post:PostLine(e)
    if not (e and e.state == "ready") then return false end
    local listed = false
    for _, x in ipairs(self.entries) do if x == e then listed = true break end end
    if not listed then return false end
    if self.busy and GetTime() - self.busy.at < 5 then return false end
    if self.pendingPost then
        A.Say("confirm or cancel the post waiting first (CONFIRM POST).")
        return false
    end
    self.selected = e
    local was = self.busy
    self:Next()
    return self.busy ~= nil and self.busy ~= was and self.busy.entry == e
end

-- Is this bag slot's item one of this line's? (Its item, and for an item
-- that doesn't stack, one of the links the line was read with.)
local function lineHas(e, info, bag, slot)
    if not info or info.itemID ~= e.itemID then return false end
    if e.commodity or not e.links then return true end
    local link = info.hyperlink or F.API.GetContainerItemLink(bag, slot)
    return link ~= nil and e.links[link] == true
end

--- A line kept after a post (some still in your bags): find what's left,
--- in whichever slots it is now. Its count follows your bags and its QTY
--- is kept, never more than you have. False when none is left (or it was
--- set aside for an alt - those take a rescan).
function Post:Relocate(e)
    if not e or e.asideFor then return false end
    local locs, seen, n = {}, {}, 0
    -- Slots the post just used can still be locked for a moment: an
    -- unlocked slot of the same link is taken first.
    for pass = 1, 2 do
        for _, bag in ipairs(POST_BAGS) do
            for slot = 1, (F.API.GetContainerNumSlots(bag) or 0) do
                local info = F.API.GetContainerItemInfo(bag, slot)
                if lineHas(e, info, bag, slot) then
                    local locked = info.isLocked and true or false
                    if pass == 1 then n = n + (info.stackCount or 1) end
                    if locked == (pass == 2) then
                        local link = info.hyperlink or F.API.GetContainerItemLink(bag, slot) or "?"
                        -- One slot per link, as SCAN BAGS reads them (a stackable: one).
                        local k = e.commodity and "c" or link
                        if not seen[k] then
                            seen[k] = true
                            locs[#locs + 1] = itemLocation(bag, slot)
                        end
                    end
                end
            end
        end
    end
    if n < 1 or not locs[1] then return false end
    e.loc = locs[1]
    if not e.commodity then e.locs, e.locIndex = locs, 1 end
    -- Never more than the line said was left: the bags can still show the
    -- copies just posted for a moment.
    e.count = math.min(n, tonumber(e.count) or n)
    e.qty = math.max(1, math.min(e.qty or e.count, e.count))
    local m = e.group and self.manual[e.group]
    if m and m.qty then m.qty = math.min(m.qty, e.count) end
    e.depositCache = nil
    return true
end

--- Add an item straight from your bags (Parzival 11-15): dropped on the
--- Posting page, or right-clicked in your bags while Posting is open. No
--- SCAN BAGS needed - with no list yet, the list is just what you add.
--- WON'T POST's rules don't hold it back (your conditions, the ignore
--- list, a SKIP, an alt wanting it), as clicking it there doesn't; what the
--- auction house won't take still can't go. Returns true, or false and why.
function Post:AddFromBag(bag, slot)
    if not A.IsOpen() then return false, "open the auction house first." end
    if bag == nil or slot == nil then return false, "that isn't an item from your bags." end
    local inBags = false
    for _, b in ipairs(POST_BAGS) do if b == bag then inBags = true break end end
    local info = F.API.GetContainerItemInfo(bag, slot)
    local itemID = info and (info.itemID or F.API.GetContainerItemID(bag, slot))
    if not itemID then return false, "that isn't an item from your bags." end
    local link = info.hyperlink or F.API.GetContainerItemLink(bag, slot)
    local name = F.API.GetItemInfo(link or itemID)
    name = name or ("item " .. itemID)
    if not inBags then return false, name .. " isn't in your bags - only items in your bags can be posted." end
    local loc = itemLocation(bag, slot)
    if not loc or not AH.IsSellItemValid(loc, false) then
        return false, name .. " can't go on the auction house: " .. (loc and whyNot(loc, itemID) or "can't read that bag slot") .. "."
    end
    if Post.ProtectTools() and Post.IsProfessionTool(itemID, name) then
        return false, name .. " is a profession tool - it's protected from posting ("
            .. (F.Registry:Get("bags") and "Bags \194\187 Professions" or "Auction \194\187 Posting") .. ")."
    end
    self.added[itemID] = true
    -- Refused by the auction house earlier: adding it is another try.
    for _, x in ipairs(self.skipped) do
        if x.refused and x.itemID == itemID and x.group then self.refusedGroups[x.group] = nil end
    end
    -- A SCAN BAGS on its way picks it up (and keeps it: it's added after).
    if self.clearing then
        A.Say(name .. " added to the Posting list.")
        return true
    end
    if not self.scanned then self.onlyAdded = true end
    -- Only the new item needs a price check: the lines already priced keep
    -- their readings (Equinox 11-18: re-pricing everything was a wait and
    -- wasted auction house messages).
    self:Scan(self.scanned and true or nil)
    self.selected = nil
    for _, e in ipairs(self.entries) do
        if e.itemID == itemID then
            -- A SKIP of it is undone (a SKIP after this lasts as usual).
            if e.userSkipped then
                local m = self.manual[e.group]
                if m then m.skipped = nil end
                e.userSkipped = nil
                self:Price(e)
            end
            -- Picked for POST NEXT when its price is in.
            if e.state == "ready" and not self.selected then self.selected = e end
        end
    end
    A.Say(name .. " added to the Posting list.")
    A:Fire("POST_CHANGED")
    return true
end

--- POSTING NEVER LOCKS YOUR BAGS (Parzival 11-17): a line is only a note of
--- an item - nothing of ours picks it up or locks it. But a right-click in
--- your bags while Posting is up hands the item to Blizzard's own (hidden)
--- sell window too, which locks it: greyed out, and bag sorting stepped
--- round it until the auction house closed. That lock is let go here. Never
--- while the item is on the cursor (you're moving it), while a post of it
--- is on its way or waiting to be confirmed, or with the mail or trade
--- window open (an item being sent is locked for a reason). True when a
--- lock was let go.
local function sameSlot(loc, bag, slot)
    if not (loc and loc.GetBagAndSlot) then return false end
    local ok, b, s = pcall(loc.GetBagAndSlot, loc)
    return ok and b == bag and s == slot
end
function Post.ReleaseLock(bag, slot)
    local CI = C_Item
    if bag == nil or slot == nil or not (CI and CI.UnlockItem and CI.IsLocked) then return false end
    for _, name in ipairs({ "SendMailFrame", "TradeFrame" }) do
        local f = _G[name]
        if f and f.IsShown and f:IsShown() then return false end
    end
    if C_Cursor and C_Cursor.GetCursorItem then
        local ok, cur = pcall(C_Cursor.GetCursorItem)
        if ok and sameSlot(cur, bag, slot) then return false end
    end
    local busy = Post.busy
    if busy and busy.entry and GetTime() - (busy.at or 0) < 5 and sameSlot(busy.entry.loc, bag, slot) then return false end
    local pend = Post.pendingPost
    if pend and sameSlot(pend.loc, bag, slot) then return false end
    local loc = itemLocation(bag, slot)
    if not loc then return false end
    local okL, locked = pcall(CI.IsLocked, loc)
    if not (okL and locked) then return false end
    return pcall(CI.UnlockItem, loc) and true or false
end

--- Every bag slot holding this item lets go of its lock (a Posting line
--- taken off - right-click, CLEAR). How many were let go.
function Post.ReleaseItem(itemID)
    if not itemID then return 0 end
    local n = 0
    for _, bag in ipairs(POST_BAGS) do
        for slot = 1, (F.API.GetContainerNumSlots(bag) or 0) do
            local info = F.API.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID and info.isLocked and Post.ReleaseLock(bag, slot) then n = n + 1 end
        end
    end
    return n
end

--- The first bag slot holding this item (the same link when one is given):
--- bag, slot - or nil. (An item dropped from somewhere that doesn't say
--- its slot.)
function Post.FindInBags(itemID, link)
    if not itemID then return nil end
    local first
    for _, bag in ipairs(POST_BAGS) do
        for slot = 1, (F.API.GetContainerNumSlots(bag) or 0) do
            local info = F.API.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID then
                local l = info.hyperlink or F.API.GetContainerItemLink(bag, slot)
                if not link or l == link then return bag, slot end
                first = first or { bag, slot }
            end
        end
    end
    if first then return first[1], first[2] end
    return nil
end

--- CLEAR (Parzival 11-15): an empty Posting list. Nothing is posted or
--- searched; SCAN BAGS (or adding an item) starts a new one. A post already
--- on its way still finishes.
function Post:Clear()
    -- (What you added from your bags lets go of any lock - Parzival 11-17.)
    for itemID in pairs(self.added) do pcall(Post.ReleaseItem, itemID) end
    self.only, self.onlyAdded = nil, nil
    wipe(self.entries)
    wipe(self.skipped)
    wipe(self.manual)
    wipe(self.added)
    self.byGroup = {}
    self.selected, self.pendingPost = nil, nil
    self.scanned = false
    self.scanToken, self.clearing, self.autoPending = nil, nil, nil
    self.refreshing = nil
    A:Fire("POST_CHANGED")
end

--- Post one line now (a click's key press is what the server needs).
--- Next() posts the list's next line; PostAgain() a sold item again.
function Post:PostEntry(e)
    local available = AH.GetAvailablePostCount(e.loc) or e.count
    -- QUEST ITEMS (westor3 11-26), the last word for every way of posting
    -- (Posting, POST AGAIN, the Market tab, the sniper's SELL): what your
    -- quests need is never posted, unless you said post it anyway.
    if not (e.postForAlt or e.anyway) then
        local keep, quests = Post.QuestKeep(e.itemID)
        if keep > 0 then
            local have = e.commodity and (tonumber(available) or 0) or (tonumber(e.count) or 1)
            local spare = have - keep
            if spare < 1 then
                local why = string.format("%s not posted - %s and you carry %d.", e.name or "That item",
                    Post.QuestKeepText(quests), have)
                Post.lastQuestWhy = why
                A.Say(why)
                return false
            end
            if e.commodity then available = math.min(available, spare) end
        end
    end
    local want = e.qty or available
    local quantity = math.max(1, math.min(want, available))
    local duration = durationIndex()
    self.busy = { entry = e, at = GetTime(), quantity = quantity, want = want }
    local needsConfirm
    -- Who posts (UNDER THE HOOD): the caller's A.From (the Market tab, the
    -- sniper's SELL targets), else Posting.
    local from = A.hoodFrom or "Posting"
    local was = A.From(from)
    if e.commodity then
        needsConfirm = AH.PostCommodity(e.loc, duration, quantity, e.price)
    else
        -- Never under 1s on an item that doesn't stack (see roundTo).
        e.price = silverPrice(e.price, e, true)
        if e.roundedFrom and not Post.toldSilver then
            Post.toldSilver = true
            A.Say(string.format("%s posts at %s, not %s: the auction house refuses gear, bags and other items that don't stack under 1s - the game's rule for now.",
                e.name or "This item", A.MoneyPlain(e.price), A.MoneyPlain(e.roundedFrom)))
        end
        needsConfirm = AH.PostItem(e.loc, duration, quantity, nil, e.price)
    end
    A.From(was)
    if needsConfirm then
        -- The copy as it read at the post (AH-02, 11-26): the confirm
        -- checks it's still that one (Post.SameCopy).
        local copy = (not e.commodity) and readCopy(e.loc, e.itemID) or nil
        self.pendingPost = { entry = e, loc = e.loc, duration = duration, quantity = quantity,
            want = want, price = e.price, commodity = e.commodity, from = from,
            link = copy and copy.link or nil, priced = copy and copy.priced or nil, guid = copy and copy.guid or nil }
    end
    A:Fire("POST_CHANGED")
    return true
end

--- HELD ON THE POSTING SIDE (Equinox 11-24: "the items listed in my POST
--- AGAIN options include items in my Won't category"): is this sold item
--- held back from posting? -> { where = "WON'T POST" or "CAN'T POST",
--- why = the reason } or nil. POST AGAIN never checked, so a sale whose
--- item sat in WON'T POST posted at one click.
---   - A line of the Posting list for the item (the same suffix when it
---     has one) says it: held there (your rules, your SKIP, held for an
---     alt, your ignore list, a protected profession tool) - or on the
---     list, which isn't held: you brought it back or added it yourself.
---   - No line (Posting not scanned this visit): your posting ignore list,
---     a protected profession tool, an alt that wants it (alts.holdBack).
--- Your posting rules (minimum, vendor...) only hold an item once SCAN
--- BAGS has priced it, so without a scan only those three are known.
function Post.HeldFor(s)
    if type(s) ~= "table" or not s.itemID then return nil end
    local id = s.itemID
    local suffix = 0
    if A.SuffixOf then
        local ok, x = pcall(A.SuffixOf, id, s.link, { name = s.name })
        if ok and x ~= nil then suffix = x end
    end
    local exactHeld, anyHeld, exactLive, anyLive
    for _, e in ipairs(Post.entries) do
        if e.itemID == id then
            local es = suffixOf(e)
            local same = e.commodity or es == suffix or es == "?" or suffix == "?"
            if e.state == "skipped" then
                local h = { where = "WON'T POST", why = (e.heldForAlt and Post.HeldText(e)) or e.reason or "held back on the Posting tab", line = e }
                anyHeld = anyHeld or h
                if same then exactHeld = exactHeld or h end
            else
                anyLive = true
                if same then exactLive = true end
            end
        end
    end
    -- The side list: your ignore list (WON'T POST) and CAN'T POST (a
    -- protected tool...) - one line per item, whatever its suffix. A line
    -- the auction house refused isn't held: SCAN BAGS tries it again.
    for _, e in ipairs(Post.skipped) do
        if e.itemID == id and not e.refused then
            local h = { where = e.ignored and "WON'T POST" or "CAN'T POST", why = e.reason or "held back on the Posting tab", line = e }
            anyHeld = anyHeld or h
            exactHeld = exactHeld or h
        end
    end
    if exactLive then return nil end
    if exactHeld then return exactHeld end
    if anyHeld and not anyLive then return anyHeld end
    if anyLive then return nil end
    -- Not on the Posting tab: what's known without a scan.
    if A.Ignore and A.Ignore:Has(id) then
        return { where = "WON'T POST", why = "On your posting ignore list" }
    end
    if Post.ProtectTools() and Post.IsProfessionTool(id, s.name) then
        return { where = "CAN'T POST", why = "Profession tool - protected" }
    end
    local w = Post.AltWant(s.link, id)
    if w then return { where = "WON'T POST", why = Post.HeldText({ altWant = w }) or "Held back for an alt" } end
    return nil
end

--- The SOLD list's POST AGAIN (UI/SoldView.lua, ROOKIE 10-16): the same
--- item, as many as sold (or what's left in your bags), at the price it
--- sold for. Returns false and a reason when it can't. An item held back
--- on the Posting side (Post.HeldFor - Equinox 11-24) isn't posted unless
--- `anyway` (its POST ANYWAY click) - and posting it anyway never takes it
--- out of WON'T POST: the ignore list, your SKIP and your rules stay.
--- The bag copies POST AGAIN may post for a sale: same item AND same
--- suffix (2.8.15 - it took the first copy of the item whatever its
--- suffix, so an "of the Bear" sale could post your "of the Monkey" at the
--- Bear's price). On Forever the suffix is a bonus ID, so the names tell
--- (A.SuffixOf). A sale whose suffix isn't known ("?") matches nothing.
--- -> count (unlocked), the first one's ItemLocation, copies of other suffixes.
function Post.SaleCopies(sold)
    local count, loc, others = 0, nil, 0
    if not (sold and sold.itemID) then return 0, nil, 0 end
    local want = (A.SuffixOf and A.SuffixOf(sold.itemID, sold.link, { name = sold.name })) or 0
    for _, bag in ipairs(POST_BAGS) do
        for slot = 1, (F.API.GetContainerNumSlots and F.API.GetContainerNumSlots(bag) or 0) do
            local info = F.API.GetContainerItemInfo(bag, slot)
            if info and info.itemID == sold.itemID and not info.isLocked then
                local have = (A.SuffixOf and A.SuffixOf(sold.itemID, info.hyperlink, { bag = bag, slot = slot })) or 0
                if have == want and want ~= "?" then
                    count = count + (info.stackCount or 1)
                    if not loc then loc = itemLocation(bag, slot) end
                else
                    others = others + (info.stackCount or 1)
                end
            end
        end
    end
    return count, loc, others
end

function Post:PostAgain(sold, anyway)
    if not A.IsOpen() then return false, "open the auction house first." end
    if self.busy and GetTime() - self.busy.at < 5 then return false, "still posting - one moment." end
    if not (sold and sold.itemID and sold.unit) then return false, "no price for that sale." end
    if not anyway then
        local held = Post.HeldFor(sold)
        if held then
            return false, string.format("%s not posted - it's held in %s (%s). Its POST ANYWAY posts it.",
                sold.name or "That item", held.where, held.why)
        end
    end
    local count, loc, others = Post.SaleCopies(sold)
    if not loc or count < 1 then
        if others > 0 then
            return false, string.format("no %s in your bags - only other suffixes of it, and those aren't posted at this one's price.",
                sold.name or "copy of that item")
        end
        return false, (sold.name or "That item") .. " isn't in your bags."
    end
    local commodity = AH.GetItemCommodityStatus(loc) == COMMODITY
    local qty = math.max(1, math.min(sold.qty or 1, commodity and count or 1))
    if self:PostEntry({
        again = sold, itemID = sold.itemID, link = sold.link, name = sold.name or "?",
        loc = loc, count = count, qty = qty, price = sold.unit, commodity = commodity,
        anyway = anyway or nil,
    }) == false then return false, Post.lastQuestWhy end
    return true
end

--- MONEY SAFETY (2.8.8, audit 11-19): the Market tab's POST keeps to your
--- minimum (Auction » Posting's minimum conditions) and never posts where
--- a vendor pays more after the 5% cut. "Below minimum: Skip" refuses;
--- "Post at the minimum" raises the price. Returns price, true - or
--- price, false and why.
function Post.StackFloor(itemID, price)
    local vendor
    if F.VendorPrice then
        local ok, v = pcall(F.VendorPrice, itemID, true)   -- (learned, else the item data's)
        vendor = ok and v or nil
    else
        local get = (F.API and F.API.GetItemInfo) or (C_Item and C_Item.GetItemInfo)
        if get then
            local ok, v = pcall(function() return select(11, get(itemID)) end)
            vendor = ok and v or nil
        end
    end
    vendor = tonumber(vendor) or 0
    local entry = { itemID = itemID, vendor = vendor > 0 and vendor or nil, commodity = true }
    local cond = A.Conditions and A.Conditions.Get and A.Conditions:Get()
    local minP, minRule = firstPrice(entry, cond and cond.min)
    local skip = A.Get("post.belowMin", "skip") == "skip"
    if minP and price < minP then
        if skip then
            return price, false, string.format("not posted - %s is under your minimum %s (%s).", A.MoneyPlain(roundTo(price, false, false)),
                A.MoneyPlain(roundTo(minP, true, false)), A.Conditions.Describe(minRule))
        end
        price = minP
    end
    if vendor > 0 and math.floor(price * 0.95) < vendor then
        if skip then
            return price, false, string.format("not posted - at %s a vendor pays more (%s each).",
                A.MoneyPlain(roundTo(price, false, false)), A.MoneyPlain(vendor))
        end
        price = math.ceil(vendor / 0.95) + 1
    end
    return price, true
end

--- The Market tab's POST button (Parzival 11-13 / Walord): every one of a
--- stackable in your bags as one post, at `price` each (the Market works
--- the price out: 1c under the price you clicked, or under the cheapest
--- other seller). Must be called from a click, like every post. Returns
--- false and a reason when it can't.
function Post:PostStack(itemID, price, name)
    if not A.IsOpen() then return false, "open the auction house first." end
    if self.busy and GetTime() - self.busy.at < 5 then return false, "still posting - one moment." end
    if not (itemID and price and price > 0) then return false, "no price for that yet." end
    local loc, count = nil, 0
    for _, bag in ipairs(POST_BAGS) do
        for slot = 1, (F.API.GetContainerNumSlots and F.API.GetContainerNumSlots(bag) or 0) do
            local info = F.API.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID and not info.isLocked then
                count = count + (info.stackCount or 1)
                if not loc then loc = itemLocation(bag, slot) end
            end
        end
    end
    if not loc or count < 1 then return false, (name or "That item") .. " isn't in your bags." end
    if AH.GetItemCommodityStatus and AH.GetItemCommodityStatus(loc) ~= COMMODITY then
        return false, "only stackables (cloth, ore, herbs...) post from the Market tab."
    end
    local floorOk, floorWhy
    price, floorOk, floorWhy = Post.StackFloor(itemID, price)
    if not floorOk then return false, floorWhy end
    if self:PostEntry({
        market = true, itemID = itemID, name = name or "?",
        loc = loc, count = count, qty = count, price = roundTo(price, true, false), commodity = true,
    }) == false then return false, Post.lastQuestWhy end
    return true
end

--- How many of an item are in your bags that could be posted (bags and
--- the reagent bag, not soulbound). The sniper's SELL targets count with it.
function Post.InBags(itemID)
    if not itemID then return 0 end
    local n = 0
    for _, bag in ipairs(POST_BAGS) do
        for slot = 1, (F.API.GetContainerNumSlots and F.API.GetContainerNumSlots(bag) or 0) do
            local info = F.API.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID and not info.isBound then n = n + (info.stackCount or 1) end
        end
    end
    return n
end

--- The sniper's SELL targets (Parzival 11-14 / Walord): post one of its
--- finds from your bags at `price` each - a stackable as one post of up to
--- `want` (all you carry when nil), anything else one listing. Called from
--- the wheel's notch (Sniper:Next), like every post. The sniper has already
--- checked the price against your minimum; the item rule (1s floor on what
--- doesn't stack) only ever rounds it up. Returns true, nil, how many - or
--- false and a reason.
function Post:PostSniper(itemID, price, name, want, key)
    if not A.IsOpen() then return false, "open the auction house first." end
    if self.busy and GetTime() - self.busy.at < 5 then return false, "still posting - one moment." end
    if not (itemID and price and price > 0) then return false, "no price for that yet." end
    -- Fail closed (Parzival 11-25): the price was read from one suffix's
    -- listings ("of the Eagle"), and the first copy of the item in your
    -- bags was posted at it, whatever its suffix ("of the Monkey"). Only
    -- copies of the same suffix post now; a suffix whose name isn't known
    -- ("?") posts only a copy whose name is the find's own.
    local wantSuffix = 0
    if A.SuffixOf then
        local ok, s = pcall(A.SuffixOf, itemID, nil, { itemKey = type(key) == "table" and key or nil, name = name })
        wantSuffix = (ok and s ~= nil) and s or "?"
    end
    local wantName = type(name) == "string" and string.lower(name) or nil
    local loc, count, others = nil, 0, 0
    for _, bag in ipairs(POST_BAGS) do
        for slot = 1, (F.API.GetContainerNumSlots and F.API.GetContainerNumSlots(bag) or 0) do
            local info = F.API.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID and not info.isLocked and not info.isBound then
                local link = info.hyperlink or (F.API.GetContainerItemLink and F.API.GetContainerItemLink(bag, slot))
                local same
                if wantSuffix == "?" then
                    local shown = type(link) == "string" and link:match("|h%[(.-)%]|h")
                    same = wantName ~= nil and type(shown) == "string" and string.lower(shown) == wantName
                else
                    local have = (A.SuffixOf and A.SuffixOf(itemID, link, { bag = bag, slot = slot })) or 0
                    same = have == wantSuffix
                end
                if same then
                    count = count + (info.stackCount or 1)
                    if not loc then loc = itemLocation(bag, slot) end
                else
                    others = others + (info.stackCount or 1)
                end
            end
        end
    end
    if (not loc or count < 1) and others > 0 then
        return false, "only other suffixes of " .. (name or "it") .. " are in your bags - not posted at this one's price."
    end
    if not loc or count < 1 then return false, (name or "That item") .. " isn't in your bags." end
    local commodity = AH.GetItemCommodityStatus and AH.GetItemCommodityStatus(loc) == COMMODITY or false
    local qty = commodity and math.max(1, math.min(count, tonumber(want) or count)) or 1
    -- (What your quests need stays: PostEntry refuses, or posts the spare.)
    local keep = Post.QuestKeep(itemID)
    if keep > 0 and commodity then qty = math.max(1, math.min(qty, count - keep)) end
    if self:PostEntry({
        sniper = true, itemID = itemID, name = name or "?",
        loc = loc, count = count, qty = qty, price = commodity and roundTo(price, true, false) or price,
        commodity = commodity,
    }) == false then return false, Post.lastQuestWhy end
    return true, nil, qty
end

A:On("AUCTION_HOUSE_AUCTION_CREATED", function()
    local b = Post.busy
    if b and b.entry then
        -- On this character's saved list at once, for your other
        -- characters (A.AltAH; the next full read replaces it).
        local L = A.AltAH
        if L and L.AddPosted and b.quantity then
            pcall(L.AddPosted, b.entry.itemID, b.entry.link, b.quantity, b.entry.price, durationIndex(), b.entry.commodity,
                (not b.entry.commodity) and suffixOf(b.entry) or nil)
        end
        -- A sniper SELL post isn't a line of this list: the sniper counts it.
        if b.entry.sniper then
            Post.busy = nil
            A:Fire("SNIPER_POSTED", b.entry.itemID, b.quantity, b.entry.price, b.entry.name)
            A:Fire("POST_CHANGED")
            return
        end
        -- A Market tab post isn't a line of this list either.
        if b.entry.market then
            Post.busy = nil
            A:Fire("POST_CHANGED")
            A:Fire("MARKET_POSTED", b.entry.itemID, b.quantity, b.entry.price)
            return
        end
        -- A POST AGAIN from the SOLD list isn't a line of this list.
        if b.entry.again then
            b.entry.again.reposted = (b.entry.again.reposted or 0) + b.quantity
            -- POSTED ANYWAY (Equinox 11-24): the item stays held - its WON'T
            -- POST line stays where it is with what's left in your bags,
            -- and the ignore list, your SKIP and your rules aren't touched.
            if b.entry.anyway then
                local held = Post.HeldFor(b.entry.again)
                local line = held and held.line
                if line and tonumber(line.count) then
                    line.count = math.max(0, line.count - (b.quantity or 0))
                end
                A.Say(string.format("%s posted anyway - it stays in %s (%s).", b.entry.name or "That item",
                    held and held.where or "WON'T POST", held and held.why or "held back"))
            end
            Post.busy = nil
            A:Fire("POST_CHANGED")
            A:Fire("SOLD_CHANGED")
            return
        end
        -- One line, copies with different links: the next link's slot
        -- posts the rest on the next click (that link's copies are all
        -- gone when fewer posted than wanted).
        local e = b.entry
        local left = b.want and b.quantity and (b.want - b.quantity)
        if left and left > 0 and e.locs and (e.locIndex or 1) < #e.locs then
            e.locIndex = (e.locIndex or 1) + 1
            e.loc = e.locs[e.locIndex]
            e.count = math.max(left, e.count - b.quantity)
            e.qty = left
            Post.busy = nil
            A:Fire("POST_CHANGED")
            return
        end
        -- Some still in your bags (Parzival 11-15): the line stays active -
        -- its "in bags" count goes down, its QTY stays (never more than is
        -- left) and its price stays, so its POST posts again at once. It
        -- finds the rest in your bags when it next posts (Post:Relocate).
        local remaining = (tonumber(e.count) or 0) - (b.quantity or 0)
        if remaining > 0 and e.group then
            e.count = remaining
            e.qty = math.max(1, math.min(e.qty or remaining, remaining))
            local m = Post.manual[e.group]
            if m and m.qty then m.qty = math.min(m.qty, remaining) end
            e.postedSome = (e.postedSome or 0) + (b.quantity or 0)
            e.depositCache = nil
            Post.selected = Post:ReadyAfter(e)
            Post.busy = nil
            A:Fire("POST_CHANGED")
            return
        end
        b.entry.state = "posted"
        -- What you typed for it was for that post; the next scan starts over.
        Post.manual[b.entry.group] = nil
        -- Carry on down the list from the line just posted.
        Post.selected = Post:ReadyAfter(b.entry)
        Post.busy = nil
        A:Fire("POST_CHANGED")
    end
end)

-- The server asks for confirmation (usually an unusual price). Blizzard's
-- own box can't confirm our post, so ours replaces it; its Accept click is
-- the key press the confirm needs.
A:On("AUCTION_HOUSE_POST_WARNING", function()
    local p = Post.pendingPost
    if not p then return end
    C_Timer.After(0, function()
        if StaticPopup_Visible and StaticPopup_Visible("AUCTION_HOUSE_POST_WARNING") then
            StaticPopup_Hide("AUCTION_HOUSE_POST_WARNING")
        end
        Post.busy = nil
        A.Buy.Confirm(string.format("The auction house wants you to confirm this post:\n\n%s at %s each.",
            p.entry.name, A.Money(p.price)), function() Post:Next() end,
            function() Post.pendingPost = nil end, { title = "Confirm post", yesText = "POST" })
    end)
end)

--- The auction house turned the post in progress down ("Internal auction
--- error" and the like): that line goes to CAN'T POST with the reason, so
--- POST NEXT goes on to the next one instead of trying it again and again
--- (holyjezus, 10-04: one refused item jammed the whole list). A new SCAN
--- BAGS tries it again.
local function refused(why)
    local b = Post.busy
    Post.pendingPost = nil
    Post.busy = nil
    local e = b and b.entry
    if not e or GetTime() - (b.at or 0) > 10 or e.state ~= "ready" then
        A:Fire("POST_CHANGED")
        return
    end
    -- POST NEXT goes on from the line after it (found while it's listed).
    local nxt = Post.selected == e and Post:ReadyAfter(e) or nil
    for i, x in ipairs(Post.entries) do
        if x == e then table.remove(Post.entries, i) break end
    end
    e.state = "skipped"
    e.refused = true
    e.reason = "The auction house refused it: " .. (why or "no reason given") .. " - SCAN BAGS tries again"
    Post.skipped[#Post.skipped + 1] = e
    Post:ToEnd(e)
    -- Automatic rescans (an item moved) keep it out until SCAN BAGS.
    if e.group then Post.refusedGroups[e.group] = e.reason end
    if Post.selected == e then Post.selected = nxt end
    A.Say((e.name or "that item") .. ": the auction house refused it (" .. (why or "no reason given")
        .. "). Moved to CAN'T POST - POST NEXT goes on with the next item.")
    A.ErrNote("A post was refused by the auction house: " .. (why or "no reason given"),
        { item = e.name and tostring(e.name) or nil })
    A:Fire("POST_CHANGED")
end

A:On("AUCTION_HOUSE_POST_ERROR", function()
    refused(nil)
end)

--- The auction house was only busy (a full scan running, say): that post
--- didn't go out, but nothing is wrong with the item - the line stays to
--- post again, never CAN'T POST (Equinox 11-19).
local function busyAgain()
    local b = Post.busy
    Post.pendingPost = nil
    Post.busy = nil
    local e = b and b.entry
    A.Say(((e and e.name) or "That item") .. ": not posted - the auction house is busy"
        .. (Post.FullScanBusy() and " (a full scan is running)" or "") .. ". Press POST again in a moment.")
    A:Fire("POST_CHANGED")
end
Post.BusyAgain = busyAgain   -- (tests)

local function isBusyText(message)
    return type(message) == "string" and message:lower():find("busy", 1, true) and true or false
end

A:On("AUCTION_HOUSE_SHOW_ERROR", function(err)
    if not Post.busy then return end
    local E = (Enum and Enum.AuctionHouseError) or {}
    if err ~= nil and err == (E.IsBusy or 7) then busyAgain() return end
    local text = A.Buy and A.Buy.ErrorText and A.Buy.ErrorText(err) or nil
    if isBusyText(text) then busyAgain() return end
    refused(text)
end)

-- Some refusals only come as the red line at the top of the screen.
local uiErr = CreateFrame("Frame")
uiErr:RegisterEvent("UI_ERROR_MESSAGE")
uiErr:SetScript("OnEvent", function(_, _, _, message)
    if type(message) ~= "string" or (issecretvalue and issecretvalue(message)) then return end
    -- The bait BUY's listing refused only as the red line (no auction house
    -- error event): sold to someone else first (Equinox 11-19). Only just
    -- after our purchase; the red line itself is left alone.
    local b = Post.baitBuy
    if b and b.auctionID and GetTime() - b.at < 3 then
        local low = message:lower()
        if message == _G.ERR_AUCTION_DATABASE_ERROR or low:find("auction", 1, true) or low:find("not found", 1, true) then
            Post.baitBuy = nil
            if A.Buy and A.Buy.busy and A.Buy.busy.kind == "item" and A.Buy.busy.auctionID == b.auctionID then
                A.Buy.busy = nil
            end
            Post.BaitGone(b)
            return
        end
    end
    if not Post.busy then return end
    local db = _G.ERR_AUCTION_DATABASE_ERROR
    if message == db or message:lower():find("auction", 1, true) then
        if isBusyText(message) then busyAgain() else refused(message) end
    end
end)

--- Start over: no list, no typed prices or quantities, fresh AH prices.
function Post:Reset()
    self.only, self.onlyAdded = nil, nil
    wipe(self.entries)
    wipe(self.skipped)
    wipe(self.manual)
    wipe(self.added)
    wipe(self.priceCache)
    self.selected, self.busy, self.pendingPost = nil, nil, nil
    self.scanned = false
    -- A SCAN BAGS still waiting to start doesn't (nor one waiting for a
    -- full scan).
    self.scanToken, self.clearing = nil, nil
    self.scanWait = nil
    self.refreshing = nil
end

--- SCAN BAGS AND A FULL SCAN (Equinox 11-19): "A scan bags attempt will
--- fail, with most items being sent to Can't, if the scan bags button is
--- pressed while a full AH scan is underway." While the full scan
--- (SCAN AH, C_AuctionHouse.ReplicateItems) runs, SCAN BAGS waits - the
--- button says "waiting for the full scan..." - and runs by itself, with a
--- chat line, once the scan is done. A bag scan that was pricing when a
--- full scan started is done again afterwards, so nothing it read during
--- the scan is kept. A post refused only because the auction house is
--- busy is "try again", never CAN'T POST.
function Post.FullScanBusy()
    local M = A.Market
    return (M and M.Scanning and M:Scanning()) and true or false
end

--- A SCAN BAGS waiting for the full scan ("fresh", "scan" or "keep" -
--- what runs once it's done), or nil.
function Post:WaitingForFullScan()
    return self.scanWait and self.scanWait.kind or nil
end

local function runWaitingScan()
    local w = Post.scanWait
    if not w then return end
    if not A.IsOpen() then
        -- The auction house closed: nothing to scan into.
        Post.scanWait = nil
        A:Fire("POST_CHANGED")
        return
    end
    if Post.FullScanBusy() then return end
    Post.scanWait = nil
    if w.kind == "refresh" then
        A.Say("the full scan is done - refreshing your Posting prices now.")
        Post:RefreshPrices()
        return
    end
    A.Say("the full scan is done - scanning your bags now.")
    if w.kind == "fresh" then
        Post:FreshScan()
    else
        Post:Scan(w.kind == "keep" or nil)
        -- REFRESH PRICES asked for too: every line checked again, fresh.
        if w.refresh then Post:RefreshPrices() end
        A:Fire("POST_CHANGED")
    end
end
Post.RunWaitingScan = runWaitingScan   -- (tests)

-- Checked every half second while a scan waits (the auction house closing
-- mid-scan ends the full scan without a word).
local function pollWait()
    if not Post.scanWait then return end
    runWaitingScan()
    if Post.scanWait then C_Timer.After(0.5, pollWait) end
end

--- Hold a bag scan until the full scan is done. "fresh" (SCAN BAGS) wins
--- over the automatic ones; chat says so once. "refresh" (REFRESH PRICES)
--- keeps the list: an automatic rescan waiting with it runs first, then
--- the refresh (w.refresh); SCAN BAGS starts over, so it covers it.
function Post.WaitForFullScan(kind)
    local w = Post.scanWait
    if w then
        if kind == "refresh" then
            if w.kind ~= "fresh" and w.kind ~= "refresh" then w.refresh = true end
        elseif kind == "fresh" then
            w.kind, w.refresh = kind, nil
        elseif w.kind == "refresh" then
            w.kind, w.refresh = kind, true
        elseif kind == "scan" and w.kind == "keep" then
            w.kind = kind
        end
    else
        Post.scanWait = { kind = kind, at = GetTime() }
        if kind == "refresh" then
            A.Say("REFRESH PRICES waits for the full auction house scan (the auction house can't price your bags while it runs) - it starts by itself when the scan is done.")
        else
            A.Say("SCAN BAGS waits for the full auction house scan (the auction house can't price your bags while it runs) - it starts by itself when the scan is done.")
        end
        C_Timer.After(0.5, pollWait)
    end
    A:Fire("POST_CHANGED")
end

-- The button's state follows the full scan; a scan waiting runs the moment
-- it's done. A full scan that starts while your bags are being priced:
-- they're priced again once it's done.
A:On("MARKET_SCAN_STARTED", function()
    if Post.scanned and Post:Phase() == "scanning" and not Post.scanWait then
        -- (A REFRESH PRICES under way: refreshed again after, list kept.)
        Post.WaitForFullScan(Post:RefreshLeft() > 0 and "refresh" or "scan")
    end
    A:Fire("POST_CHANGED")
end)
A:On("MARKET_UPDATED", function()
    if Post.scanWait then runWaitingScan() end
    A:Fire("POST_CHANGED")
end)
A:On("MARKET_SCAN_FAILED", function()
    if Post.scanWait then runWaitingScan() end
    A:Fire("POST_CHANGED")
end)

--- A scan you asked for starts clean; the automatic rescans (after an
--- ignore, or an item moving) keep what you typed.
---
--- The old list is cleared on screen first ("Scanning your bags..."), and
--- the new one comes a moment later (Walord, 10-06: the old scan stayed
--- up until the new one replaced it, which looked like nothing happened).
function Post:FreshScan()
    -- Not while a full scan runs (Equinox 11-19): it starts by itself as
    -- soon as the scan is done. The list on screen stays as it is.
    if Post.FullScanBusy() then
        Post.WaitForFullScan("fresh")
        return
    end
    self:Reset()
    -- Anything the auction house refused gets another try.
    wipe(self.refusedGroups)
    -- ForeverForge Bags asked for just its auction-house sections.
    local only = self.autoPending
    self.autoPending = nil
    self.clearing = true
    A:Fire("POST_CHANGED")
    local token = {}
    self.scanToken = token
    C_Timer.After(0.2, function()
        -- A newer SCAN BAGS (or the auction house closing) took over.
        if Post.scanToken ~= token then return end
        Post.clearing = nil
        if not A.IsOpen() then A:Fire("POST_CHANGED") return end
        Post.only = only
        Post:Scan()
    end)
end

--- REFRESH PRICES (a CurseForge comment 11-20: "refreshing posting prices
--- to align with new Match/Undercut without having to rescan the bag,
--- because rescanning the bag resets the manually-entered quantity
--- amounts"). Every line still to post is searched again - fresh, so the
--- game's own old copy of the results isn't taken for the answer - and
--- priced by your rules from the new reading. The list itself stays: each
--- line's quantity, a price you typed ("Your price"), MATCH / UNDERCUT,
--- MATCH over your maximum, SKIP, what's held for an alt, and the WON'T /
--- CAN'T POST sides. Lines already posted (and a post on its way) are left
--- alone. The searches go through the usual queue (the server's throttle
--- has the say); a full scan running: it waits, as SCAN BAGS does.
--- Returns true when started (or set to start after the full scan).
function Post:RefreshPrices()
    if not A.IsOpen() or not self.scanned or self.clearing then return false end
    if Post.FullScanBusy() then
        Post.WaitForFullScan("refresh")
        return true
    end
    local busy = self.busy and GetTime() - (self.busy.at or 0) < 5 and self.busy.entry or nil
    local pending = self.pendingPost and self.pendingPost.entry or nil
    local groups, n = {}, 0
    for _, e in ipairs(self.entries) do
        if e.state ~= "posted" and e.key and e.group and e ~= busy and e ~= pending then
            self.priceCache[e.itemID] = nil
            -- SKIPped by you: stays in WON'T POST (its reading still updates).
            if not e.userSkipped then
                e.state = "pricing"
                -- Every line stays where it is (Equinox 11-23: REFRESH
                -- PRICES re-sorted the list): only the prices are read
                -- again. A line on the list keeps its place (a WON'T POST
                -- rule it now breaks is a warning on it); SCAN BAGS sorts.
                groups[e.group] = true
                n = n + 1
            end
            A.Search:Request(e.key, "sell", nil, nil, nil, { fresh = true })
        end
    end
    if n == 0 then
        self.refreshing = nil
        A.Say("nothing on the Posting list to refresh - SCAN BAGS reads your bags.")
        A:Fire("POST_CHANGED")
        return false
    end
    self.refreshing = { groups = groups, total = n, at = GetTime() }
    A:Fire("POST_CHANGED")
    return true
end

--- Lines a REFRESH PRICES is still waiting on (0 when none runs). Given up
--- on after REFRESH_GIVEUP seconds, like any search that never answers.
Post.REFRESH_GIVEUP = 120
function Post:RefreshLeft()
    local r = self.refreshing
    if not r then return 0 end
    if GetTime() - (r.at or 0) > Post.REFRESH_GIVEUP then return 0 end
    local left = 0
    for _, e in ipairs(self.entries) do
        if e.group and r.groups[e.group] and e.state == "pricing" then left = left + 1 end
    end
    return left
end

--- Is this line part of the REFRESH PRICES under way?
function Post:RefreshingLine(e)
    local r = self.refreshing
    return (r and type(e) == "table" and e.group and r.groups[e.group]) and true or false
end

--- A REFRESH PRICES whose lines have all answered: done, said once.
function Post:RefreshCheck()
    local r = self.refreshing
    if not r or self:RefreshLeft() > 0 then return end
    self.refreshing = nil
    A.Say("prices refreshed - " .. r.total .. (r.total == 1 and " line" or " lines")
        .. ", your quantities and choices kept.")
end

--- ForeverForge Bags: open the posting tab with only the items `wants(bag,
--- slot)` picks, priced as usual. Posting still takes a click each; what
--- the conditions turn down is offered one at a time (UI/AskPost.lua).
function A.AutoPost(wants)
    if not A.IsOpen() or type(wants) ~= "function" then return false end
    local W = A.Window
    Post.autoPending = wants
    if W.frame and W.frame:IsShown() and W.current == "post" then
        Post:FreshScan()
    elseif W.frame and W.frame:IsShown() then
        W:Select("post")
    else
        -- Opens straight onto the posting tab, which scans on show.
        W.current = "post"
        W:UseOurs()
    end
    if Post.autoPending then
        -- Nothing picked it up (the tab didn't scan): do it now.
        Post:FreshScan()
    end
    W:SetStatus("Posting your Bags sections set to the auction house - SCAN BAGS lists everything.")
    return true
end

A:On("CLOSED", function()
    Post:Reset()
    -- What you brought back from WON'T POST is kept until now (11-22).
    wipe(Post.keptByYou)
end)

--- You brought a line back from WON'T POST (a click there, POST THEM TOO):
--- its rules don't send it back - not on a rescan either - until the
--- auction house closes; it says what it breaks instead (Equinox 11-22).
function Post:KeepByYou(e)
    if type(e) ~= "table" or not e.group then return end
    Post.keptByYou[e.group] = true
    e.keptByYou, e.listed = true, true
end
