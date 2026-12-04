--[[---------------------------------------------------------------------------
    ForeverForge - Vendor/Core.lua

    The shop window (part of Automations: its settings sit on that page,
    under the vendor automations, and live in the core store as vendor.*).

    Namespace, settings access, money text, what the merchant sells, the
    buying queue that lets you buy more than one stack at a time, and
    supplies: restocking your list and keeping the best ammo when a shop
    opens; and what your bank and your other characters have (2.0, see
    "Your other characters" below).

    How this client's shop works (checked against the Gethe wow-ui-source
    `forever` branch - it loads the Mainline merchant window):
      - BuyMerchantItem(index, quantity) takes a count of ITEMS, not lots.
        Things sold in lots (water in 5s, arrows in 200s) must be bought in
        whole lots, and one call buys at most GetMerchantItemMaxStack(index)
        items - so bigger amounts are bought as several calls, a moment
        apart.
      - The server keeps the last 12 things you sold for buyback.
      - Blizzard's window is shown by the game's interaction manager a
        moment AFTER MERCHANT_SHOW, so "is a shop open?" comes from the
        events here, never from MerchantFrame:IsShown().

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge

local V = {}
F.Vendor = V

function V.Say(msg) F.Print(tostring(msg)) end

--- "Why it didn't happen", for the error log (Settings » Errors &
--- reports, Info): a stable message, what changes in `context`. Never chat.
function V.Note(msg, context)
    local E = F.Errors
    if E and E.Note then E.Note(ADDON, "Shop: " .. tostring(msg), { context = context }) end
end

function V.Store() return F.Config:GetStore("core") end
function V.Get(path, fallback) return V.Store():Get("vendor." .. path, fallback) end
function V.Set(path, value) V.Store():Set("vendor." .. path, value) end

--- Is ammo buying on? The ONE switch for every way the shop buys arrows or
--- bullets by itself (2.9.7, a CurseForge report: "no matter how many
--- times I tell it NOT to auto purchase more arrows, it still does"):
--- filling your quiver, ammo on your restock list, ammo for your focus
--- alt. Off too while "Core extras" is off. Buying by hand (a click,
--- AMOUNT) is never stopped.
function V.AmmoOn()
    local s = V.Store()
    if s.GetRaw and s:GetRaw("general.coreExtras", true) == false then return false end
    return V.Get("ammo.enabled", true) ~= false
end

--- Arrows or bullets, of any kind?
function V.IsAmmoItem(id)
    local sup = F.Supplies
    if not (id and sup and sup.IsAmmo) then return false end
    return (sup.IsAmmo(id, 2) or sup.IsAmmo(id, 3)) and true or false
end

-- Where ammo buying is switched off and on again, for chat lines.
V.AMMO_WHERE = "/ffv ammo off, or Settings \194\187 Core \194\187 Automations \194\187 Buy ammo at shops"

--- 2.9.7, once per character: "Ask before buying ammo" switched off goes
--- back on. The ammo question's STOP ASKING (gone now) was how most
--- players got there, many meaning "don't buy" - and from then on it
--- bought at every shop without a word. They're asked once more, with
--- NEVER BUY AMMO. True when it switched it back on.
function V.ResetAmmoAsk()
    local c = _G.ForeverForgeCharDB
    if type(c) ~= "table" or c.ammoAskReset297 then return false end
    c.ammoAskReset297 = true
    if V.Get("ammo.ask", true) == false then
        F.Config:Write("core", "vendor.ammo.ask", true, "char")
        V.Note("ammo: \"Ask before buying ammo\" switched back on once (2.9.7)")
        return true
    end
    return false
end

--- Switch ammo buying on or off, and say so.
function V.SetAmmoOn(on)
    V.Set("ammo.enabled", on and true or false)
    if on then
        V.Say("ammo buying is ON: shops that sell your arrows or bullets will offer to fill up. Turn it off again: "
            .. V.AMMO_WHERE .. ".")
    else
        V.Say("ammo buying is OFF: ForeverForge won't buy arrows or bullets for you at any shop. "
            .. "Turn it back on: /ffv ammo on, or Settings \194\187 Core \194\187 Automations \194\187 Buy ammo at shops.")
    end
end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g, h end
end
V.call = call

------------------------------------------------------------ Callback bus

local listeners = {}

function V:On(name, fn)
    listeners[name] = listeners[name] or {}
    table.insert(listeners[name], fn)
end

function V:Fire(name, ...)
    for _, fn in ipairs(listeners[name] or {}) do
        local ok, err = pcall(fn, ...)
        if not ok then F.Errors.Caught("shop window (" .. tostring(name) .. ")", err) end
    end
end

------------------------------------------------------------------ Money

local GOLD = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"

--- "12g 40s 5c" with coin icons, leaving out empty units.
function V.Money(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g = math.floor(copper / 10000)
    local s = math.floor(copper / 100) % 100
    local c = copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. GOLD end
    if s > 0 then parts[#parts + 1] = s .. SILVER end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. COPPER end
    return table.concat(parts, " ")
end

--- Plain text for chat.
function V.MoneyPlain(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g = math.floor(copper / 10000)
    local s = math.floor(copper / 100) % 100
    local c = copper % 100
    if g > 0 then return string.format("%dg %ds %dc", g, s, c) end
    if s > 0 then return string.format("%ds %dc", s, c) end
    return c .. "c"
end

----------------------------------------------------------- Shop state

V.open = false

function V.IsOpen() return V.open end

----------------------------------------------------------- Shop items

--- One merchant item, the same shape whichever API the client has.
--- Returns nil past the end of the list.
function V.ItemInfo(index)
    local info
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local t = call(C_MerchantFrame.GetItemInfo, index)
        if t then
            info = {
                name = t.name, texture = t.texture, price = t.price or 0,
                stackCount = t.stackCount or 1, numAvailable = t.numAvailable or -1,
                isPurchasable = t.isPurchasable, isUsable = t.isUsable,
                hasExtendedCost = t.hasExtendedCost, currencyID = t.currencyID,
                isQuestStartItem = t.isQuestStartItem,
            }
        end
    elseif GetMerchantItemInfo then
        local name, texture, price, stackCount, numAvailable, isPurchasable, isUsable, extendedCost =
            call(GetMerchantItemInfo, index)
        if name or texture then
            info = {
                name = name, texture = texture, price = price or 0,
                stackCount = stackCount or 1, numAvailable = numAvailable or -1,
                isPurchasable = isPurchasable ~= false, isUsable = isUsable,
                hasExtendedCost = extendedCost,
            }
        end
    end
    if not info then return nil end
    info.index = index
    if (info.stackCount or 0) < 1 then info.stackCount = 1 end
    info.link = call(GetMerchantItemLink, index)
    info.itemID = call(GetMerchantItemID, index)
    if info.link then
        local _, _, quality = call(C_Item.GetItemInfo, info.link)
        info.quality = quality
    end
    if info.isPurchasable == nil then info.isPurchasable = true end
    local afford = call(CanAffordMerchantItem, index)
    info.canAfford = afford ~= false
    return info
end

function V.NumItems() return call(GetMerchantNumItems) or 0 end

--- The extra things an item costs (tokens, marks, currencies):
--- { { texture, amount, link, currencyName }, ... } for one lot.
function V.ExtraCosts(index)
    local out = {}
    local n = call(GetMerchantItemCostInfo, index) or 0
    for i = 1, math.max(n, 0) do
        local texture, value, link, currencyName = call(GetMerchantItemCostItem, index, i)
        if texture and value and value > 0 then
            out[#out + 1] = { texture = texture, value = value, link = link, currency = currencyName }
        end
    end
    return out
end

--- How many of a cost the player has.
local function owned(cost)
    if cost.currency then
        if cost.link and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfoFromLink then
            local ci = call(C_CurrencyInfo.GetCurrencyInfoFromLink, cost.link)
            if ci and ci.quantity then return ci.quantity end
        end
        return nil
    end
    if cost.link and C_Item and C_Item.GetItemCount then
        return call(C_Item.GetItemCount, cost.link, false, false, true) or 0
    end
    return nil
end

--- Items (not lots) one buy call can take.
function V.PerCall(index, lot)
    local maxStack = call(GetMerchantItemMaxStack, index) or lot
    local per = math.floor(maxStack / lot) * lot
    return math.max(per, lot)
end

-- With nothing else to stop it (a free item), no more than this at once.
V.HARD_CAP = 5000

--- The most of an item you could buy right now, in items, and why it
--- stops there: "gold", "stock", "cost" (tokens/currency) or "cap".
function V.MaxBuyable(info)
    local lot = info.stackCount
    local lots, why = math.floor(V.HARD_CAP / lot), "cap"
    if info.price and info.price > 0 then
        local byGold = math.floor((GetMoney() or 0) / info.price)
        if byGold < lots then lots, why = byGold, "gold" end
    end
    if info.numAvailable and info.numAvailable >= 0 and info.numAvailable < lots then
        lots, why = info.numAvailable, "stock"
    end
    if info.hasExtendedCost then
        for _, cost in ipairs(V.ExtraCosts(info.index)) do
            local have = owned(cost)
            if have then
                local byCost = math.floor(have / cost.value)
                if byCost < lots then lots, why = byCost, "cost" end
            end
        end
    end
    return math.max(lots, 0) * lot, why
end

--- Free bag slots (ordinary bags) and how many slots `count` items need.
function V.BagSpace(info, count)
    local free = 0
    if C_Container and C_Container.GetContainerNumFreeSlots then
        -- A specialty bag (herbs, leather, ore...) counts when it can hold
        -- this item: its family and the item's share a bit.
        local family = info.link and C_Item and C_Item.GetItemFamily and call(C_Item.GetItemFamily, info.link) or 0
        local band = bit and bit.band
        for bag = 0, (_G.NUM_BAG_SLOTS or 4) do
            local n, bagType = call(C_Container.GetContainerNumFreeSlots, bag)
            if n and (bagType == 0 or bagType == nil) then
                free = free + n
            elseif n and band and family and family ~= 0 and band(family, bagType) ~= 0 then
                free = free + n
            end
        end
        -- Reagents can go in the profession bag too.
        local reagentBag = _G.Enum and _G.Enum.BagIndex and _G.Enum.BagIndex.ReagentBag
        if reagentBag and reagentBag > 4 and info.link then
            local ok, isReagent = pcall(function() return select(17, C_Item.GetItemInfo(info.link)) end)
            if ok and isReagent then free = free + (call(C_Container.GetContainerNumFreeSlots, reagentBag) or 0) end
        end
    end
    local stackSize = info.link and select(8, call(C_Item.GetItemInfo, info.link)) or nil
    local need = stackSize and stackSize > 0 and math.ceil(count / stackSize) or nil
    return free, need
end

-------------------------------------------------------------- Buying

--- The price of `count` items, in copper.
function V.CostOf(info, count)
    return (info.price or 0) * (count / info.stackCount)
end

-- One job at a time; `queue` holds the ones waiting (restocking several
-- things, or ammo then putting it in the ammo slot). A job is a buy, or a
-- task of its own (job.fn) that says when it's done.
local Buy = { running = false, queue = {} }
V.BuyQueue = Buy

local function finish(msg)
    Buy.running = false
    Buy.job = nil
    Buy.queue = {}
    V:Fire("BUY_PROGRESS", nil)
    if msg then
        V.Say(msg)
        V.Note("buying stopped - " .. tostring(msg))
    end
end

local step

--- The next job, a moment after the last: the server takes one change to
--- your bags at a time.
local function advance()
    local nxt = table.remove(Buy.queue, 1)
    if not nxt then finish() return end
    Buy.job = nxt
    C_Timer.After(0.3, step)
end

step = function()
    local job = Buy.job
    if not job then return end
    if not V.open then finish("the shop closed; stopped buying.") return end
    -- Supplies (restock, ammo) never touch your bags in combat.
    if job.supply and InCombatLockdown and InCombatLockdown() then
        finish("stopped buying - you're in combat.")
        return
    end
    -- Ammo buying switched off: no supply buy of arrows or bullets, even
    -- one already queued (the last gate before the server, 2.9.7).
    if job.supply and job.itemID and not V.AmmoOn() and V.IsAmmoItem(job.itemID) then
        finish("ammo buying is off - nothing more was bought.")
        return
    end
    if job.fn then
        -- done(msg): msg stops the queue with that line; alive() is false
        -- once the queue has stopped (shop closed, an error), so a task
        -- waiting on a timer knows to give up.
        job.fn(function(msg)
            if Buy.job ~= job then return end
            if msg then finish(msg) else advance() end
        end, function() return Buy.job == job and V.open end)
        return
    end
    -- The list can change under us (limited stock sold out): only buy while
    -- the same item is still in that place.
    if call(GetMerchantItemID, job.index) ~= job.itemID then
        finish("the shop's list changed; stopped buying.")
        return
    end
    local n = math.min(job.per, job.total - job.done)
    if n <= 0 then
        advance()
        return
    end
    BuyMerchantItem(job.index, n)
    job.done = job.done + n
    V:Fire("BUY_PROGRESS", job)
    if job.done >= job.total then
        advance()
        return
    end
    C_Timer.After(0.3, step)
end

--- Add jobs to the end of the queue, starting it if it's idle. When it
--- starts here, the first job runs now - inside the click that asked for it.
function V.Queue(jobs)
    for _, j in ipairs(jobs) do Buy.queue[#Buy.queue + 1] = j end
    if Buy.running or #Buy.queue == 0 then return end
    Buy.running = true
    Buy.job = table.remove(Buy.queue, 1)
    step()
end

--- Put jobs next in line (a task that has just worked out what to buy).
local function queueNext(jobs)
    for i = #jobs, 1, -1 do table.insert(Buy.queue, 1, jobs[i]) end
end

--- A queued buy of `count` items of a merchant item.
local function buyJob(info, count)
    return {
        index = info.index, itemID = info.itemID, name = info.name, total = count,
        per = V.PerCall(info.index, info.stackCount), done = 0, supply = true,
    }
end

--- Buy `count` items of merchant item `index`, as many calls as it takes.
--- `count` is rounded down to whole lots. True when buying started.
function V.Buy(index, count)
    local info = V.ItemInfo(index)
    if not info then return end
    if Buy.running then V.Say("still buying the last lot - one moment.") return end
    local lot = info.stackCount
    count = math.floor((tonumber(count) or 0) / lot) * lot
    if count <= 0 then return end
    local per = V.PerCall(index, lot)
    if count <= per then
        BuyMerchantItem(index, count)
        return true
    end
    Buy.running = true
    Buy.job = { index = index, itemID = info.itemID, name = info.name, total = count, per = per, done = 0 }
    step()
    return true
end

function V.StopBuying(reason)
    if Buy.running then finish(reason) end
end

---------------------------------------------------------------- Supplies

-- When a shop opens: top up your restock list, and keep your quiver full
-- of the best ammo the shop has. Each asks first, once a visit; better
-- ammo always asks, since you clear out the old yourself (ammo can't be
-- sold, and nothing here destroys it). Everything goes through the queue
-- above, one purchase at a time, and nothing happens in combat, while the
-- pause key was held or while "Core extras" is off.
--
-- Ammo (2.9.7, a CurseForge report: it kept buying arrows she said no
-- to). The ammo question's second button used to be STOP ASKING, which
-- bought right then AND from then on without asking - the opposite of
-- what a player who wants no ammo means. Now:
--   - "Buy ammo at shops" (vendor.ammo.enabled, V.AmmoOn) is the one
--     switch for every automatic ammo buy: the quiver, ammo on the
--     restock list, ammo for your focus alt; and the buy queue checks it
--     again before each purchase.
--   - The question's buttons: BUY, NEVER BUY AMMO (that switch off,
--     nothing bought), NOT NOW. Restock's STOP ASKING says what it does:
--     ALWAYS BUY.
--   - The top-up counts ALL the arrows or bullets you carry (any bag,
--     the quiver, the ammo slot), not only the quiver's empty slots.
--   - Every ammo purchase says in chat what, why, and how to turn it off.
--   - "Ask before buying ammo" switched off goes back on once per
--     character (V.ResetAmmoAsk): STOP ASKING was how most got there.

local bitAnd = bit and bit.band
local BAG_LAST = _G.NUM_BAG_SLOTS or 4

local function sayDone(msg)
    -- Chat lines follow the core "Say what it did" setting.
    if V.Store():Get("auto.report", true) then V.Say(msg) end
end

--- Name, levels, stack size and icon of an item; nil until the game has it.
local function itemData(id)
    local fn = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if not (fn and id) then return nil end
    local ok, name, link, quality, ilvl, minLevel, _, _, stack, _, icon = pcall(fn, id)
    if not ok or not name then return nil end
    return {
        name = name, link = link, quality = quality, ilvl = ilvl or 0, minLevel = minLevel or 0,
        stack = (stack and stack > 0) and stack or 1, icon = icon,
    }
end
V.ItemData = itemData

--- Your bags (the backpack and the four bag slots; the profession bag's
--- items count too): every stack, and each bag's free slots and type (0 =
--- ordinary; quivers, ammo pouches and the like have their own bits).
local function bags()
    local out = { stacks = {}, free = {}, slots = 0 }
    local C = C_Container
    if not (C and C.GetContainerNumSlots) then return out end
    local list = (F.API and F.API.PlayerBags and F.API.PlayerBags()) or { 0, 1, 2, 3, 4 }
    for _, bag in ipairs(list) do
        local n, bagType = call(C.GetContainerNumFreeSlots, bag)
        local size = call(C.GetContainerNumSlots, bag) or 0
        out.slots = out.slots + size
        local ordinaryBag = bag <= BAG_LAST
        if ordinaryBag then out.free[#out.free + 1] = { n = n or 0, type = bagType or 0, size = size } end
        for slot = 1, size do
            local info = call(C.GetContainerItemInfo, bag, slot)
            if info and info.itemID then
                out.stacks[#out.stacks + 1] = {
                    bag = bag, slot = slot, id = info.itemID, count = info.stackCount or 1,
                    locked = info.isLocked, type = ordinaryBag and (bagType or 0) or -1,
                }
            end
        end
    end
    return out
end
V.ScanBags = bags

local function countOf(b, id)
    local n = 0
    for _, s in ipairs(b.stacks) do
        if s.id == id then n = n + s.count end
    end
    return n
end

--- Free slots an item of `family` may use: ordinary bags, plus bags made
--- for its family (a quiver for arrows). `familyOnly`: those bags alone.
local function freeFor(b, family, familyOnly)
    local n = 0
    for _, f in ipairs(b.free) do
        if f.type == 0 then
            if not familyOnly then n = n + f.n end
        elseif bitAnd and family and family ~= 0 and bitAnd(f.type, family) ~= 0 then
            n = n + f.n
        end
    end
    return n
end

--- Has a bag made for `family` (a quiver or an ammo pouch)?
local function hasFamilyBag(b, family)
    if not (bitAnd and family and family ~= 0) then return false end
    for _, f in ipairs(b.free) do
        if f.type ~= 0 and bitAnd(f.type, family) ~= 0 then return true end
    end
    return false
end

--- How many slots your bags made for `family` have (a quiver's size).
local function familySlots(b, family)
    if not (bitAnd and family and family ~= 0) then return 0 end
    local n = 0
    for _, f in ipairs(b.free) do
        if f.type ~= 0 and bitAnd(f.type, family) ~= 0 then n = n + (f.size or f.n or 0) end
    end
    return n
end

--- Room left in part-filled stacks of `id` (`familyOnly`: in its own bags).
local function partialRoom(b, id, stack, family, familyOnly)
    local n = 0
    for _, s in ipairs(b.stacks) do
        if s.id == id and s.count < stack and s.type >= 0
            and (not familyOnly or (bitAnd and family and s.type ~= 0 and bitAnd(s.type, family) ~= 0)) then
            n = n + stack - s.count
        end
    end
    return n
end

local function familyOf(id)
    if not (C_Item and C_Item.GetItemFamily) then return 0 end
    return call(C_Item.GetItemFamily, id) or 0
end

--- Cap a wish of `lots` lots: what fits (`room`, in items), what's in
--- stock, what `money` pays for. Returns the lots and why it stopped there
--- ("bags", "stock", "gold"), or nil when nothing held it back.
local function capLots(info, lots, room, money)
    local lot, why = info.stackCount, nil
    if room and lots * lot > room then lots, why = math.floor(room / lot), "bags" end
    if info.numAvailable and info.numAvailable >= 0 and info.numAvailable < lots then
        lots, why = info.numAvailable, "stock"
    end
    if (info.price or 0) > 0 and lots * info.price > money then
        lots, why = math.floor(money / info.price), "gold"
    end
    return math.max(lots, 0), why
end

local SHORT = {
    bags = "Your bags only have room for part of it.",
    stock = "The shop doesn't have enough in stock.",
    gold = "That's all you can afford.",
}
-- The same, when it stopped before buying anything.
local NONE = {
    bags = "your bags are full.",
    stock = "the shop is sold out.",
    gold = "you can't afford it.",
}

--- Where the shop lists `id`: its merchant info, or nil.
local function findInShop(id)
    for i = 1, V.NumItems() do
        if call(GetMerchantItemID, i) == id then return V.ItemInfo(i) end
    end
end

local function buyable(info)
    return info and info.isPurchasable and not info.hasExtendedCost and info.numAvailable ~= 0
end

--------------------------------------------------------------- Restock

local LIST = "vendor.restock.list"
-- The list is replaced whole, never merged with an account-wide copy, so
-- something taken off it stays off.
F.Config:SetAtomic("core", LIST)

--- This character's restock list: { { id = itemID, count = n }, ... }.
function V.RestockList()
    local out = {}
    local saved = V.Get("restock.list")
    if type(saved) ~= "table" then return out end
    for _, e in ipairs(saved) do
        local id = type(e) == "table" and tonumber(e.id)
        local n = type(e) == "table" and tonumber(e.count)
        if id and n and n > 0 then out[#out + 1] = { id = id, count = math.floor(n) } end
    end
    return out
end

--- Save the list - for this character only, whatever the settings footer
--- says: each character carries different things.
function V.SetRestockList(list)
    local copy = {}
    for i, e in ipairs(list) do copy[i] = { id = e.id, count = e.count } end
    F.Config:Write("core", LIST, copy, "char")
end

local function onRestockList(id)
    for _, e in ipairs(V.RestockList()) do
        if e.id == id then return true end
    end
    return false
end

--- What restocking would buy here: { items = { { info, count } }, cost,
--- short = why it's less than the list asks }, or nil for nothing to do.
local function restockPlan()
    local list = V.RestockList()
    if #list == 0 then return nil end
    local target = {}
    for _, e in ipairs(list) do target[e.id] = e.count end
    local b = bags()
    local plain = freeFor(b, 0)      -- ordinary slots, shared by everything
    local money = GetMoney() or 0
    local plan = { items = {}, cost = 0 }
    local ammoOn = V.AmmoOn()
    for i = 1, V.NumItems() do
        local id = call(GetMerchantItemID, i)
        local want = id and target[id]
        -- Arrows and bullets on the list follow "Buy ammo at shops".
        if want and not ammoOn and V.IsAmmoItem(id) then want = nil end
        if want then
            target[id] = nil         -- the first place the shop lists it
            local need = want - countOf(b, id)
            local info = need > 0 and V.ItemInfo(i)
            if buyable(info) then
                local lot = info.stackCount
                local d = itemData(id)
                local stack = d and d.stack or lot
                local family = familyOf(id)
                local own = freeFor(b, family, true)
                local room = partialRoom(b, id, stack, family) + (own + plain) * stack
                -- Whole lots, enough to reach your count: 23 short of water
                -- sold in 5s buys 25.
                local lots, why = capLots(info, math.ceil(need / lot), room, money - plan.cost)
                if lots > 0 then
                    local count = lots * lot
                    plan.items[#plan.items + 1] = { info = info, count = count }
                    plan.cost = plan.cost + lots * (info.price or 0)
                    -- Slots it takes beyond its own part-filled stacks and bags.
                    local slots = math.ceil(math.max(0, count - partialRoom(b, id, stack, family)) / stack)
                    plain = math.max(0, plain - math.max(0, slots - own))
                end
                plan.short = plan.short or why
            end
        end
    end
    if #plan.items == 0 and not plan.short then return nil end
    return plan
end

local function itemsText(items, sep)
    local parts = {}
    for _, it in ipairs(items) do parts[#parts + 1] = it.count .. " " .. (it.info.name or "?") end
    return table.concat(parts, sep)
end

--- Queue the restock, planned again when it starts (the shop and your bags
--- may have changed since it asked).
local function runRestock()
    V.Queue({ { supply = true, fn = function(done)
        local plan = restockPlan()
        if not plan or #plan.items == 0 then
            done(plan and plan.short and ("couldn't restock: " .. NONE[plan.short]))
            return
        end
        local jobs = {}
        for _, it in ipairs(plan.items) do jobs[#jobs + 1] = buyJob(it.info, it.count) end
        jobs[#jobs + 1] = { supply = true, fn = function(next)
            sayDone("restocked " .. itemsText(plan.items, ", ") .. " for " .. V.MoneyPlain(plan.cost) .. "."
                .. (plan.short and (" " .. SHORT[plan.short]) or ""))
            next()
        end }
        queueNext(jobs)
        done()
    end } })
end

------------------------------------------------------------------- Ammo

-- Arrows go in quivers, bullets in ammo pouches (bag family bits).
local AMMO_FAMILY = { [2] = 1, [3] = 2 }
local POUCH = { [2] = "quiver", [3] = "ammo pouch" }

-- Which ammo your weapon shoots, the ammo slot, and which ammo is better
-- come from Core/Supplies.lua, which keeps your best ammo loaded with the
-- same rules (better: a higher required level, then a higher item level).
local SU = F.Supplies
local ammoKind, isAmmo, ammoSlot, better = SU.AmmoKind, SU.IsAmmo, SU.AmmoSlot, SU.BetterAmmo

--- All the ammo of `kind` you carry: every bag (the quiver too, any
--- arrow or bullet of that kind), plus what the ammo slot counts beyond
--- that (a client that takes loaded ammo out of your bags). 2.9.7: a top-up
--- only counted the quiver's empty slots, so arrows in your backpack or
--- other bags never stopped it buying.
local function ammoCarried(b, kind)
    local n = 0
    for _, s in ipairs(b.stacks) do
        if isAmmo(s.id, kind) then n = n + (s.count or 0) end
    end
    local slot = ammoSlot()
    local worn = slot and call(GetInventoryItemID, "player", slot)
    if worn and isAmmo(worn, kind) then
        local inSlot = tonumber(call(GetInventoryItemCount, "player", slot)) or 0
        local inBags = countOf(b, worn)
        if inSlot > inBags then n = n + (inSlot - inBags) end
    end
    return n
end
V.AmmoCarried = function(kind) return ammoCarried(bags(), kind or ammoKind()) end

--- How many full stacks of ammo `id` (merchant `info`) to buy.
--- A top-up ("fill"): enough that what you carry - ALL your ammo of that
--- kind, anywhere in your bags, in full stacks' worth - reaches one stack
--- per slot of your quiver or ammo pouch, or `vendor.ammo.stacks` stacks
--- without one. Never more than the quiver's empty slots (or your bags'
--- free slots without one).
--- Better ammo ("switch"): a stack for each empty quiver slot (without a
--- quiver: up to `vendor.ammo.stacks` full stacks of the new ammo) - you
--- clear out the old yourself, and it always asks.
--- Returns the stacks, the items in a full stack, why it's fewer than
--- wanted ("bags", "stock", "gold" or nil), whether it's a quiver, the
--- stacks wanted, full stacks' worth you carry and the stacks you keep.
local function ammoStacks(b, info, id, kind, mode)
    local d = itemData(id)
    -- A full stack, in whole lots (arrows: one lot of 200).
    local lotsPer = math.max(1, math.floor((d and d.stack or info.stackCount) / info.stackCount))
    local full = lotsPer * info.stackCount
    local family = AMMO_FAMILY[kind]
    local quiver = hasFamilyBag(b, family)
    local fill = mode ~= "switch"
    local want, n, why, have, keep
    if quiver then
        if fill then
            keep = familySlots(b, family)
            have = math.floor(ammoCarried(b, kind) / full)
            want = math.max(0, keep - have)
            n = math.min(want, freeFor(b, family, true))
        else
            want = freeFor(b, family, true)
            n = want
        end
    else
        keep = math.max(1, math.min(20, tonumber(V.Get("ammo.stacks", 4)) or 4))
        if fill then
            -- Every arrow of that kind counts, in full stacks' worth: 3 x
            -- 200 plus 10 arrows is 3, so with 4 wanted one more is bought.
            have = math.floor(ammoCarried(b, kind) / full)
        else
            -- The new ammo's own full stacks.
            have = 0
            for _, s in ipairs(b.stacks) do
                if s.id == id and s.type >= 0 and (s.count or 0) >= full then have = have + 1 end
            end
        end
        want = math.max(0, keep - have)
        n = math.min(want, freeFor(b, 0))
        if n < want then why = "bags" end
    end
    if info.numAvailable and info.numAvailable >= 0 and n * lotsPer > info.numAvailable then
        n, why = math.floor(info.numAvailable / lotsPer), "stock"
    end
    -- Only whole stacks you can pay for.
    local price = (info.price or 0) * lotsPer
    local money = GetMoney() or 0
    if price > 0 and n * price > money then n, why = math.floor(money / price), "gold" end
    return math.max(n, 0), full, why, quiver, want, have, keep
end

--- Count the plan again against your bags and money as they are now (they
--- change while the question is up: old stacks destroyed, gold spent).
--- False when the shop no longer sells it.
local function recount(plan)
    local info = findInShop(plan.info.itemID)
    if not buyable(info) then return false end
    plan.info = info
    local b = bags()
    plan.n, plan.full, plan.why, plan.quiver, plan.want, plan.have, plan.keep =
        ammoStacks(b, info, info.itemID, plan.kind, plan.mode)
    plan.carried = ammoCarried(b, plan.kind)
    plan.count = plan.n * plan.full
    plan.cost = (info.price or 0) * plan.count / info.stackCount
    return true
end

--- What the ammo check would do here: { kind, mode = "switch" / "fill",
--- info, data, n (full stacks), full (items in one), count, cost, why,
--- quiver, want, old, oldData }, or nil. Second value: true when item data
--- wasn't in yet (look again); `lenient` (the second look) goes on with
--- what it has.
local function ammoPlan(lenient)
    local kind = ammoKind()
    if not kind then return nil end
    local level = UnitLevel and UnitLevel("player") or 1
    local missing = false

    -- The best ammo this shop sells that you can use.
    local best, bestData
    for i = 1, V.NumItems() do
        local id = call(GetMerchantItemID, i)
        if id and isAmmo(id, kind) then
            local d = itemData(id)
            if not d then
                missing = true
            elseif d.minLevel <= level and (not bestData or better(d, bestData)) then
                local info = V.ItemInfo(i)
                if buyable(info) and info.isUsable ~= false then best, bestData = info, d end
            end
        end
    end
    if not best then return nil, missing end

    -- What you use: the ammo slot, or else the best of that kind you carry.
    local b = bags()
    -- Your bags not read yet (just logged in): never "you have none".
    if (b.slots or 0) == 0 then return nil, not lenient end
    local cur, curData
    local slot = ammoSlot()
    local worn = slot and call(GetInventoryItemID, "player", slot)
    if worn and isAmmo(worn, kind) and countOf(b, worn) > 0 then
        cur, curData = worn, itemData(worn)
        -- Can't compare what you use: never offer a switch.
        if not curData then return nil, not lenient end
    else
        for _, s in ipairs(b.stacks) do
            if isAmmo(s.id, kind) then
                local d = itemData(s.id)
                if not d then missing = true
                elseif not curData or better(d, curData) then cur, curData = s.id, d end
            end
        end
    end
    if missing and not lenient then return nil, true end
    -- Ammo on the restock list is the restock list's business.
    if onRestockList(best.itemID) or (cur and onRestockList(cur)) then return nil end

    local plan = { kind = kind }
    if cur and cur ~= best.itemID and better(bestData, curData) then
        -- Better ammo here. Yours stays: you remove it yourself (ammo
        -- can't be sold), and the question updates as slots free up.
        plan.mode, plan.info, plan.data = "switch", best, bestData
        plan.old, plan.oldData = cur, curData
    else
        -- You use the best (or have none): fill up with it - or with
        -- yours, if it's as good and the shop sells it too.
        local info, data = best, bestData
        if cur and cur ~= best.itemID then
            info = findInShop(cur)
            data = curData
            if not buyable(info) then return nil end
        end
        plan.mode, plan.info, plan.data = "fill", info, data
    end
    if not recount(plan) then return nil end
    -- Nothing to buy. Better ammo still asks when only room stops it (a
    -- quiver or bags full of the old), to say how to make room - never
    -- when it's gold or stock.
    local noRoom = (plan.quiver and plan.want == 0) or plan.why == "bags"
    if plan.n <= 0 and not (plan.mode == "switch" and noRoom) then return nil end
    return plan
end
V.AmmoPlan = ammoPlan

--- A task that ends an ammo purchase: once the ammo `id` has arrived in
--- your bags, the best-ammo check (SU.LoadBestAmmo) puts the best you
--- carry in the ammo slot - the new ammo when it's better, or when the
--- slot was empty. If something is in the way (the cursor holds an item),
--- that check looks again by itself after the shop has finished.
local function equipTask(id)
    return function(done, alive)
        if not ammoSlot() then done() return end
        local tries = 0
        local function step()
            if not alive() then return end
            local arrived = false
            for _, s in ipairs(bags().stacks) do
                if s.id == id and not s.locked then arrived = true break end
            end
            if not arrived then
                tries = tries + 1
                if tries < 10 then C_Timer.After(0.3, step) return end
            end
            SU.LoadBestAmmo(true)
            done()
        end
        step()
    end
end

local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end

--- What the top-up counted: "You carry 600 arrows (3 full stacks); you
--- keep 8, one for each slot of your quiver" (the question, the chat line).
local function ammoCounted(plan)
    local what = plan.kind == 3 and "bullets" or "arrows"
    return string.format("you carry %d %s (%s); you keep %d%s", plan.carried or 0, what,
        plural(plan.have or 0, "full stack"), plan.keep or 0,
        plan.quiver and (", one for each slot of your " .. POUCH[plan.kind]) or "")
end

--- Why it bought, for the chat line.
local function ammoWhy(plan)
    if plan.mode == "switch" then return "better ammo than yours" end
    return ammoCounted(plan)
end

--- Buy the plan's ammo: the empty slots are counted again when it starts
--- (inside the BUY click when nothing else is buying), and exactly that
--- many full stacks are bought.
local function runAmmo(plan)
    V.Queue({ { supply = true, fn = function(done)
        -- Switched off since it asked (or from another window): nothing.
        if not V.AmmoOn() then done("ammo buying is off - nothing was bought.") return end
        if not recount(plan) then done("the shop's list changed; stopped buying.") return end
        local info, n = plan.info, plan.n
        if n <= 0 then
            local why = plan.why and NONE[plan.why]
                or (plan.mode == "fill" and (plan.want or 0) == 0 and "you already carry enough.")
                or (plan.quiver and ("your " .. POUCH[plan.kind] .. " has no empty slots."))
                or "you already carry enough."
            done("couldn't buy ammo: " .. why)
            return
        end
        local cost, why, count, reason = plan.cost, plan.why, plan.count, ammoWhy(plan)
        -- Then into the ammo slot, if it isn't there already (no ammo on,
        -- or you've switched).
        local jobs = { buyJob(info, plan.count), { supply = true, fn = equipTask(info.itemID) } }
        jobs[#jobs + 1] = { supply = true, fn = function(next)
            -- Always said (it's your gold), whatever "Say what it did" is:
            -- what, why, and how to turn it off (2.9.7).
            V.Say(string.format("bought %s of %s (%d) for %s - %s. To stop buying ammo: %s.",
                plural(n, "full stack"), info.name or "?", count, V.MoneyPlain(cost), reason, V.AMMO_WHERE))
            -- Fewer than you have room for: always say why.
            if why then V.Say(SHORT[why]) end
            next()
        end }
        queueNext(jobs)
        done()
    end } })
end

--------------------------------------------------------------- Asking

local visit = 0

--- Still the same shop visit that asked?
local function sameVisit(mine)
    return V.open and visit == mine
end

--- Ask in the suite's dialog, at the shop window's scale. `stopKey`: the
--- vendor setting ALWAYS BUY switches off ("restock.ask"; it buys this
--- time too - so it's never called STOP ASKING, which reads as "no").
--- `never`: a NEVER BUY AMMO button instead (it buys nothing). `onClose`
--- runs however the question ends. Returns the question (its opts), to
--- change its text while it's up.
local function ask(mine, title, text, yesText, yesVariant, onYes, stopKey, stopWhat, onClose, never)
    local function closed() if onClose then onClose() end end
    local buttons = { { yesText, yesVariant, function()
        closed()
        if sameVisit(mine) then onYes() else V.Say("the shop has closed - nothing was bought.") end
    end } }
    if never then
        buttons[2] = { "NEVER BUY AMMO", "ghost", function()
            closed()
            never()
        end }
    elseif stopKey then
        buttons[2] = { "ALWAYS BUY", "ghost", function()
            closed()
            V.Set(stopKey, false)
            V.Say("won't ask before " .. stopWhat .. " any more: it buys by itself from now on - switch asking back on under Core \194\187 Automations.")
            if sameVisit(mine) then onYes() end
        end }
    end
    local opts = { title = title, text = text, buttons = buttons, cancelText = "NOT NOW", onCancel = closed,
        width = never and 460 or nil }   -- room for NEVER BUY AMMO
    V.Dialog:Ask(opts)
    return opts
end

--- Is ForeverForge Bags (and its DESTROY mode) here?
local function bagsLoaded()
    return call(F.API and F.API.IsAddOnLoaded, "ForeverForge_Bags") and true or false
end

--- The ammo question, from the plan as counted now.
local function ammoBody(plan)
    local name = plan.data.name or "?"
    local where = POUCH[plan.kind]
    local buy = string.format("%s of %s for %s", plural(plan.n, "full stack"), name, V.Money(plan.cost))
    if plan.quiver and plan.mode == "switch" then
        buy = buy .. " - one for each empty slot in your " .. where
    end
    buy = buy .. "." .. (plan.why and (" " .. SHORT[plan.why]) or "")
    if plan.mode == "fill" then
        -- What it counted, so a wrong count shows (2.9.7).
        local have = ammoCounted(plan)
        have = string.upper(string.sub(have, 1, 1)) .. string.sub(have, 2) .. "."
        return (plan.quiver and ("Fill your " .. where .. "? ") or "Top up your ammo? ") .. buy .. "\n\n" .. have
            .. "\n\nNEVER BUY AMMO turns ammo buying off; NOT NOW asks again next visit."
    end
    local remove = bagsLoaded()
        and "remove it with DESTROY on your bag window's bottom bar (ForeverForge Bags; it switched off as the shop opened - click it to turn it on again), or keep it."
        or "delete it from your bags, or keep it."
    local text = string.format("This shop has better ammo: %s.\n\nYour old %s can't be sold - %s",
        name, plan.oldData.name or "?", remove)
    if plan.n > 0 then return text .. "\n\nBUY gets " .. buy end
    -- Nowhere to put it yet: this line updates as you make room.
    return text .. "\n\n" .. (plan.quiver and ("Your " .. where .. " has") or "Your bags have")
        .. " no empty slots yet - remove old stacks to make room."
end

--- The question, and where else you have ammo (plan.note, worked out
--- once as it asks: "Your bank has 1,000 Jagged Arrow").
local function ammoText(plan)
    local text = ammoBody(plan)
    if plan.note then text = text .. "\n\n" .. plan.note end
    return text
end

-- The ammo question while it's up (or waiting its turn): { plan, opts,
-- visit }. Its text follows your bags: destroy old stacks and the count
-- and cost go up.
local live
local liveSoon = false

local function refreshLive()
    if not live or liveSoon then return end
    liveSoon = true
    -- Destroying several stacks fires a burst of bag updates: count once.
    C_Timer.After(0.3, function()
        liveSoon = false
        local q = live
        if not q then return end
        if not sameVisit(q.visit) then live = nil return end
        if not recount(q.plan) then return end
        local text = ammoText(q.plan)
        if text ~= q.opts.text and F.Widgets and F.Widgets.SetDialogText then
            F.Widgets:SetDialogText(q.opts, text)
        end
    end)
end

--- NEVER BUY AMMO: ammo buying off; nothing bought.
local function neverAmmo()
    live = nil
    V.SetAmmoOn(false)
end

local function askAmmo(mine, plan)
    if not V.AmmoOn() then return end
    -- Better ammo always asks: it's where you learn the old can go.
    if plan.mode == "fill" and not V.Get("ammo.ask", true) then runAmmo(plan) return end
    -- Topping up: say so if your bank or an alt already has some (VEND-04).
    if plan.mode == "fill" and V.AmmoNote then plan.note = V.AmmoNote(plan.kind, plan.cost or 0) end
    local q = { plan = plan, visit = mine }
    local function closed() if live == q then live = nil end end
    if plan.mode == "switch" then
        q.opts = ask(mine, "Better ammo", ammoText(plan), "BUY", "primary", function() runAmmo(plan) end,
            nil, nil, closed, neverAmmo)
    else
        q.opts = ask(mine, "Ammo", ammoText(plan), "BUY", "primary", function() runAmmo(plan) end,
            nil, nil, closed, neverAmmo)
    end
    live = q
end

local function askRestock(mine, plan)
    if #plan.items == 0 then
        -- Wanted, but nothing fits or is affordable: say so once.
        V.Say("couldn't restock: " .. NONE[plan.short])
        V.Note("couldn't restock - " .. tostring(NONE[plan.short]))
        return
    end
    if not V.Get("restock.ask", true) then runRestock() return end
    -- What's in your bank is only said (VEND-03): the list still buys up
    -- to your count in your bags, never skipping anything quietly.
    local text
    if #plan.items == 1 then
        text = string.format("Restock %s for %s?", itemsText(plan.items, ""), V.Money(plan.cost))
        local note = V.BankNote and V.BankNote(plan.items[1].info.itemID)
        if note then text = text .. "\n\n" .. string.upper(string.sub(note, 1, 1)) .. string.sub(note, 2) .. "." end
    else
        local lines = {}
        for _, it in ipairs(plan.items) do
            local note = V.BankNote and V.BankNote(it.info.itemID)
            lines[#lines + 1] = it.count .. " " .. (it.info.name or "?") .. (note and (" - " .. note) or "")
        end
        text = string.format("Restock these for %s?\n\n%s", V.Money(plan.cost), table.concat(lines, "\n"))
    end
    if plan.short then text = text .. "\n\n" .. SHORT[plan.short] end
    ask(mine, "Restock", text, "BUY", "primary", runRestock, "restock.ask", "restocking")
end

--- Look at the shop: ammo first, then the restock list. `retry`: the
--- second look, for item data that wasn't in the first time.
function V.CheckSupplies(mine, retry)
    if not sameVisit(mine) then return end
    if InCombatLockdown and InCombatLockdown() then
        V.Note("restock and ammo skipped - you were in combat at the shop")
        return
    end
    -- "Core extras" off: the core's shop automations are off (2.9.7; they
    -- still ran before).
    local st = V.Store()
    if st.GetRaw and st:GetRaw("general.coreExtras", true) == false then return end
    if V.AmmoOn() then
        local plan, missing = ammoPlan(retry)
        if plan then
            askAmmo(mine, plan)
        elseif missing and not retry then
            -- Ammo the game hadn't loaded yet: one more look in a moment
            -- (the restock list waits, so the questions keep their order).
            C_Timer.After(1, function() V.CheckSupplies(mine, true) end)
            return
        end
    end
    if V.Get("restock.enabled", true) then
        local plan = restockPlan()
        if plan then askRestock(mine, plan) end
    end
    -- Then your focus alt's ammo (VEND-05).
    if V.AskAltAmmo then V.AskAltAmmo(mine) end
end

--- Ask again now, at the open shop (/ffv restock).
function V.CheckSuppliesNow()
    if not V.open then V.Say("talk to a merchant first.") return end
    V.CheckSupplies(visit)
end

V:On("OPENED", function()
    visit = visit + 1
    local mine = visit
    -- The pause key held as the shop opened: this visit is all yours.
    if F.Automations and F.Automations.Paused and F.Automations.Paused() then return end
    -- After the shop has settled (junk goes 0.3s in), so opening is never
    -- slowed and the bag space counts what selling freed.
    C_Timer.After(1, function() V.CheckSupplies(mine) end)
end)

------------------------------------------------- Your other characters

-- What core knows about your bank and your other characters (F.Alts,
-- Core/Alts.lua), at the shop (2.0; the alt-awareness plan's VEND-01/03/04
-- and GAP-22/23):
--
--   recipes      recipe marks on shop items: an alt can learn it now, an
--                alt's skill is still too low, or every alt with that
--                profession knows it. Read from the recipes ForeverForge
--                Training saved for each character; without Training no
--                mark shows (unknown is never yes).
--   restockBank  the restock question says what's in your bank.
--   lowNote      the ammo question - and Core/Supplies.lua's low ammo and
--                reagent lines in chat, through V.LowNote - say where you
--                have more: your bank, else the alt holding most.
--   amount       the AMOUNT window: what you have, then the alt with most.
--   buyback      the Buyback tab marks what an alt wanted, and chat says
--                so right after you sell one.
--   buyFor       the AMOUNT window's FOR button: buy for your focus alt,
--                noted with core (F.Alts:AddIntent) for Bags to set aside.
--   usableBy     USABLE ONLY steps through your focus alt and any of
--                your characters (gear, items and recipes they can use).
--   altAmmo      your focus alt's bow or gun is low on ammo: the shop
--                asks once a visit to buy the rest for it.
--
-- Each has its own setting (vendor.alts.*, on by default; restockBank
-- starts off) under core's "Alt-aware features" switch. Only your included characters of this
-- faction count (F.Alts:List / Who); you are always told apart from them,
-- and every alt fact carries the age of its read. Every F.Alts call is
-- checked first: an older core simply shows nothing new.

local DOT = "  \194\183  "

--- F.Alts while its master switch is on, else nil.
local function alts()
    local A = F.Alts
    if type(A) ~= "table" or type(A.Enabled) ~= "function" then return nil end
    local ok, on = pcall(A.Enabled, A)
    if not ok or not on then return nil end
    return A
end

-- The parts that start off (the plan's "Count what's in my bank" is
-- opt-in); every other part starts on.
V.ALT_DEFAULTS = { restockBank = false }

--- One alt-aware part of the shop is on: core's master switch and its own
--- setting (vendor.alts.<feature>).
function V.AltOn(feature)
    if not alts() then return false end
    local default = V.ALT_DEFAULTS[feature] ~= false
    local v = V.Get("alts." .. feature, default)
    if v == nil then v = default end
    return v ~= false
end

-- One F.Alts method, guarded: nil when core hasn't got it or it failed.
local function altCall(name, ...)
    local A = F.Alts
    local fn = type(A) == "table" and A[name]
    if type(fn) ~= "function" then return nil end
    return call(fn, A, ...)
end

local function myKey()
    return altCall("Me") or (F.PlayerKey and F.PlayerKey()) or nil
end

-- Is `key` one of your other characters that counts here: its Include
-- box on, your realm and faction (F.Alts:List)? A fixed focus alt can be
-- any character, so the shop's alt parts check this first.
local function listedAlt(key)
    if type(key) ~= "string" or key == "" or key == myKey() then return false end
    local rows = altCall("List", {})
    if type(rows) ~= "table" then return false end
    for _, row in ipairs(rows) do
        if row.key == key then return true end
    end
    return false
end

--- "1,000".
function V.Number(n)
    n = math.floor(tonumber(n) or 0)
    local s = tostring(math.abs(n))
    local out = (string.gsub(string.reverse(s), "(%d%d%d)", "%1,"))
    out = string.reverse(out)
    if string.sub(out, 1, 1) == "," then out = string.sub(out, 2) end
    return (n < 0 and "-" or "") .. out
end

--- "Brandy Mae (Bank)" in the class color (plain: no color).
function V.AltName(key, plain)
    local text = altCall("Name", key, { plain = plain })
    if type(text) == "string" and text ~= "" then return text end
    return (string.gsub(tostring(key or "?"), "%-[^%-]*$", ""))
end

--- When `t` was: "3d" (long: "3 days ago"), red once core says it's old.
--- "" without a stamp.
local function agoText(t, long)
    if type(t) ~= "number" then return "" end
    local text = altCall("Ago", t, not long)
    if type(text) ~= "string" then return "" end
    local _, _, _, hex = altCall("AgeColor", t)
    if type(hex) == "string" then return hex .. text .. "|r" end
    return text
end

local function nameOf(id)
    local d = itemData(id)
    if d then return d.name end
    local IX = F.ItemIndex
    local n = IX and IX.Name and call(IX.Name, IX, id)
    return type(n) == "string" and n or ("item " .. tostring(id))
end

local function itemCount(id, bank)
    return tonumber(call(C_Item and C_Item.GetItemCount, id, bank and true or false, false, true))
end

--- What you have of an item: in your bags (live), in your bank, and the
--- bank's age as text - "" while the bank is open (live); otherwise it is
--- core's saved count, "3d" (long: "3 days ago"), red once it's old.
--- Returns bags, bank, age, live.
function V.YourStock(id, long)
    -- Your bags themselves (the profession bag too): the game's own count
    -- adds what you wear, and nothing worn is counted here.
    local carried = countOf(bags(), id)
    local bank, live = 0, false
    local INV = F.Inventory
    if INV and INV.IsBankOpen and call(INV.IsBankOpen, INV) then
        -- Bags + bank, less bags (both with what you wear): the bank.
        local all, onYou = itemCount(id, true), itemCount(id, false)
        if all and onYou then bank, live = math.max(0, all - onYou), true end
    end
    local me = myKey()
    if not live then bank = tonumber(altCall("Count", id, me, "bank")) or 0 end
    local age = ""
    if bank > 0 and not live then
        local text = altCall("AgeText", me, "bank", { long = long, color = true })
        if type(text) == "string" then age = text end
    end
    return carried, bank, age, live
end

--- Your counted alts' copies of an item, never what they wear: { { key, n,
--- bags, bank, where ("bags" / "bank" / "bags and bank"), at (the oldest
--- read it comes from), mailable, reason }, ... } most first, and the
--- total.
function V.AltStock(id)
    local out, total = {}, 0
    if not (id and alts()) then return out, 0 end
    local w = altCall("Who", id)
    for _, e in ipairs(type(w) == "table" and type(w.alts) == "table" and w.alts or {}) do
        local inBags = (tonumber(e.bags) or 0) + (tonumber(e.keys) or 0)
        local inBank = tonumber(e.bank) or 0
        if e.key and inBags + inBank > 0 then
            local ages = type(e.ages) == "table" and e.ages or {}
            local at
            if inBags > 0 then at = ages.bags end
            if inBank > 0 and ages.bank and (not at or ages.bank < at) then at = ages.bank end
            out[#out + 1] = {
                key = e.key, n = inBags + inBank, bags = inBags, bank = inBank, at = at,
                where = (inBags > 0 and inBank > 0) and "bags and bank" or (inBank > 0 and "bank" or "bags"),
                mailable = e.mailable, reason = e.reason,
            }
            total = total + inBags + inBank
        end
    end
    table.sort(out, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.key < b.key
    end)
    return out, total
end

--- "Brandy Mae has 60 (bank, 3d)" (with `item`: "has 60 Jagged Arrow"),
--- and why it can't be mailed when it can't.
function V.HolderText(h, item)
    local age = agoText(h.at)
    local text = string.format("%s has %s%s (%s%s)", V.AltName(h.key), V.Number(h.n),
        item and (" " .. item) or "", h.where or "bags", age ~= "" and (", " .. age) or "")
    if h.mailable == false and h.reason then
        local words = F.Alts and F.Alts.REASON_TEXT
        text = text .. DOT .. ((type(words) == "table" and words[h.reason]) or tostring(h.reason))
    end
    return text
end

------------------------------------------- Bank and alts: restock, low

--- The restock question's note on one item (VEND-03): "you have 40 in
--- your bank (read 5 days ago)", or nil (none there, or switched off).
function V.BankNote(id)
    if not (id and V.AltOn("restockBank")) then return nil end
    local _, bank, age = V.YourStock(id, true)
    if bank <= 0 then return nil end
    return string.format("you have %s in your bank%s", V.Number(bank), age ~= "" and (" (read " .. age .. ")") or "")
end

-- Where you have most of something (`want(itemID)` says what counts):
-- your bank first, else the counted alt holding most of one item.
-- "Your bank has 1,000 Jagged Arrow (read 3 days ago)." / "Brandy Mae
-- has 600 Jagged Arrow (bank, 3d)." - or nil. bankOnly: never an alt.
local function moreNote(want, bankOnly)
    if not alts() then return nil end
    local me = myKey()
    local mine = me and altCall("Get", me)
    local bestId, bestN = nil, 0
    local bank = type(mine) == "table" and type(mine.bank) == "table" and mine.bank or {}
    for id, n in pairs(bank) do
        n = tonumber(n) or 0
        if n > bestN and want(id) then bestId, bestN = id, n end
    end
    if bestId then
        local age = altCall("AgeText", me, "bank", { long = true, color = true })
        age = type(age) == "string" and age or ""
        return string.format("Your bank has %s %s%s.", V.Number(bestN), nameOf(bestId),
            age ~= "" and (" (read " .. age .. ")") or "")
    end
    if bankOnly then return nil end
    local best
    local rows = altCall("List", {})
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local v = row.key and not row.isMe and altCall("Get", row.key)
        if type(v) == "table" then
            local found = {}
            for _, where in ipairs({ "bags", "keys", "bank" }) do
                local t = v[where]
                if type(t) == "table" then
                    for id, n in pairs(t) do
                        n = tonumber(n) or 0
                        if n > 0 and want(id) then
                            local c = found[id] or { bags = 0, bank = 0 }
                            if where == "bank" then c.bank = c.bank + n else c.bags = c.bags + n end
                            found[id] = c
                        end
                    end
                end
            end
            for id, c in pairs(found) do
                local n = c.bags + c.bank
                if not best or n > best.n or (n == best.n and row.key < best.key) then
                    local at
                    if c.bags > 0 then at = v.bagsStamp or v.stamp end
                    if c.bank > 0 and v.bankStamp and (not at or v.bankStamp < at) then at = v.bankStamp end
                    best = { key = row.key, id = id, n = n, at = at, mailable = row.mailable, reason = row.reason,
                        where = (c.bags > 0 and c.bank > 0) and "bags and bank" or (c.bank > 0 and "bank" or "bags") }
                end
            end
        end
    end
    if best then return V.HolderText(best, nameOf(best.id)) .. "." end
    return nil
end

-- Ammo of `kind` you can shoot at your level (its data in: unknown never
-- counts).
local function usableAmmo(kind)
    local level = (UnitLevel and UnitLevel("player")) or 1
    return function(id)
        if not (isAmmo and isAmmo(id, kind)) then return false end
        local d = itemData(id)
        return d ~= nil and d.minLevel <= level
    end
end

-- The ammo question names an alt only for a plan this dear (VEND-03):
-- cheap ammo isn't worth a letter.
V.AMMO_ALT_COST = 10000

--- The ammo question's note (VEND-04): where you have more ammo of this
--- kind (2 arrows, 3 bullets), or nil. cost: the plan's price - your bank
--- is always said, an alt only when it's at least V.AMMO_ALT_COST (no
--- cost given: as before, any).
function V.AmmoNote(kind, cost)
    if not (kind and V.AltOn("lowNote")) then return nil end
    local bankOnly = cost ~= nil and (tonumber(cost) or 0) < V.AMMO_ALT_COST
    return moreNote(usableAmmo(kind), bankOnly)
end

--- For Core/Supplies.lua's chat copy of a low supply warning (VEND-04):
--- the line to add after "Low on arrows: 80 left.", or nil. key: the
--- warning's own key - "ammo", or "item<itemID>" for a reagent.
function V.LowNote(key)
    if not V.AltOn("lowNote") then return nil end
    if key == "ammo" then
        local kind = ammoKind and call(ammoKind)
        if not kind then return nil end
        return moreNote(usableAmmo(kind))
    end
    local id = type(key) == "number" and key or tonumber(string.match(tostring(key or ""), "^item(%d+)$"))
    if not id then return nil end
    return moreNote(function(x) return x == id end)
end

------------------------------------------------- AMOUNT: stock elsewhere

--- The AMOUNT window's lines (GAP-23): what you have - "You: 4 in your
--- bags  ·  20 in your bank (2d)" - then the alt with most - "Alts:
--- Brandy Mae has 60 (bank, 3d)" - and "+2 more alts have 35". Each nil
--- when there's nothing to say (or it's switched off).
function V.StockLines(id)
    if not (id and V.AltOn("amount")) then return nil, nil, nil end
    local carried, bank, age = V.YourStock(id)
    local list, total = V.AltStock(id)
    if carried + bank <= 0 and total <= 0 then return nil, nil, nil end
    local parts = {}
    if carried > 0 then parts[#parts + 1] = V.Number(carried) .. " in your bags" end
    if bank > 0 then parts[#parts + 1] = V.Number(bank) .. " in your bank" .. (age ~= "" and (" (" .. age .. ")") or "") end
    local you = "You: " .. (#parts > 0 and table.concat(parts, DOT) or "none")
    local first, more
    if list[1] then
        first = "Alts: " .. V.HolderText(list[1])
        if #list > 1 then
            more = string.format("+%d more alt%s %s %s", #list - 1, #list == 2 and "" or "s",
                #list == 2 and "has" or "have", V.Number(total - list[1].n))
        end
    end
    return you, first, more
end

---------------------------------------------------- Recipes for your alts

-- ForeverForge Training's recipe knowledge (T.ProfAlts in its
-- Profession.lua): what a recipe item teaches, and each character's state
-- for it from the recipes it saved. nil without Training.
local function profAlts()
    local T = _G.ForeverForgeTraining
    local PA = type(T) == "table" and T.ProfAlts
    if type(PA) == "table" and type(PA.RecipeItem) == "function" and type(PA.RecipeStatus) == "function" then
        return PA
    end
    return nil
end
V.ProfAlts = profAlts

local MARK_LIFE = 30            -- seconds: Training saves recipes without a word
local recipeCache, recipeAt = {}, 0
local wantCache = {}

--- Forget the marks worked out so far (an alt or a setting changed).
function V.AltsChanged()
    wipe(recipeCache)
    wipe(wantCache)
    if V.RefreshSoon then V.RefreshSoon() end
end

--- A recipe item's mark for your alts (VEND-01): { state, text, list =
--- { { key, state, s, short, at }, ... }, ri } or nil. state: "can" (an
--- alt can learn it now), "low" (an alt has the profession, its skill
--- still too low), "knows" (every alt with the profession knows it).
--- An alt whose recipes were never read, or one where it can't be told
--- whether it's learned, gives no mark: unknown is never yes.
function V.RecipeMark(itemID)
    if not (itemID and V.AltOn("recipes")) then return nil end
    local PA = profAlts()
    if not PA then return nil end
    local clock = GetTime and GetTime() or 0
    if clock - recipeAt > MARK_LIFE then
        wipe(recipeCache)
        recipeAt = clock
    end
    local hit = recipeCache[itemID]
    if hit ~= nil then return hit or nil end
    local mark = false
    local ri = call(PA.RecipeItem, itemID)
    if type(ri) == "table" and ri.line then
        local can, low, knows, any = {}, {}, {}, 0
        local rows = altCall("List", {})
        for _, row in ipairs(type(rows) == "table" and rows or {}) do
            if row.key and not row.isMe then
                local state, s, short, at = call(PA.RecipeStatus, row.key, ri)
                if state then
                    any = any + 1
                    local e = { key = row.key, state = state, s = s, short = short, at = at }
                    if state == "can" then can[#can + 1] = e
                    elseif state == "low" then low[#low + 1] = e
                    elseif state == "knows" then knows[#knows + 1] = e end
                end
            end
        end
        local function bySkill(a, b)
            if (a.s or 0) ~= (b.s or 0) then return (a.s or 0) > (b.s or 0) end
            return a.key < b.key
        end
        local function plus(list) return #list > 1 and (" +" .. (#list - 1)) or "" end
        if #can > 0 then
            table.sort(can, bySkill)
            mark = { state = "can", list = can, ri = ri, text = V.AltName(can[1].key) .. " can learn" .. plus(can) }
        elseif #low > 0 then
            -- Closest first: the alt that's the fewest points short.
            table.sort(low, function(a, b)
                if (a.short or 0) ~= (b.short or 0) then return (a.short or 0) < (b.short or 0) end
                return a.key < b.key
            end)
            mark = { state = "low", list = low, ri = ri, text = V.AltName(low[1].key) .. ": too low" .. plus(low) }
        elseif #knows > 0 and #knows == any then
            table.sort(knows, bySkill)
            mark = { state = "knows", list = knows, ri = ri,
                text = #knows == 1 and (V.AltName(knows[1].key) .. " knows") or "Your alts know it" }
        end
    end
    recipeCache[itemID] = mark
    return mark or nil
end

--- How many things in this shop an alt can learn now.
function V.RecipesForAlts()
    if not V.AltOn("recipes") or not profAlts() then return 0 end
    local n = 0
    for i = 1, V.NumItems() do
        local m = V.RecipeMark(call(GetMerchantItemID, i))
        if m and m.state == "can" then n = n + 1 end
    end
    return n
end

--- Tooltip lines for a recipe item, when Training's own block isn't on
--- the tooltip already: { { left, right, role } } (Training's renderer),
--- and whether the alt key shows more.
function V.RecipeLines(itemID, expanded)
    local m = V.RecipeMark(itemID)
    local PA = profAlts()
    if not (m and PA and type(PA.RecipeItemLines) == "function") then return nil end
    local lines, keyed = call(PA.RecipeItemLines, m.ri, expanded)
    if type(lines) ~= "table" or #lines == 0 then return nil end
    return lines, keyed
end

------------------------------------------- AMOUNT: buy for an alt

--- Does ForeverForge Bags set aside what's bought for an alt from
--- `source` ("vendor", "quest") as it lands in your bags? Bags says so in
--- F.IntentTakers[source]. Until it does, nothing notes an intent: one
--- nobody takes would linger 7 days and claim the next copy you're mailed.
function V.IntentTaken(source)
    local takers = F.IntentTakers
    return type(takers) == "table" and takers[source] == true
end

--- The alt the AMOUNT window can buy for (GAP-23's FOR button): your
--- focus alt (core's pick for this item), when it can be mailed to it.
--- nil: switched off, no focus alt, it can't reach that alt, or Bags
--- doesn't set shop purchases aside (the button would do nothing).
function V.BuyForAlt(id)
    if not (id and V.AltOn("buyFor") and V.IntentTaken("vendor")) then return nil end
    local key = altCall("Focus", "vendor", id)
    local me = myKey()
    if not listedAlt(key) then return nil end
    if altCall("CanReach", me, key, id) ~= true then return nil end
    return key
end

--- A purchase made for `key`: core remembers it (F.Alts:AddIntent,
--- source "vendor") so ForeverForge Bags sets it aside for that alt.
--- One call per purchase. True when it was saved (never while Bags
--- doesn't take shop purchases, V.IntentTaken).
function V.NoteBoughtFor(id, key)
    if not (id and type(key) == "string" and V.IntentTaken("vendor")) then return false end
    return altCall("AddIntent", id, key, "vendor") and true or false
end

--------------------------------------------- Usable by (VEND-02)

-- The USABLE ONLY button steps through who it's for: you, your focus
-- alt, then any of your characters (vendor.alts.usableBy). For an alt:
-- gear and items through core's F.Alts:UseCheck, recipes through
-- ForeverForge Training's saved recipes ("can learn now"). Unknown
-- counts as no - the filter never shows a guess.

local usableCache, usableAt = {}, 0

--- The alt the filter's "focus" step means, or nil.
function V.UsableFocus()
    if not V.AltOn("usableBy") then return nil end
    local key = altCall("Focus", "vendor")
    if listedAlt(key) then return key end
    return nil
end

--- Can `key` use (or learn now) this item? true / false; unknown: false.
function V.AltCanUse(key, id)
    if not (key and id) then return false end
    local clock = GetTime and GetTime() or 0
    if clock - usableAt > MARK_LIFE then
        wipe(usableCache)
        usableAt = clock
    end
    local ck = key .. "|" .. tostring(id)
    local hit = usableCache[ck]
    if hit ~= nil then return hit end
    local yes, known = false, true
    local PA = profAlts()
    local ri = PA and call(PA.RecipeItem, id)
    if type(ri) == "table" and ri.line then
        yes = call(PA.RecipeStatus, key, ri) == "can"
    else
        local u = altCall("UseCheck", key, id)
        if type(u) == "table" then
            yes = u.verdict == "yes"
        else
            yes = altCall("CanUse", key, id) == "yes"
        end
        -- Item data not in yet: asked again next time, not remembered.
        if not yes and not itemData(id) then known = false end
    end
    if known then usableCache[ck] = yes end
    return yes
end

--- The filter as it stands: nil (off), "me", "focus" or "any". The alt
--- steps fall back to "me" while they can't apply.
function V.UsableMode()
    if not V.Get("filter.usable", false) then return nil end
    local mode = V.Get("filter.usableBy", "me")
    if mode ~= "focus" and mode ~= "any" then return "me" end
    if not V.AltOn("usableBy") then return "me" end
    if mode == "focus" and not V.UsableFocus() then return "me" end
    return mode
end

--- The next step, saved: off -> you -> focus alt -> any of yours -> off
--- (only off and you while the alt steps can't apply). Returns it.
function V.NextUsableMode()
    local cur = V.UsableMode() or false
    local order = { false, "me" }
    if V.AltOn("usableBy") then
        if V.UsableFocus() then order[#order + 1] = "focus" end
        order[#order + 1] = "any"
    end
    local at = 1
    for i, m in ipairs(order) do if m == cur then at = i end end
    local nxt = order[at % #order + 1]
    V.Set("filter.usable", nxt and true or false)
    if nxt then V.Set("filter.usableBy", nxt) end
    return nxt or nil
end

--- Who the filter `mode` asks about, worked out once for a whole list:
--- { focus = key | nil, rows = { alt keys } } (V.PassesUsable's ctx).
function V.UsableContext(mode)
    local ctx = { rows = {} }
    if mode == "focus" then
        ctx.focus = V.UsableFocus()
    elseif mode == "any" then
        local me = myKey()
        local rows = altCall("List", {})
        for _, row in ipairs(type(rows) == "table" and rows or {}) do
            if row.key and not row.isMe and row.key ~= me then ctx.rows[#ctx.rows + 1] = row.key end
        end
    end
    return ctx
end

--- Does a shop item (V.ItemInfo) pass the filter `mode`? `ctx`: from
--- V.UsableContext(mode), once per list (worked out here when not given).
function V.PassesUsable(info, mode, ctx)
    if not mode or not info then return true end
    if mode == "me" then return info.isUsable and true or false end
    ctx = ctx or V.UsableContext(mode)
    if mode == "focus" then return V.AltCanUse(ctx.focus, info.itemID) end
    if info.isUsable then return true end
    for _, key in ipairs(ctx.rows) do
        if V.AltCanUse(key, info.itemID) then return true end
    end
    return false
end

------------------------------------- Ammo for your focus alt (VEND-05)

-- Your focus alt's bow or gun and the ammo its bags held at its last read
-- (F.Alts:Ammo). A Hunter under V.ALT_AMMO_WANT: a shop that sells ammo
-- it can use asks once a visit to buy the rest, for you to mail (set
-- aside for it - an intent - while ForeverForge Bags takes shop
-- purchases, V.IntentTaken). Never the ammo you use yourself. One click
-- buys, queued after your own; nothing is bought by itself.
-- Bought once, it isn't offered again until that alt's bags are read
-- again (vendor.altAmmoBought[key] = the bags read it was bought on).
V.ALT_AMMO_WANT = 1000
local KIND_OF = { arrow = 2, bullet = 3 }

--- What the question would offer: { key, kind (2 / 3), word ("arrows" /
--- "bullets"), have, at (its bags read), info (the shop's best ammo for
--- it), data, count, cost, why } or nil.
function V.AltAmmoPlan()
    if not V.AltOn("altAmmo") then return nil end
    -- "Buy ammo at shops" off: no ammo for anyone (2.9.7).
    if not V.AmmoOn() then return nil end
    local key = altCall("Focus", "vendor")
    local me = myKey()
    if not listedAlt(key) then return nil end
    -- Warriors and rogues carry a bow to pull with: Hunters only.
    local v = altCall("Get", key)
    if not (type(v) == "table" and v.class == "HUNTER") then return nil end
    local kindName, have, _, at = altCall("Ammo", key)
    local kind = KIND_OF[kindName or ""]
    have = tonumber(have)
    -- Its bags never read: unknown, so nothing is offered.
    if not (kind and have and at) or have >= V.ALT_AMMO_WANT then return nil end
    -- Already bought for it since that read: it's on its way.
    local bought = V.Get("altAmmoBought")
    local boughtAt = type(bought) == "table" and tonumber(bought[key]) or nil
    if boughtAt and boughtAt >= at then return nil end
    local level = tonumber(v.level)
    if not level then return nil end
    -- Never the ammo you use yourself: it would join your stacks (and
    -- your auto shot would fire it).
    local b = bags()
    local slot = ammoSlot()
    local worn = slot and call(GetInventoryItemID, "player", slot)
    local best, bestData
    for i = 1, V.NumItems() do
        local id = call(GetMerchantItemID, i)
        if id and id ~= worn and countOf(b, id) == 0 and isAmmo(id, kind) then
            local d = itemData(id)
            if d and d.minLevel <= level and (not bestData or better(d, bestData)) then
                local info = V.ItemInfo(i)
                if buyable(info) then best, bestData = info, d end
            end
        end
    end
    if not best then return nil end
    if altCall("CanReach", me, key, best.itemID) ~= true then return nil end
    local lot = best.stackCount
    local lots = math.ceil((V.ALT_AMMO_WANT - have) / lot)
    local stack = bestData.stack or lot
    local room = freeFor(b, 0) * stack + partialRoom(b, best.itemID, stack)
    local n, why = capLots(best, lots, room, GetMoney() or 0)
    if n <= 0 then return nil end
    return { key = key, kind = kind, word = kind == 3 and "bullets" or "arrows", have = have, at = at,
        info = best, data = bestData, count = n * lot, cost = (best.price or 0) * n, why = why }
end

--- The question's words: "Brandy Mae (Hunter 22) has 180 arrows (read 2
--- days ago). Buy 800 Jagged Arrow for them for 3s 20c?"
function V.AltAmmoText(plan)
    local who = V.AltName(plan.key)
    local cl = altCall("ClassLevel", plan.key)
    local age = agoText(plan.at, true)
    local after = V.IntentTaken("vendor") and "It's set aside for them in your bags, ready to mail."
        or "Mail it to them afterwards."
    local text = string.format("%s%s has %s %s%s.\n\nBuy %s %s for them for %s? %s",
        who, (type(cl) == "string" and cl ~= "") and (" (" .. cl .. ")") or "", V.Number(plan.have), plan.word,
        age ~= "" and (" (read " .. age .. ")") or "", V.Number(plan.count), plan.data.name or "?", V.Money(plan.cost),
        after)
    if plan.why and SHORT[plan.why] then text = text .. "\n\n" .. SHORT[plan.why] end
    return text
end

--- Ask about your focus alt's ammo at this visit (V.CheckSupplies).
--- True when it asked.
function V.AskAltAmmo(mine)
    local plan = V.AltAmmoPlan()
    if not plan then return false end
    -- Its own buttons: STOP ASKING here means "don't offer", never "buy
    -- without asking" (the restock question's meaning).
    V.Dialog:Ask({
        title = "Ammo for " .. V.AltName(plan.key, true), text = V.AltAmmoText(plan), cancelText = "NOT NOW",
        buttons = {
            { "BUY", "primary", function()
                if not sameVisit(mine) then V.Say("the shop has closed - nothing was bought.") return end
                -- Queued behind your own ammo and restock (asked just
                -- before), and counted again when its turn comes: bags and
                -- gold will have moved by then.
                V.Queue({ { supply = true, fn = function(done)
                    local now = V.AltAmmoPlan()
                    if not now or now.key ~= plan.key then
                        -- Said, without stopping whatever is queued after.
                        V.Say("nothing to buy for that alt now.")
                        done()
                        return
                    end
                    queueNext({ buyJob(now.info, now.count), { supply = true, fn = function(next)
                        local aside = V.NoteBoughtFor(now.info.itemID, now.key)
                        -- Not offered again until its bags are read again.
                        local old, bought = V.Get("altAmmoBought"), {}
                        if type(old) == "table" then for k, t in pairs(old) do bought[k] = t end end
                        bought[now.key] = now.at
                        V.Set("altAmmoBought", bought)
                        V.Say(string.format("bought %s %s for %s - %s", V.Number(now.count), now.data.name or "?",
                            V.AltName(now.key, true), aside and "set aside for them in your bags." or "mail it to them."))
                        next()
                    end } })
                    done()
                end } })
            end },
            { "STOP ASKING", "ghost", function()
                V.Set("alts.altAmmo", false)
                V.Say("won't offer ammo for your alts any more - switch it back on under Core \194\187 Automations.")
            end },
        },
    })
    return true
end

---------------------------------------------------------- Buyback wants

-- "Brandy Mae could use this: <words>".
local WANT_WORDS = {
    filed = "set aside for them", upgrade = "an upgrade", bought = "you bought it for them",
    intent = "you bought it for them", mats = "crafting materials", quest = "a quest of theirs needs it",
    recipe = "a recipe they can learn", disenchant = "to disenchant", ["turn-in"] = "a rep turn-in they need",
}
-- The read each reason rests on, for its age.
local WANT_AGE = {
    upgrade = "equip", mats = "profs", quest = "quests", recipe = "recipes",
    disenchant = "profs", ["turn-in"] = "rep",
}
-- Core's suggestions that DON'T count here - the same as ForeverForge
-- Bags' "Don't auto-sell what an alt could use" (its AG.SELL_WEAK): food,
-- drink, potions or bandages "for its level", ammo and class reagents
-- would flag most of what you sell, so they count only when set aside for
-- an alt in the bags or bought for one. Everything else counts: an
-- upgrade, bought for them, a quest item or recipe of theirs, an alt you
-- gave the Disenchanter role, a rep turn-in they still need.
V.WANT_WEAK = { ["for its level"] = true, ["for its First Aid"] = true, ammo = true, ["class reagent"] = true }
-- The core rules that only ever give those weak answers: left out of the
-- question, so an alt whose real answer is still loading says "not yet"
-- instead of hiding behind a weak one.
V.WANT_WEAK_RULES = { altammo = true, altconsumable = true }

-- Bags' list when it is loaded (one rule for both), else ours.
local function weakReasons()
    local FB = _G.ForeverForgeBags
    local AG = type(FB) == "table" and FB.AltGroups
    local w = type(AG) == "table" and AG.SELL_WEAK
    return type(w) == "table" and w or V.WANT_WEAK
end

-- The binding lines that make a copy yours alone (a bind-on-equip piece
-- you wore says "Soulbound" on its tooltip, never in its item info).
local function boundWords()
    local out = {}
    for _, name in ipairs({ "ITEM_SOULBOUND", "ITEM_ACCOUNTBOUND", "ITEM_BNETACCOUNTBOUND" }) do
        local w = _G[name]
        if type(w) == "string" and w ~= "" then out[w] = true end
    end
    if not next(out) then out["Soulbound"] = true end
    return out
end

local function lineText(l)
    local t = type(l) == "table" and l.leftText or l
    if type(t) ~= "string" or (issecretvalue and issecretvalue(t)) then return nil end
    return t
end

--- Is buyback slot `index`'s copy bound to you? true / false, or nil
--- while its tooltip can't be read (or says it's still loading).
function V.BuybackBound(index)
    if not index then return nil end
    local data = call(C_TooltipInfo and C_TooltipInfo.GetBuybackItem, index)
    if type(data) ~= "table" or type(data.lines) ~= "table" or #data.lines == 0 then return nil end
    local words, loading = boundWords(), _G.RETRIEVING_ITEM_INFO
    for _, l in ipairs(data.lines) do
        local t = lineText(l)
        if t and words[t] then return true end
        if t and loading and t == loading then return nil end
    end
    return false
end

--- Did one of your alts want this sold item (GAP-22)? key, reason - from
--- ForeverForge Bags' alt groups (set aside for that alt), else core's
--- Destinations with a reason that isn't weak (V.WANT_WEAK: bought for
--- them, an upgrade, a quest item or recipe of theirs, disenchanting,
--- a rep turn-in).
--- `index`: its buyback slot, read for "Soulbound" (a bind-on-equip piece
--- you wore can't be mailed, and its link doesn't say so). nil for none,
--- for gray items and bound copies; nil, nil, true while it can't be told
--- yet (asked again on the next look, never guessed).
function V.AltWanted(link, index)
    if type(link) ~= "string" or not V.AltOn("buyback") then return nil end
    local id = tonumber(string.match(link, "item:(%d+)"))
    if not id then return nil end
    local bound = V.BuybackBound(index)
    if bound == nil then
        -- Its tooltip can't say: only an item that never binds is sure to
        -- be free (and only once its info is in: unknown is never yes).
        -- (pcall itself: `call` keeps 8 values, the binding is the 14th.)
        local get = C_Item and C_Item.GetItemInfo
        local ok, name, _, _, _, _, _, _, _, _, _, _, _, _, bindType
        if type(get) == "function" then
            ok, name, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(get, link)
        end
        if not (ok and name) or bindType ~= 0 then return nil, nil, true end
        bound = false
    end
    local cacheKey = link .. (bound and "#b" or "#u")
    local hit = wantCache[cacheKey]
    if hit ~= nil then
        if hit then return hit.key, hit.reason end
        return nil
    end
    local quality = select(3, call(C_Item and C_Item.GetItemInfo, link))
    if quality == 0 or bound then
        wantCache[cacheKey] = false
        return nil
    end
    local key, reason
    local FB = _G.ForeverForgeBags
    local AG = type(FB) == "table" and FB.AltGroups
    if type(AG) == "table" and type(AG.Of) == "function" then
        key, reason = call(AG.Of, AG, id)
        if key and altCall("IsIncluded", key) == false then key, reason = nil, nil end
    end
    if not key then
        local list, why = altCall("Destinations", { link = link, bound = false },
            { intents = true, skip = V.WANT_WEAK_RULES })
        local weak, dropped = weakReasons(), false
        for _, e in ipairs(type(list) == "table" and list or {}) do
            local r = type(e) == "table" and e.key and (e.reason or e.rule)
            if r and not weak[r] then
                key, reason = e.key, r
                break
            end
            if r then dropped = true end
        end
        if not key and why == "unknown" then return nil, nil, true end
        -- Only weak answers (from a rule not left out above): another alt's
        -- real answer may still be loading behind them, so no remembered
        -- "no" - the next look asks again.
        if not key and dropped then return nil end
    end
    wantCache[cacheKey] = key and { key = key, reason = reason } or false
    return key, reason
end

--- "Brandy Mae could use this: an upgrade  ·  2h" (the age of the read
--- the reason rests on).
function V.WantText(key, reason)
    local text = V.AltName(key) .. " could use this: " .. (WANT_WORDS[reason] or tostring(reason or "set aside"))
    local src = WANT_AGE[reason]
    if src then
        local age = altCall("AgeText", key, src, { color = true })
        if type(age) == "string" and age ~= "" then text = text .. DOT .. age end
    end
    return text
end

--- The alt's own color, else its class color, else nil: { r, g, b }.
function V.AltColor(key)
    local c = altCall("Color", key)
    if type(c) == "table" and tonumber(c.r or c[1]) then return { c.r or c[1], c.g or c[2], c.b or c[3] } end
    local v = altCall("Get", key)
    local cc = type(v) == "table" and v.class and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[v.class]
    if type(cc) == "table" and cc.r then return { cc.r, cc.g, cc.b } end
    return nil
end

-- What the buyback list held when last looked at (link -> copies), the
-- sales already told about this visit, and new sales that couldn't be
-- told yet (asked again on each refresh until they can, or the shop
-- closes).
local soldSeen, soldTold, soldPending = {}, {}, {}

-- link -> { n = copies, at = { buyback slot, ... } }.
local function buybackLinks()
    local out = {}
    for i = 1, call(GetNumBuybackItems) or 0 do
        local link = call(GetBuybackItemLink, i)
        if link then
            local e = out[link] or { n = 0, at = {} }
            e.n = e.n + 1
            e.at[#e.at + 1] = i
            out[link] = e
        end
    end
    return out
end

local function seenCounts(list)
    local out = {}
    for link, e in pairs(list) do out[link] = e.n end
    return out
end

--- Something you just sold that an alt wanted: one line in chat, only on
--- a match, once a visit (GAP-22). Your earlier sales were noted as the
--- shop opened, so only new ones speak; one that can't be told yet (its
--- data still loading) is asked again on the next refresh.
function V.CheckSold()
    local now = buybackLinks()
    local pendingNow = {}
    if V.AltOn("buyback") then
        for link, e in pairs(now) do
            if (e.n > (soldSeen[link] or 0) or soldPending[link]) and not soldTold[link] then
                local key, reason, waiting
                for _, i in ipairs(e.at) do
                    local k, r, w = V.AltWanted(link, i)
                    if k then
                        key, reason = k, r
                        break
                    end
                    if w then waiting = true end
                end
                if key then
                    soldTold[link] = true
                    V.Say(string.format("you sold %s - %s. Buy it back on the Buyback tab.", link, V.WantText(key, reason)))
                elseif waiting then
                    pendingNow[link] = true
                end
            end
        end
    end
    soldPending = pendingNow
    soldSeen = seenCounts(now)
end

V:On("OPENED", function()
    wipe(recipeCache)
    wipe(wantCache)
    soldTold = {}
    soldPending = {}
    soldSeen = seenCounts(buybackLinks())
end)

V:On("REFRESH", function() V.CheckSold() end)

------------------------------------------------------------------ Events

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "MERCHANT_SHOW", "MERCHANT_CLOSED", "MERCHANT_UPDATE", "MERCHANT_FILTER_ITEM_UPDATE",
    "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
    "BAG_UPDATE_DELAYED", "PLAYER_MONEY", "GET_ITEM_INFO_RECEIVED", "UPDATE_INVENTORY_DURABILITY",
    "GUILDBANK_UPDATE_WITHDRAWMONEY", "UI_ERROR_MESSAGE", "CURRENCY_DISPLAY_UPDATE")

local pending = false
local function refreshSoon()
    if pending or not V.open then return end
    pending = true
    C_Timer.After(0.05, function()
        pending = false
        if V.open then V:Fire("REFRESH") end
    end)
end
V.RefreshSoon = refreshSoon

--- The shop has closed: ours goes too. Safe to call more than once.
function V.Closed()
    if not V.open then return end
    V.open = false
    V.StopBuying()
    V:Fire("CLOSED")
end

local MERCHANT = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Merchant

--- Still talking to a merchant? nil when the client can't say.
function V.StillAtMerchant()
    local pim = C_PlayerInteractionManager
    if not (pim and pim.IsInteractingWithNpcOfType and MERCHANT) then return nil end
    local ok, yes = pcall(pim.IsInteractingWithNpcOfType, MERCHANT)
    if not ok then return nil end
    return yes and true or false
end

-- Walking away doesn't always say "shop closed": with WoW's own settings
-- window open, Blizzard's shop window never appears, and nothing closed
-- ours - its X did nothing either (MacDuff, core 1.26.7). So while it's
-- open we also ask the game, twice a second, whether you're still at a
-- merchant.
-- The answer only counts once it has said "yes" this visit, so a client
-- where it means something else can never close a good shop window.
local watch = CreateFrame("Frame")
local since, misses, trusted = 0, 0, false
watch:SetScript("OnUpdate", function(_, elapsed)
    if not V.open then misses, trusted = 0, false return end
    since = since + elapsed
    if since < 0.5 then return end
    since = 0
    local at = V.StillAtMerchant()
    if at then
        trusted, misses = true, 0
    elseif at == false and trusted then
        misses = misses + 1
        if misses >= 2 then misses = 0 V.Closed() end
    end
end)

ev:SetScript("OnEvent", function(_, event, a1)
    if event == "MERCHANT_SHOW" then
        V.open = true
        V:Fire("OPENED")
    elseif event == "MERCHANT_CLOSED" then
        -- Fires more than once as the shop closes; act on the first.
        V.Closed()
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        if MERCHANT and a1 == MERCHANT then V.Closed() end
    elseif event == "UI_ERROR_MESSAGE" then
        -- Bags full, not enough money, too far away: stop a bulk buy
        -- rather than keep asking. (Not a task of its own: those stop only
        -- on what they see themselves.)
        if Buy.running and Buy.job and not Buy.job.fn then
            finish("stopped buying (" .. (Buy.job.done or 0) .. " bought).")
        end
    elseif event == "PLAYER_MONEY" then
        V:Fire("MONEY")
        refreshSoon()
        refreshLive()
    elseif event == "BAG_UPDATE_DELAYED" then
        refreshSoon()
        refreshLive()
    else
        refreshSoon()
    end
end)
