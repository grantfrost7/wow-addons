--[[---------------------------------------------------------------------------
    ForeverForge Frost - Profit.lua

    Estimated profit of a sniper run: for every purchase, what disenchanting
    it is expected to bring (the DE Values tab's value for its armor/weapon
    kind and required level, priced when it was bought) minus what it cost.
    Shown on the Sniper tab's status line next to "Bought N for X", and said
    in chat when the run stops. Lifetime totals are kept in ForeverForgeFrostDB.

    The find the wheel offers next gets its own estimate too (1.7.2): its
    disenchant value minus its price, added to the "Next:" line (Sniper tab
    and Live Board) before you spin - for the whole listing once its count is
    known, per item ("ea") until then.

    Only green armor and weapons of required level 21-60 have a value; other
    purchases are counted as "not valued" and left out of the profit.
-------------------------------------------------------------------------------]]

if not (ForeverForge and ForeverForgeAuction and ForeverForgeFrost and ForeverForgeAuction.Sniper) then return end

local A = ForeverForgeAuction
local Frost = ForeverForgeFrost
local Sniper = A.Sniper

local CLASS_KIND = { [2] = "weapon", [4] = "armor" }
local UNCOMMON = 2

-- This run's totals; a new GO makes a new Sniper.stats table, which starts a new run here.
local run = { stats = nil, count = 0, cost = 0, value = 0, profit = 0, unvalued = 0 }
Frost.Run = run

local function syncRun()
    if run.stats ~= Sniper.stats then
        run.stats = Sniper.stats
        run.count, run.cost, run.value, run.profit, run.unvalued = 0, 0, 0, 0, 0
        run.reported = false
    end
end

--- Expected disenchant value of one of this item (copper, after the AH cut),
--- or nil and why. Uses current mat prices, fresh or not - it's an estimate.
function Frost.ItemValue(itemID)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local ok, _, _, quality, _, reqLevel, _, _, _, _, _, _, classID = pcall(getInfo, itemID)
    if not ok or not quality then return nil, "item not loaded" end
    local kind = CLASS_KIND[classID]
    if not kind then return nil, "not armor or a weapon" end
    if quality ~= UNCOMMON then return nil, "not green" end
    for _, range in ipairs(Frost.KIND[kind].ranges) do
        if reqLevel and reqLevel >= range.min and reqLevel <= range.max then
            local value = Frost.RangeValue(range)
            if value then return value, nil, range end
            return nil, "mats not priced"
        end
    end
    return nil, "level " .. tostring(reqLevel) .. " not on the table"
end

local function signedMoney(copper)
    copper = math.floor((copper or 0) + 0.5)
    if copper < 0 then return "|cffff6666-" .. A.MoneyPlain(-copper) .. "|r" end
    return "|cff55ff55+" .. A.MoneyPlain(copper) .. "|r"
end
Frost.SignedMoney = signedMoney

--- "est. profit +1g 20s (2 not valued)" for this run, or nil before any buy.
function Frost.ProfitText()
    syncRun()
    if run.count == 0 and run.unvalued == 0 then return nil end
    local text = "est. profit " .. signedMoney(run.profit)
    if run.unvalued > 0 then text = text .. string.format(" (%d not valued)", run.unvalued) end
    return text
end

--- Estimated profit of the find the wheel offers next (copper), and true
--- when it is per item because the listing's count isn't known yet; nil
--- when the item has no disenchant value (not a green armor or weapon of a
--- level on the table, or mats not priced).
function Frost.FindProfit(info)
    local e = info and info.find
    if type(e) ~= "table" then return nil end
    local itemID = e.itemID or (type(e.key) == "table" and e.key.itemID)
    if not itemID then return nil end
    local value = Frost.ItemValue(itemID)
    if not value then return nil end
    if info.qty and info.total then return value * info.qty - info.total, false end
    if info.each then return value - info.each, true end
    return nil
end

-- "Next: Indomitable Gauntlets · 2g 50s 0c ea · x1 · 2g 50s 0c · target: ... · est. profit +1g 10s"
-- Sniper.FindInfoText makes that line for the Sniper tab, the Live Board and
-- its tooltip, so the estimate is added there.
local findInfoText = Sniper.FindInfoText
if findInfoText and Sniper.FindInfo then
    Sniper.FindInfoText = function(info)
        info = info or Sniper.FindInfo()
        local text = findInfoText(info)
        if not text then return nil end
        local ok, profit, perItem = pcall(Frost.FindProfit, info)
        if ok and profit then
            text = text .. "  \194\183  est. profit " .. signedMoney(profit) .. (perItem and " ea" or "")
        end
        return text
    end
end

-- Every purchase: Sniper.Note("bought", ...) runs right after the purchase
-- was put first in Sniper.last (with its itemID and total cost).
hooksecurefunc(Sniper, "Note", function(what, name, qty)
    if what ~= "bought" then return end
    syncRun()
    local entry = Sniper.last and Sniper.last[1]
    if not (entry and entry.itemID and entry.qty == qty) then
        run.unvalued = run.unvalued + 1
        return
    end
    local cost = tonumber(entry.cost) or 0
    local n = tonumber(entry.qty) or 1
    local each = Frost.ItemValue(entry.itemID)
    if not each then
        run.unvalued = run.unvalued + 1
        return
    end
    local value = each * n
    run.count = run.count + n
    run.cost = run.cost + cost
    run.value = run.value + value
    run.profit = run.profit + value - cost
    local life = Frost.DB()
    life.profit = life.profit or { count = 0, cost = 0, value = 0, profit = 0 }
    life.profit.count = life.profit.count + n
    life.profit.cost = life.profit.cost + cost
    life.profit.value = life.profit.value + value
    life.profit.profit = life.profit.profit + value - cost
end)

-- The status line: "Bought 11 for 16g 61s 33c · est. profit +4g 2s · missed 0 · ..."
-- while running, and "Last run: bought 11 for 16g 61s 33c. Est. profit ..." after.
local SEP = "   \194\183   "
local View = A.SniperView
if View and View.RefreshStatus then
    hooksecurefunc(View, "RefreshStatus", function(self)
        local text = Frost.ProfitText()
        if not text then return end
        if Sniper.running and self.line2 then
            local line = self.line2:GetText() or ""
            local at = line:find(SEP .. "missed", 1, true)
            if at then
                self.line2:SetText(line:sub(1, at - 1) .. SEP .. text .. line:sub(at))
            end
        elseif not Sniper.running and self.big and Sniper.stats.bought > 0 then
            local line = self.big:GetText() or ""
            if line:find("^Last run") then
                self.big:SetText(line .. " " .. text:gsub("^est%.", "Est.") .. ".")
            end
        end
    end)
end

-- Said in chat when a run ends.
hooksecurefunc(Sniper, "Stop", function()
    syncRun()
    -- Stop can run more than once a run (done, then the AH closing): say it once.
    if run.reported or (run.count == 0 and run.unvalued == 0) then return end
    run.reported = true
    local life = Frost.DB().profit
    Frost.Say(string.format("this run: %d disenchantable bought for %s, worth about %s to disenchant - est. profit %s%s.%s",
        run.count, A.MoneyPlain(run.cost), A.MoneyPlain(run.value), signedMoney(run.profit),
        run.unvalued > 0 and string.format(" (%d purchases not valued)", run.unvalued) or "",
        life and string.format(" All runs: %s.", signedMoney(life.profit)) or ""))
end)
