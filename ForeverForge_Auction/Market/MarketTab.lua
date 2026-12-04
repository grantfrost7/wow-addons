--[[---------------------------------------------------------------------------
    ForeverForge Auction - Market/MarketTab.lua

    The Market tab's logic (Parzival's "Watcher/Watchlist" idea in
    #suggestions, and Walord's "reset the market" design - 11-13). The
    screen itself is UI/MarketView.lua.

    A live screen for the few STACKABLE items (cloth, ore, herbs...) you
    trade - never gear:
      Watch   each item's cheapest prices, with how many are listed at each
              (a "tier"), checked again every few seconds while the tab is
              on screen.
      Reset   click the first price you DON'T want to pay (in code: the
              wall). One click buys every one cheaper than it; one click
              posts everything in your bags 1c under it.

    Sharing the server (Parzival's measurements, 11-14: the server takes
    one message at a time, its "ready" lock clearing about every 0.73 s):
      - Searches only while the Market tab is on screen, one at a time,
        round the cards in turn; each card at most every N seconds
        (market.refresh). The server's own "ready" paces them (A.Search);
        there is no per-minute count any more (round 8: "pausing: 60
        searches this minute" for no reason). When the server drops a
        message or its lock stays shut long (A.ServerStrained: the slower
        limit after ~20 searches in a row), the tab rests a moment.
      - They go through A.Search (Query.lua) as kind "market": the
        throttle, retries and Pending("market") apply. Leaving the tab
        drops the ones not sent yet (Search:Drop).
      - While the tab is on screen the sniper doesn't look (it still buys
        what it found: Sniper.PausedForMarket) - but with GO on, a card's
        search of an EXACT or SELL target's item is the sniper's search
        for it (Sniper.AdoptSearch, round 8): its finds queue as usual;
        while the Sniper tab is on screen the Market sends nothing (it
        isn't on screen).

    Buying: the server buys "the cheapest N", not "everything under a
    price". So the Buy button asks for exactly how many are listed under
    the clicked price (yours left out - you can't buy your own), with
    maxUnit = that price less 1c, and Buy.lua checks the server's quote
    against the total the button showed (marketQuote there): dearer by more
    than "Pay at most" allows, cheaper (more turned up under the price,
    unless "If more appears" says buy), or over "Most per purchase" -
    cancelled, said why in one line, looked at again at once; the button
    shows the new amount and flashes. A new purchase needs a new click.

    No flicker (Parzival 11-14): while a card's item is looked at again it
    keeps its prices, Buy and Post; only a real answer replaces them, and
    "None listed" needs an answer that really has none (MT.Read). The
    tab's status line says it's live while on screen, how often, and when
    the last answer came (MT.LiveText).

    Saved: the watch list, account-wide (A.DB().marketWatch, ordered item
    IDs). The clicked prices are for this session only.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local AH = C_AuctionHouse

local MT = {
    state = {},      -- itemID -> { tiers = { { price, qty, own } }, at } from the last answer
    walls = {},      -- itemID -> the clicked price (this session)
    asked = {},      -- itemID -> when its last search was asked for
    sent = {},       -- when each search of the last minute was asked for
    flashAt = {},    -- itemID -> when its Buy amount last changed
    lastPlan = {},   -- itemID -> "qty:total" of the Buy button, to see it change
    cursor = 0,      -- round the cards in turn
}
A.MarketTab = MT

local COMMODITY_STATUS = (Enum and Enum.ItemCommodityStatus) or {}
local COMMODITY = COMMODITY_STATUS.Commodity or 2
local NOT_COMMODITY = COMMODITY_STATUS.Item or 1
MT.MAX_WATCH = 50
MT.ONLY_STACKABLES = "only stackables (cloth, ore, herbs...) can be watched"

------------------------------------------------------------------ Settings

local function clamp(v, lo, hi, def)
    v = tonumber(v) or def
    return math.max(lo, math.min(hi, v))
end

--- How many tiers a card shows (3-10).
function MT.Tiers() return math.floor(clamp(A.Get("market.tiers", 6), 3, 10, 6)) end
--- Seconds between two searches for the same card.
function MT.RefreshSecs() return clamp(A.Get("market.refresh", 3), 1, 60, 3) end
--- How much over the Buy button's total a quote may be: 0, 1, 2 or 5 (%).
function MT.PayAtMost() return clamp(A.Get("market.payAtMost", 0), 0, 50, 0) end
--- A cheaper quote (more listed under the price): "cancel" or "buy".
function MT.CheaperAppeared() return A.Get("market.cheaperAppeared", "cancel") == "buy" and "buy" or "cancel" end
--- The most one Market purchase may cost (copper; 0 = no limit).
function MT.MaxSpend() return math.max(0, math.floor(tonumber(A.Get("market.maxSpend", 0)) or 0)) end
--- What Post prices at: "wall" (1c under the clicked price) or "undercut".
function MT.PostAt() return A.Get("market.postAt", "wall") == "undercut" and "undercut" or "wall" end

------------------------------------------------------------------ Items

--- The auction house's key for an item (a plain one: stackables have no
--- level or suffix).
function MT.Key(itemID)
    if AH and AH.MakeItemKey then
        local ok, key = pcall(AH.MakeItemKey, itemID)
        if ok and type(key) == "table" then return key end
    end
    return { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
end

local function itemInfo(item)
    local get = F.API and F.API.GetItemInfo
    if not get or not item then return nil end
    local ok, name, link, quality, _, _, _, _, maxStack, _, icon = pcall(get, item)
    if not ok then return nil end
    return name, link, quality, maxStack, icon
end

--- An item's name (the auction house's, the game's or core's item index),
--- or nil while none of them has it yet.
function MT.Name(itemID)
    local name = itemInfo(itemID)
    if name then return name end
    if A.IsOpen() and A.KeyInfo then
        local ok, info = pcall(A.KeyInfo, MT.Key(itemID))
        if ok and info and info.name then return info.name end
    end
    local IX = F.ItemIndex
    if IX and IX.Name then
        local ok, n = pcall(IX.Name, IX, itemID)
        if ok and type(n) == "string" then return n end
    end
    return nil
end

--- Icon and quality, when known.
function MT.Look(itemID)
    local _, _, quality, _, icon = itemInfo(itemID)
    if (not icon) and A.IsOpen() and A.KeyInfo then
        local ok, info = pcall(A.KeyInfo, MT.Key(itemID))
        if ok and info then return info.icon, info.quality end
    end
    return icon, quality
end

--- Is it a stackable the auction house trades as one (a commodity)? true,
--- false, or nil when nothing can tell yet. In order: the bag slot's own
--- answer, the auction house's, core's item index (stack size, and never
--- bind-on-pickup or quest items), the game's item data.
function MT.IsStackable(itemID, loc)
    itemID = tonumber(itemID)
    if not itemID then return false end
    if loc and AH and AH.GetItemCommodityStatus then
        local ok, s = pcall(AH.GetItemCommodityStatus, loc)
        if ok and s == COMMODITY then return true end
        if ok and s == NOT_COMMODITY then return false end
    end
    if A.IsOpen() and A.KeyInfo and AH and AH.GetItemKeyInfo then
        local ok, info = pcall(A.KeyInfo, MT.Key(itemID))
        if ok and info and info.isCommodity ~= nil then return info.isCommodity and true or false end
    end
    local IX = F.ItemIndex
    if IX and IX.Info then
        local ok, info = pcall(IX.Info, IX, itemID)
        if ok and type(info) == "table" then
            if info.bonding == 1 or info.bonding == 4 then return false end
            return (info.stack or 1) > 1
        end
    end
    local _, _, _, maxStack = itemInfo(itemID)
    if type(maxStack) == "number" then return maxStack > 1 end
    return nil
end

--------------------------------------------------------------- Watch list

--- The watch list: item IDs in card order (account-wide).
function MT.List()
    local db = A.DB()
    if type(db.marketWatch) ~= "table" then db.marketWatch = {} end
    local list, seen = db.marketWatch, {}
    -- Anything that isn't an item number, and doubles, go.
    for i = #list, 1, -1 do
        local id = tonumber(list[i])
        if not id or seen[id] then table.remove(list, i) else list[i] = id; seen[id] = true end
    end
    return list
end

function MT.Has(itemID)
    itemID = tonumber(itemID)
    if not itemID then return false end
    for _, id in ipairs(MT.List()) do if id == itemID then return true end end
    return false
end

--- Watch an item. Returns true, or false and why (in plain words).
--- Stackables only, each once. `quiet`: no search straight away and no
--- redraw (FROM BAGS / FROM SNIPER add many, then redraw once; the
--- round of searches picks them up).
function MT.Add(itemID, loc, quiet)
    itemID = tonumber(itemID)
    if not itemID then return false, "that isn't an item." end
    if MT.Has(itemID) then return false, (MT.Name(itemID) or "that item") .. " is already on your Market tab." end
    local stack = MT.IsStackable(itemID, loc)
    if stack == false then return false, MT.ONLY_STACKABLES .. " - " .. (MT.Name(itemID) or "that item") .. " isn't one." end
    if stack == nil then return false, "the game is still loading that item - try again in a moment." end
    local list = MT.List()
    if #list >= MT.MAX_WATCH then return false, "your Market tab is full (" .. MT.MAX_WATCH .. " items) - take one off first." end
    list[#list + 1] = itemID
    if not quiet then
        MT.RefreshNow(itemID)
        A:Fire("MARKET_TAB_CHANGED")
    end
    return true
end

--- Watch the item in a link ("|Hitem:2589:...", "item:2589").
function MT.AddLink(link, loc)
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    if not id then return false, "that isn't an item." end
    return MT.Add(id, loc)
end

function MT.Remove(itemID)
    itemID = tonumber(itemID)
    local list = MT.List()
    for i, id in ipairs(list) do
        if id == itemID then
            table.remove(list, i)
            MT.walls[itemID], MT.state[itemID], MT.asked[itemID] = nil, nil, nil
            MT.lastPlan[itemID], MT.flashAt[itemID] = nil, nil
            A:Fire("MARKET_TAB_CHANGED")
            return true
        end
    end
    return false
end

--- Move a card up (-1) or down (+1).
function MT.Move(itemID, delta)
    itemID = tonumber(itemID)
    local list = MT.List()
    for i, id in ipairs(list) do
        if id == itemID then
            local j = i + (delta or 0)
            if j < 1 or j > #list or j == i then return false end
            list[i], list[j] = list[j], list[i]
            A:Fire("MARKET_TAB_CHANGED")
            return true
        end
    end
    return false
end

--------------------------------------------------------- Bags, bank, sniper

--- Your bag slots holding each item: { [itemID] = { n, loc, bound } }.
--- Kept until the bags change.
local bagCache

local function itemLocation(bag, slot)
    if ItemLocation and ItemLocation.CreateFromBagAndSlot then
        local ok, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
        if ok then return loc end
    end
end

function MT.Bags()
    if bagCache then return bagCache end
    local out = {}
    local api = F.API or {}
    local bags = api.PlayerBags and api.PlayerBags() or { 0, 1, 2, 3, 4 }
    for _, bag in ipairs(bags) do
        local slots = api.GetContainerNumSlots and api.GetContainerNumSlots(bag) or 0
        for slot = 1, slots or 0 do
            local info = api.GetContainerItemInfo and api.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if id then
                local e = out[id]
                if not e then
                    e = { n = 0 }
                    out[id] = e
                end
                e.n = e.n + (info.stackCount or 1)
                if info.isBound then e.bound = true end
                if not e.loc then e.loc = itemLocation(bag, slot) end
            end
        end
    end
    bagCache = out
    return out
end

function MT.ForgetBags() bagCache = nil end

--- How many of an item are in your bags.
function MT.BagCount(itemID)
    local e = MT.Bags()[itemID]
    return e and e.n or 0
end

--- This character's bank as core last read it: { [itemID] = n } (core's
--- inventory record, nil-checked).
function MT.Bank()
    local inv = type(ForeverForgeDB) == "table" and ForeverForgeDB.inventory
    local key = F.PlayerKey and F.PlayerKey()
    local rec = type(inv) == "table" and key and inv[key]
    local bank = type(rec) == "table" and rec.bank
    return type(bank) == "table" and bank or {}
end

local function canSell(itemID, e)
    if e and e.bound then return false end
    if e and e.loc and AH and AH.IsSellItemValid and A.IsOpen() then
        local ok, valid = pcall(AH.IsSellItemValid, e.loc, false)
        if ok and valid == false then return false end
    end
    return true
end

--- FROM BAGS: every stackable in your bags and bank that can be sold, not
--- watched yet. Returns how many were added and how many weren't
--- stackables.
function MT.AddFromBags()
    MT.ForgetBags()
    local ids, locs, order = {}, {}, {}
    for id, e in pairs(MT.Bags()) do
        if canSell(id, e) then ids[id] = true; locs[id] = e.loc; order[#order + 1] = id end
    end
    for id, n in pairs(MT.Bank()) do
        id = tonumber(id)
        if id and not ids[id] and tonumber(n) and n > 0 then ids[id] = true; order[#order + 1] = id end
    end
    table.sort(order)
    local added, notStack = 0, 0
    for _, id in ipairs(order) do
        if not MT.Has(id) then
            local stack = MT.IsStackable(id, locs[id])
            if stack == true then
                if MT.Add(id, locs[id], true) then added = added + 1 end
            elseif stack == false then
                notStack = notStack + 1
            end
        end
    end
    if added > 0 then A:Fire("MARKET_TAB_CHANGED") end
    return added, notStack
end

--- FROM SNIPER: the sniper's targets that name one stackable. Returns how
--- many were added and how many weren't stackables (or name no one item).
function MT.AddFromSniper()
    local S = A.Sniper
    if not (S and S.State) then return 0, 0 end
    local added, notStack = 0, 0
    for _, t in ipairs(S.State().targets or {}) do
        local id = S.TargetItemID and S.TargetItemID(t)
        if id and not MT.Has(id) then
            if MT.IsStackable(id) == true then
                if MT.Add(id, nil, true) then added = added + 1 end
            else
                notStack = notStack + 1
            end
        elseif not id then
            notStack = notStack + 1
        end
    end
    if added > 0 then A:Fire("MARKET_TAB_CHANGED") end
    return added, notStack
end

------------------------------------------------------------- Suggestions

local function trim(s) return (string.lower(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

--- The pick list under the search box: stackables whose name has `text`
--- (2+ letters), up to `max` - what's in your bags first, then your
--- sniper's targets, then every item core's item index knows. Each:
--- { itemID, name, watching = already on the tab, bags = how many you have }.
function MT.Suggest(text, max)
    max = max or 8
    local q = trim(text)
    local out, seen = {}, {}
    if #q < 2 then return out end
    local function add(id, name)
        id = tonumber(id)
        if not id or seen[id] or #out >= max then return end
        if type(name) ~= "string" or not string.lower(name):find(q, 1, true) then return end
        seen[id] = true
        if MT.IsStackable(id) ~= true then return end
        out[#out + 1] = { itemID = id, name = name, watching = MT.Has(id), bags = MT.BagCount(id) }
    end
    local carried = {}
    for id in pairs(MT.Bags()) do carried[#carried + 1] = id end
    for id in pairs(MT.Bank()) do carried[#carried + 1] = tonumber(id) end
    table.sort(carried, function(a, b) return (a or 0) < (b or 0) end)
    for _, id in ipairs(carried) do add(id, MT.Name(id)) end
    local S = A.Sniper
    if S and S.State and S.TargetItemID then
        for _, t in ipairs(S.State().targets or {}) do
            local id = S.TargetItemID(t)
            if id then add(id, MT.Name(id)) end
        end
    end
    local IX = F.ItemIndex
    if IX and IX.Search and #out < max then
        local ok, list = pcall(IX.Search, IX, text, 60)
        if ok and type(list) == "table" then
            for _, r in ipairs(list) do add(r.id, r.name) end
        end
    end
    return out
end

--- SEARCH (or Enter): ask the auction house for what it lists by that name;
--- the answer (MARKET_TAB_SEARCH) keeps only stackables.
function MT.SearchAH(text)
    if not A.IsOpen() then return false, "open the auction house first." end
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #text < 2 then return false, "type at least 2 letters." end
    MT.ahSearch = { text = text, at = GetTime() }
    A.Browse:Send({ searchString = text, filters = {}, itemClassFilters = {} }, false, "market")
    return true
end

--- Read the browse answer: { stackables }, how many weren't stackables.
function MT.ReadBrowse(results)
    local out, notStack = {}, 0
    for _, r in ipairs(results or {}) do
        local key = r.itemKey
        local id = key and key.itemID
        if id then
            local info = A.KeyInfo and A.KeyInfo(key)
            local stack
            if info and info.isCommodity ~= nil then stack = info.isCommodity and true or false
            else stack = MT.IsStackable(id) end
            if stack == true then
                out[#out + 1] = { itemID = id, name = (info and info.name) or MT.Name(id) or ("item " .. id),
                    watching = MT.Has(id), bags = MT.BagCount(id), price = r.minPrice, listed = r.totalQuantity }
            else
                notStack = notStack + 1
            end
        end
    end
    return out, notStack
end

A:On("BROWSE_UPDATED", function(results)
    if not (A.Browse and A.Browse.owner == "market" and MT.ahSearch) then return end
    local list, notStack = MT.ReadBrowse(results)
    MT.ahSearch.results, MT.ahSearch.notStack, MT.ahSearch.done = list, notStack, true
    A:Fire("MARKET_TAB_SEARCH", list, notStack)
end)

------------------------------------------------------------------ Prices

-- No flicker while a card is refreshed (Parzival 11-14): a refresh can
-- clear the game's listings for a moment before the new ones come (see
-- Query.lua, "before the refresh, which may clear it"), and other windows'
-- answers for the same item land here too. An empty read only replaces a
-- card's prices when it is a real answer: the game says it has the full
-- results (HasFullCommoditySearchResults, when the client has it) and it
-- stays empty on a second answer at least EMPTY_CONFIRM seconds later.
-- Until then the card keeps its prices, Buy and Post as they were.
MT.EMPTY_CONFIRM = 1.5

local function fullAnswer(itemID)
    if not (AH and AH.HasFullCommoditySearchResults) then return true end
    local ok, full = pcall(AH.HasFullCommoditySearchResults, itemID)
    if not ok then return true end
    return full and true or false
end

--- Read the answer for one item into price tiers, cheapest first: one per
--- price, with how many are listed at it and how many of those are yours.
--- Returns the tiers in use (the old ones while an empty read isn't a real
--- answer yet - see above) and whether they were replaced.
function MT.Read(itemID)
    if not (AH and AH.GetNumCommoditySearchResults and AH.GetCommoditySearchResultInfo) then return nil end
    local okN, n = pcall(AH.GetNumCommoditySearchResults, itemID)
    if not okN then return nil end
    local tiers, byPrice = {}, {}
    for i = 1, n or 0 do
        local ok, r = pcall(AH.GetCommoditySearchResultInfo, itemID, i)
        if ok and r and r.unitPrice and r.unitPrice > 0 then
            local t = byPrice[r.unitPrice]
            if not t then
                t = { price = r.unitPrice, qty = 0, own = 0 }
                byPrice[r.unitPrice] = t
                tiers[#tiers + 1] = t
            end
            local q = r.quantity or 0
            t.qty = t.qty + q
            t.own = t.own + math.min(q, r.numOwnerItems or ((r.containsOwnerItem and q) or 0))
        end
    end
    table.sort(tiers, function(a, b) return a.price < b.price end)
    local old = MT.state[itemID]
    if #tiers == 0 and old and #old.tiers > 0 then
        local t = GetTime()
        if not fullAnswer(itemID) then return old.tiers, false end
        if not old.emptyAt or t - old.emptyAt < MT.EMPTY_CONFIRM then
            old.emptyAt = old.emptyAt or t
            return old.tiers, false
        end
    end
    MT.state[itemID] = { tiers = tiers, at = GetTime() }
    MT.lastAnswer = GetTime()
    -- The Buy amount changed: the button flashes.
    local plan = MT.BuyPlan(itemID)
    local sig = plan and (plan.qty .. ":" .. plan.total) or ""
    if MT.lastPlan[itemID] ~= nil and MT.lastPlan[itemID] ~= sig then MT.flashAt[itemID] = GetTime() end
    MT.lastPlan[itemID] = sig
    return tiers, true
end

A:On("COMMODITY_RESULTS", function(itemID)
    if not (itemID and MT.Has(itemID)) then return end
    local _, replaced = MT.Read(itemID)
    -- Kept as they were: nothing to redraw.
    if replaced then A:Fire("MARKET_TAB_CHANGED", itemID) end
end)

--- Click a tier: it's the first price you don't want to pay. Again: clear.
function MT.SetWall(itemID, price)
    if price and MT.walls[itemID] ~= price then MT.walls[itemID] = price else MT.walls[itemID] = nil end
    local plan = MT.BuyPlan(itemID)
    MT.lastPlan[itemID] = plan and (plan.qty .. ":" .. plan.total) or ""
    A:Fire("MARKET_TAB_CHANGED", itemID)
end

--- What Buy would buy: every one listed cheaper than the clicked price,
--- yours left out. { qty, total, avg, tiers = { { price, qty } }, maxUnit,
--- wall } or nil (no price clicked, or nothing under it).
function MT.BuyPlan(itemID)
    local wall, st = MT.walls[itemID], MT.state[itemID]
    if not (wall and st) then return nil end
    local qty, total, used = 0, 0, {}
    for _, t in ipairs(st.tiers) do
        if t.price >= wall then break end
        local take = t.qty - (t.own or 0)
        if take > 0 then
            qty, total = qty + take, total + take * t.price
            used[#used + 1] = { price = t.price, qty = take }
        end
    end
    if qty < 1 then return nil end
    return { qty = qty, total = total, avg = total / qty, tiers = used, maxUnit = wall - 1, wall = wall }
end

--- What Post would post: { count, price, why = "wall" / "undercut" / "yours"
--- / "usual" } or nil and why not.
function MT.PostPlan(itemID)
    local count = MT.BagCount(itemID)
    if count < 1 then return nil, "none in your bags" end
    local price, why
    local wall = MT.walls[itemID]
    local st = MT.state[itemID]
    if wall and MT.PostAt() == "wall" then
        price, why = wall - 1, "wall"
    elseif st and st.tiers[1] then
        local low = st.tiers[1]
        if (low.own or 0) > 0 then
            -- The cheapest is yours: never undercut yourself.
            price, why = low.price, "yours"
        else
            -- What UNDERCUT takes off (Auction » Posting: an amount - 0
            -- matches - or a percent).
            local off = A.Post and A.Post.CutOff and A.Post.CutOff(low.price, true)
                or (tonumber(A.Get("post.undercut", 1)) or 1)
            price, why = math.max(1, low.price - off), "undercut"
        end
    else
        -- MONEY SAFETY (2.8.8, audit 11-19): nothing listed - your own usual
        -- price (Market:BuyUsual: days your own scans saw; a shared price
        -- only ever lowers it). Post:PostStack holds it to your minimum
        -- and the vendor floor.
        local Mk = A.Market
        local usual = Mk and Mk.BuyUsual and Mk:BuyUsual(A.PriceKey(itemID), 2)
        if usual and usual > 0 then price, why = usual, "usual" end
    end
    if not price then return nil, "no price yet" end
    local round = A.Post and A.Post.RoundTo
    price = round and round(price, false, false) or math.max(1, math.floor(price))
    return { count = count, price = price, why = why }
end

--- The deposit for posting `qty` (the auction house's own number), or nil.
function MT.Deposit(itemID, qty)
    if not (AH and AH.CalculateCommodityDeposit) then return nil end
    local ok, dep = pcall(AH.CalculateCommodityDeposit, itemID, A.Get("post.duration", 2), qty)
    if ok and type(dep) == "number" then return dep end
    return nil
end

--- About how many sell a day (A.Market:SellRate times the cheap ones
--- listed), or nil when not known yet.
function MT.PerDay(itemID)
    local Mk = A.Market
    if not (Mk and Mk.SellRate and Mk.Get) then return nil end
    local key = A.PriceKey(itemID)
    local rate = Mk:SellRate(key, 2)
    if not rate then return nil end
    local e = Mk:Get(key)
    local cheap = type(e) == "table" and (e.cheap or e.qty) or 0
    local perDay = rate * cheap
    if perDay <= 0 then return nil end
    return perDay
end

--- The usual price (two weeks of your scans), and which way the cheapest
--- price is from it now: "up", "down" or nil (within 5%, or not known).
function MT.Trend(itemID)
    local usual = A.Market and A.Market.Usual and A.Market:Usual(A.PriceKey(itemID), 2)
    local st = MT.state[itemID]
    local low = st and st.tiers[1] and st.tiers[1].price
    if not (usual and usual > 0) then return nil, nil end
    if not low then return usual, nil end
    if low > usual * 1.05 then return usual, "up" end
    if low < usual * 0.95 then return usual, "down" end
    return usual, nil
end

--- The going rate to show on the card (2.8.11, a CurseForge comment
--- 11-20): Market:ShowRate - every price you have, shared and older ones
--- too - and its note (" (shared)", " (3 days old)"). Display only: Buy
--- and Post never price from it.
function MT.GoingRate(itemID)
    local Mk = A.Market
    if not (Mk and Mk.ShowRate) then return nil end
    return Mk:ShowRate(A.PriceKey(itemID))
end

--- The card's right-hand text: "going rate 12s (shared)  ·  usual 11s",
--- either part alone, or "".
function MT.RateText(itemID)
    local parts = {}
    local rate, note = MT.GoingRate(itemID)
    if rate then parts[#parts + 1] = "going rate " .. A.MoneyPlain(rate) .. (note or "") end
    local usual = MT.Trend(itemID)
    if usual then parts[#parts + 1] = "usual " .. A.MoneyPlain(usual) end
    return table.concat(parts, "  \194\183  ")
end

--- "N on the way by mail": bought and not collected yet.
function MT.Incoming(itemID)
    local c = A.CharDB()
    return (type(c.incoming) == "table" and tonumber(c.incoming[itemID])) or 0
end

------------------------------------------------------------- Buy and post

--- Buy everything cheaper than the clicked price. From the Buy button's
--- click only (the game needs it). Returns true, or false and why.
function MT.Buy(itemID)
    local plan = MT.BuyPlan(itemID)
    if not plan then return false, "click the first price you don't want to pay first." end
    if not A.IsOpen() then return false, "open the auction house first." end
    local B = A.Buy
    if not (B and B.Commodity) then return false, "buying isn't ready." end
    -- One purchase at a time: a newer start would cancel the one waiting.
    -- (Buy.lua always answers within seconds; this is only a backstop.)
    if MT.buying and GetTime() - (MT.buying.at or 0) > 10 then MT.buying = nil end
    if B.pending or (A.Sniper and A.Sniper.commodity) or MT.buying then
        return false, "a purchase is still waiting on the server - one moment."
    end
    local max = MT.MaxSpend()
    if max > 0 and plan.total > max then
        return false, string.format("not bought - %s is over your most per purchase (%s, Auction settings \194\187 Market).",
            A.MoneyPlain(plan.total), A.MoneyPlain(max))
    end
    if GetMoney and GetMoney() < plan.total then return false, "you don't have enough money for that." end
    local name = MT.Name(itemID) or ("item " .. itemID)
    local ok = B:Commodity(itemID, plan.qty, plan.total, name, false, plan.maxUnit, {
        market = { payAtMost = MT.PayAtMost(), cheaper = MT.CheaperAppeared(), maxSpend = max },
    })
    if not ok then return false, nil end
    MT.buying = { itemID = itemID, qty = plan.qty, total = plan.total, name = name, at = GetTime() }
    return true
end

--- Post everything in your bags (one post). From the Post button's click
--- only. Returns true, or false and why.
function MT.Post(itemID)
    local plan, why = MT.PostPlan(itemID)
    if not plan then return false, why end
    local P = A.Post
    if not (P and P.PostStack) then return false, "posting isn't ready." end
    local before = A.From("Market")
    local ok, why = P:PostStack(itemID, plan.price, MT.Name(itemID))
    A.From(before)
    return ok, why
end

--- Look at one item again now (after a buy, or a new card), within the
--- budget.
function MT.RefreshNow(itemID)
    if not (itemID and MT.OnScreen()) then return false end
    MT.asked[itemID] = GetTime()
    MT.sent[#MT.sent + 1] = GetTime()
    MT.Send(itemID, true)
    return true
end

--- One card's search (A.Search, kind "market"). With GO on, it is also the
--- sniper's search for a target of that item (round 8).
function MT.Send(itemID, urgent)
    local key = MT.Key(itemID)
    local S = A.Sniper
    if S and S.AdoptSearch then pcall(S.AdoptSearch, key) end
    A.Search:Request(key, "market", urgent, nil, "Market")
end

A:On("PURCHASE_DONE", function(ok, itemID)
    local b = MT.buying
    if not b then return end
    if itemID and itemID ~= b.itemID then return end
    if not itemID and ok then return end   -- an item purchase's "done"
    MT.buying = nil
    if ok then
        local c = A.CharDB()
        c.incoming = c.incoming or {}
        c.incoming[b.itemID] = (c.incoming[b.itemID] or 0) + b.qty
        MT.lastMessage = string.format("Bought %d %s for %s - on the way by mail.", b.qty, b.name, A.MoneyPlain(b.total))
        -- Everything under the price is gone: the price clicked stays.
    else
        local r = A.Buy and A.Buy.lastRefusal
        MT.lastMessage = (r and r.itemID == b.itemID and GetTime() - (r.at or 0) < 5) and r.text
            or ("not bought - " .. b.name .. " changed. It looks again; click Buy for the new amount.")
        MT.flashAt[b.itemID] = GetTime()
    end
    -- Look again at once (the Buy button shows the new amount).
    MT.asked[b.itemID] = nil
    MT.RefreshNow(b.itemID)
    A:Fire("MARKET_TAB_CHANGED", b.itemID, MT.lastMessage)
end)

-- A purchase given up on that went through after all: on the way too.
A:On("PURCHASE_LATE", function(itemID, qty)
    if not (itemID and qty and MT.Has(itemID)) then return end
    local c = A.CharDB()
    c.incoming = c.incoming or {}
    c.incoming[itemID] = (c.incoming[itemID] or 0) + qty
    A:Fire("MARKET_TAB_CHANGED", itemID)
end)

A:On("MARKET_POSTED", function(itemID, qty, price)
    MT.ForgetBags()
    if itemID and MT.Has(itemID) then
        MT.lastMessage = string.format("Posted %d %s at %s each.", qty or 0, MT.Name(itemID) or "", A.MoneyPlain(price or 0))
        MT.asked[itemID] = nil
        MT.RefreshNow(itemID)
        A:Fire("MARKET_TAB_CHANGED", itemID, MT.lastMessage)
    end
end)

A:On("BAG_UPDATE_DELAYED", function()
    MT.ForgetBags()
    A:Fire("MARKET_TAB_BAGS")
end)

A:On("CLOSED", function()
    MT.buying = nil
    MT.ahSearch = nil
end)

-------------------------------------------------------------- Searching

--- Is the Market tab on screen (the auction house open, our window up,
--- this tab picked)?
function MT.OnScreen()
    if not A.IsOpen() then return false end
    local Wn = A.Window
    return (Wn and Wn.frame and Wn.frame:IsShown() and Wn.current == "market") and true or false
end

--- The next search, if one may go now: one at a time, round the cards,
--- each at most every RefreshSecs; not while the server holds us back
--- (A.ServerStrained). Returns the item asked for, or nil.
function MT.Step()
    if not MT.OnScreen() then return nil end
    local t = GetTime()
    for i = #MT.sent, 1, -1 do
        if t - MT.sent[i] >= 60 then table.remove(MT.sent, i) end
    end
    local S = A.Search
    if S:Pending("market") > 0 then return nil end
    if MT.Strained() then return nil end
    -- Buying first (Parzival round 9): a purchase out (yours here, the
    -- sniper's, any window's) or a sniper find waiting for the wheel - no
    -- new search is queued until it's bought or has failed.
    if A.BuyingNow and A.BuyingNow() then return nil end
    local list = MT.List()
    local n = #list
    if n == 0 then return nil end
    local every = MT.RefreshSecs()
    for _ = 1, n do
        MT.cursor = MT.cursor % n + 1
        local id = list[MT.cursor]
        -- Fresh prices from anyone's search (the live board's right-click,
        -- the sniper's) count too: no second search for them (Parzival 11-15).
        local last = MT.asked[id]
        local got = MT.state[id] and MT.state[id].at
        if got and (not last or got > last) then last = got end
        -- A search of it already queued or out (a looping live board tile's,
        -- the sniper's): its answer serves the card - no second search of
        -- the same item right behind it (round 10).
        local pending = A.Sniper and A.Sniper.SearchPending
        if (not last or t - last >= every) and not (pending and pending(MT.Key(id))) then
            MT.asked[id] = t
            MT.sent[#MT.sent + 1] = t
            MT.Send(id, false)
            return id
        end
    end
    return nil
end

--- Is the server holding us back (a dropped message, or its slower limit)?
--- Then the next search waits a moment. true and why, or false.
function MT.Strained()
    if not A.ServerStrained then return false end
    return A.ServerStrained()
end

MT.LIVE_TEXT = "Live while this tab is open - the sniper pauses meanwhile and resumes when you leave."

--- The tab's status line (Parzival 11-14: say when it refreshes). Left:
--- that it's live while on screen and the sniper pauses meanwhile. Right:
--- why it waits, if it does. (Each card says how old its own prices are -
--- MT.AgeText - Parzival 11-15, instead of "each item every 3s".)
function MT.LiveText()
    local left = MT.LIVE_TEXT
    local S = A.Sniper
    if S and S.running then
        left = "Live while this tab is open - the sniper's own looks wait (these prices count as its searches for your exact targets, and it still buys what it finds) and resume when you leave."
    end
    if #MT.List() == 0 then return left, "add an item to start" end
    local right = MT.lastAnswer and "" or "waiting for the first prices"
    local strained, why = MT.Strained()
    if strained then
        right = (right ~= "" and (right .. " - ") or "") .. (why == "dropped"
            and "the server dropped a message - resting a moment" or "the server is slow to take the next search - waiting")
    elseif A.BuyingNow and A.BuyingNow() then
        right = (right ~= "" and (right .. " - ") or "") .. "buying first - it goes on once the purchase is done"
    end
    return left, right
end

--- How old a card's prices are, like a live board tile: "0.4s ago" (tenths
--- under 10 s), "12s ago", "3m ago"; "" before the first.
function MT.AgeText(itemID)
    local st = MT.state[itemID]
    local at = st and st.at
    if not at then return "" end
    local d = math.max(0, GetTime() - at)
    if d < 10 then return string.format("%.1fs ago", math.floor(d * 10) / 10) end
    local sec = math.floor(d)
    if sec < 60 then return sec .. "s ago" end
    if sec < 3600 then return math.floor(sec / 60) .. "m ago" end
    return math.floor(sec / 3600) .. "h ago"
end

--- Leaving the tab: the searches not sent yet are dropped.
function MT.Left()
    if A.Search and A.Search.Drop then A.Search:Drop("market") end
end

local driver = CreateFrame("Frame")
local tick, was = 0, false
driver:SetScript("OnUpdate", function(_, elapsed)
    tick = tick + (elapsed or 0)
    if tick < 0.2 then return end
    tick = 0
    local on = MT.OnScreen()
    if was and not on then MT.Left() end
    was = on
    if on then MT.Step() end
end)
