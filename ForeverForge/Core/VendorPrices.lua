--[[---------------------------------------------------------------------------
    ForeverForge - Core/VendorPrices.lua

    What a vendor REALLY pays for an item.

    Forever's server pays less than the client's item data says for some
    items: recipes listed at 2s sell for 1s 50c, and a Greater Magic Wand
    went from 15s to 1c in a patch while the client still says 15s. So
    anything that judges "worth more at a vendor" (the sniper's Under
    vendor, the auction tooltip, bag sorting, junk totals) can be wrong.

    The buyback list knows the truth: it shows what you were paid for each
    of the last 12 things you sold. Each time a shop opens or its list
    changes (you sold something), those prices are read and remembered for
    every character on the account:

        ForeverForgeDB.vendorPrices[itemID] = { p = copper each,
            t = time() last seen, c = the client's price then }

    The newest sale wins, so a patch that changes a price is picked up the
    next time you sell one.

    For everything else there is one call:

        F.VendorPrice(item [, raw])   -> copper each, how
            item: itemID, numeric string or item link.
            how:  "seen" (learned from a sale), "client" (the item data),
                  "estimate" (the item data less the safety margin).
            nil while the item isn't loaded yet (it's asked for).
            raw = true skips the safety margin: for totals and sorting,
            where the best guess is wanted rather than a careful one.
        F.VendorPriceLearned(item)    -> copper each, time seen; or nil

    Safety margin (Automations, SELL PRICES, default off): items you haven't
    sold yet count as N% lower, so the sniper doesn't buy at 1s 99c what a
    vendor turns out to pay 1s 50c for.

    Damaged gear sells for less (in proportion to its durability), and the
    buyback list doesn't say how damaged it was - so a damaged sale is only
    learned when the buyback tooltip shows full durability.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local VP = {}
F.VendorPrices = VP

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g end
end

local function db()
    if type(ForeverForgeDB) ~= "table" then return nil end
    ForeverForgeDB.vendorPrices = ForeverForgeDB.vendorPrices or {}
    return ForeverForgeDB.vendorPrices
end

local function store() return F.Config:GetStore("core") end

--- The item's ID from an ID, a numeric string or a link.
local function itemIDOf(item)
    if type(item) == "number" then return item end
    if type(item) ~= "string" then return nil end
    local id = tonumber(item) or tonumber(string.match(item, "item:(%d+)"))
    if id then return id end
    local instant = C_Item and C_Item.GetItemInfoInstant
    return (call(instant, item))
end
VP.ItemID = itemIDOf

--- The client's sell price (GetItemInfo's 11th return), or nil while the
--- item isn't loaded - then it's asked for, so the next look has it.
local function clientPrice(item)
    if item == nil then return nil end
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local ok, sell = pcall(function() return select(11, fn(item)) end)
    if ok and type(sell) == "number" then return sell end
    local id = itemIDOf(item)
    if id and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return nil
end
VP.ClientPrice = clientPrice

--- The safety margin for unlearned prices: 0 (off) to 0.9. Kept until a
--- setting changes: the sniper asks for every item it looks at.
local margin
function VP.Margin()
    if margin then return margin end
    local s = store()
    if not (s and s:Get("vendor.prices.margin", false)) then
        margin = 0
    else
        local pct = tonumber(s:Get("vendor.prices.marginPct", 25)) or 25
        margin = math.max(0, math.min(90, pct)) / 100
    end
    return margin
end
F.Registry:On("FG_SETTING_CHANGED", function() margin = nil end)
F.Registry:On("FG_SCOPE_CHANGED", function() margin = nil end)

function F.VendorPriceLearned(item)
    local all = db()
    local id = itemIDOf(item)
    local rec = all and id and all[id]
    if type(rec) == "table" and type(rec.p) == "number" then return rec.p, rec.t end
    return nil
end

function F.VendorPrice(item, raw)
    local learned = F.VendorPriceLearned(item)
    if learned then return learned, "seen" end
    local c = clientPrice(item)
    if not c then return nil end
    local m = (not raw and c > 0) and VP.Margin() or 0
    if m > 0 then return math.floor(c * (1 - m)), "estimate" end
    return c, "client"
end

--- How many prices are remembered, and how many of those differ from the
--- client's: n, differ.
function VP.Count()
    local n, differ = 0, 0
    for _, rec in pairs(db() or {}) do
        if type(rec) == "table" then
            n = n + 1
            if rec.c and rec.c ~= rec.p then differ = differ + 1 end
        end
    end
    return n, differ
end

--- Learned prices that differ from the client's, most recent first:
--- { { id, p, c, t }, ... }.
function VP.Differences()
    local out = {}
    for id, rec in pairs(db() or {}) do
        if type(rec) == "table" and rec.c and rec.c ~= rec.p then
            out[#out + 1] = { id = id, p = rec.p, c = rec.c, t = rec.t or 0 }
        end
    end
    table.sort(out, function(a, b) return a.t > b.t end)
    return out
end

--------------------------------------------------------------- Learning

-- "Durability %d / %d" as a pattern, from the game's own text so it works
-- in every language.
local durabilityPattern
local function durabilityOf(lines)
    if not durabilityPattern then
        local t = type(DURABILITY_TEMPLATE) == "string" and DURABILITY_TEMPLATE or "Durability %d / %d"
        t = string.gsub(t, "%%d", "\001")
        t = string.gsub(t, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
        durabilityPattern = string.gsub(t, "\001", "(%%d+)")
    end
    for _, l in ipairs(lines) do
        local text = l.leftText
        if type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
            local cur, max = string.match(text, durabilityPattern)
            if cur then return tonumber(cur), tonumber(max) end
        end
    end
    return nil
end

--- Was buyback slot `i` sold damaged? (Its price is then lower than the
--- item's real one.) false when its tooltip can't be read: most things
--- sold have no durability, and looted gear comes undamaged.
local function soldDamaged(i)
    local tip = C_TooltipInfo and C_TooltipInfo.GetBuybackItem
    local data = call(tip, i)
    if type(data) ~= "table" or type(data.lines) ~= "table" then return false end
    local cur, max = durabilityOf(data.lines)
    return cur ~= nil and max ~= nil and cur < max
end

--- Read the buyback list and remember what each thing sold for.
--- Returns how many prices were new or changed.
function VP.Scan()
    local all = db()
    if not all then return 0 end
    local now = time and time() or 0
    local changed = {}
    for i = 1, call(GetNumBuybackItems) or 0 do
        local _, _, price, quantity = call(GetBuybackItemInfo, i)
        local id = itemIDOf(call(GetBuybackItemLink, i))
        quantity = tonumber(quantity) or 0
        -- A sale for nothing can't happen (worthless items can't be sold),
        -- so 0 means the list isn't filled in yet. (Secret first: comparing
        -- a secret value is an error.)
        if id and type(price) == "number" and not (issecretvalue and issecretvalue(price))
            and price > 0 and quantity > 0 then
            local each = math.floor(price / quantity + 0.5)
            local rec = all[id]
            if type(rec) == "table" and rec.p == each then
                rec.t = now
                -- The game's own price may have changed in a patch, or not
                -- been loaded at the first sale: /ffv prices compares with it.
                rec.c = clientPrice(id) or rec.c
            elseif quantity > 1 or not soldDamaged(i) then
                all[id] = { p = each, t = now, c = clientPrice(id) }
                changed[#changed + 1] = id
            end
        end
    end
    if #changed > 0 and F.Registry and F.Registry.Broadcast then
        F.Registry:Broadcast("FG_VENDOR_PRICES", changed)
    end
    return #changed
end

-- The list fills in a moment after the shop opens, and each sale changes
-- it: read it once things settle.
local pending = false
local function scanSoon(delay)
    if pending then return end
    pending = true
    C_Timer.After(delay or 0.5, function()
        pending = false
        call(VP.Scan)
    end)
end

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "MERCHANT_SHOW", "MERCHANT_UPDATE")
ev:SetScript("OnEvent", function(_, event)
    scanSoon(event == "MERCHANT_SHOW" and 1 or 0.5)
end)
