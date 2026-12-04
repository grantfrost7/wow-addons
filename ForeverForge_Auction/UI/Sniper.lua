--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/Sniper.lua

    The Sniper tab (it replaced Bulk buy). Top: build a target in three
    lines, in the order you decide it (Walord 10-11) - what to look for
    (search, category, rarity, level; PRESETS at its end), how it's priced
    (BUY mode, then max price or min profit in gold and/or %, read back in
    a sentence), when to stop (spend, how many, leave) - and ADD it. Middle: your targets, each switched on or off. Bottom: GO,
    then spin the mouse wheel anywhere. Finds are never listed - drawing
    them only costs time - just counted.

    With ForeverForge 2.0's alt features (core, nil-checked): BUY has
    "Upgrades for my alts" (gear an alt can use, filed for that alt when
    ForeverForge Bags is running; the BOUGHT THIS RUN tooltip names it),
    and line 3 has "Count alts" - HOW MANY counts what your alts already
    hold (fixed price, one item named with Exact). PRESETS adds targets
    made from your alts (Auction » Your alts): greens your enchanter can
    disenchant, mats their professions still gain skill with, recipes
    they can learn (View.AltPresets).

    Parzival 11-14 / Walord: BUY has "Sell" - a SELL target posts one item
    you carry when the cheapest other seller asks at least your price
    (name it, drop it on the search box, or pick it FROM BAGS); LIVE BOARD
    beside GO opens the board under the window (UI/LiveBoard.lua), and a
    tile's click finds its target here (View:Focus).

    Nothing on this page scrolls with the wheel, so the wheel always
    reaches the buy binding.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W, Kit = F.Media, F.Widgets, A.Kit
local unpackColor = M.unpackColor
local Sniper = A.Sniper

local FILTER = (Enum and Enum.AuctionHouseFilter) or {}
local F_POOR = FILTER.PoorQuality or 6
local MAX_TARGETS = 20   -- was 6 (Cosanova 11-14: more targets; the list scrolls)
local ROW_H = 34
-- BOUGHT THIS RUN always keeps at least this many lines: the target list
-- shrinks to the rows in use and scrolls when they don't all fit
-- (Warcraft Forever Gold, 10-14: the bought list was cut off).
local MIN_BOUGHT_LINES = 4
local COLS, CELL_H, GAP = 4, 16, 28   -- the BOUGHT THIS RUN grid
-- The compact GO panel (Lazerdiller 11-20, Auction » Sniper, on by
-- default): one slim row - GO, Watch only, the status and next find,
-- PASS, LIVE BOARD, MORE - so the target list gets the room. MORE opens
-- the rest under it: the speed line, the sounds and BOUGHT.
local CGO_PAD, CGO_GO_W, CGO_GO_H, CGO_BIG = 8, 96, 34, 15

local View = {}
A.SniperView = View   -- (the live board's PASS tooltip, tests)

-- The target being built or edited. Kept apart from the saved list until
-- ADD / SAVE, so half-typed edits never reach a running sniper.
local draft

local function newDraft()
    return { qualities = {}, on = true }
end

--- Is ForeverForge Bags running with its alt groupings on? Only then is
--- what the sniper notes for an alt (A.NoteBoughtFor) set aside for it
--- (A.SetsAside); otherwise the wording says to mail it.
local function bagsFiles()
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or _G.IsAddOnLoaded
    if not loaded then return false end
    local ok, on = pcall(loaded, "ForeverForge_Bags")
    if not (ok and on) then return false end
    return A.SetsAside("sniper")
end

local function presets()
    local list = {
        { "Linen Cloth", "Linen Cloth at or under your price - for tailoring greens to disenchant.",
            function() return { search = "Linen Cloth", exact = true, qualities = {}, on = true } end },
        { "Greens to disenchant", "Green armor and weapons, low level, to disenchant. Set the level range and your price.",
            function()
                return { catPath = Sniper.GEAR, qualities = { [F_POOR + 2] = true }, minLevel = 1, maxLevel = 30,
                    on = true }
            end },
        { "Under vendor price", "Anything listed for less than a vendor pays, making at least 1s a purchase. Sell it to any vendor.",
            function() return { underVendor = true, minProfit = 100, qualities = {}, on = true } end },
        { "Greens under DE value", "Green armor and weapons listed for less than they disenchant into (Low roll - the safe one), making at least 1s a purchase. Set the level range.",
            function()
                return { catPath = Sniper.GEAR, qualities = { [F_POOR + 2] = true }, minLevel = 1, maxLevel = 30,
                    underDE = true, deRoll = "low", minProfit = 100, on = true }
            end },
    }
    -- PlutoYork's idea (10-11): gear for your other characters.
    if Sniper.AltsReady and Sniper.AltsReady() then
        list[#list + 1] = { "Upgrades for my alts", "Armor and weapons that are an upgrade for one of your alts, within each alt's level window. Set the most you'll pay for one; each buy is "
            .. (bagsFiles() and "set aside for that alt in your bags." or "bought for that alt - mail it to them."),
            function() return { forAlts = true, catPath = Sniper.GEAR, qualities = {}, on = true } end }
    end
    -- Made from your alts (plan AH-08 / AH-09, Auction » Your alts).
    if A.AltOn and A.AltOn("presets") and View.AltPresets then
        local ok, more = pcall(View.AltPresets)
        for _, p in ipairs(ok and more or {}) do list[#list + 1] = p end
    end
    return list
end

------------------------------------------------- Presets from your alts

-- The Enchanting a disenchant needs, by item level (Classic's table; core
-- checks it with its probe). Used here to say how high your enchanter alt
-- can go - only with Market.DE_NO_GATE off: on Forever any Enchanting
-- disenchants any green (Parzival and sageris, tested 11-19).
local DE_STEPS = { { 20, 1 }, { 25, 25 }, { 30, 50 }, { 35, 75 }, { 40, 100 }, { 45, 125 }, { 50, 150 },
    { 55, 175 }, { 60, 200 } }
local ENCHANTING = 333
local MAX_ALT_PRESETS = 6

local function altName(key)
    local X = F.Alts
    return (X and X.Name and X:Name(key, { plain = true })) or tostring(key)
end

local function firstName(key)
    local n = altName(key)
    return n:match("^(%S+)") or n
end

local function readAge(at)
    local X = F.Alts
    if not (at and X and X.Ago) then return "" end
    return ", read " .. X:Ago(at, true) .. " ago"
end

-- Your recent price for an item, from your own scans. Mats and recipes
-- only: an item that comes in random suffixes has no plain price (each
-- suffix is priced on its own), so it has none here.
-- MONEY SAFETY (2.8.8, audit 11-19): a preset's price becomes a FIXED
-- price limit, so it comes only from your own recent scans (Market:BuyRate,
-- else your own lowest price from the last two days), never above your
-- usual price (Market:BuyUsual); a shared price only when lower. No recent
-- price of yours: no preset.
local RECENT_DAYS = 2
local function goingRate(itemID)
    if A.HasSuffixes and A.HasSuffixes(itemID) then return nil end
    local Market = A.Market
    if not (Market and Market.BuyRate and Market.BuyLow) then return nil end
    local key = A.PriceKey(itemID)
    local rate = Market:BuyRate(key)
    if not (rate and rate > 0) then rate = Market:BuyLow(key, time() - RECENT_DAYS * 86400) end
    if not (rate and rate > 0) then return nil end
    local usual = Market.BuyUsual and Market:BuyUsual(key, 1)
    if usual and usual > 0 and usual < rate then rate = usual end
    return math.floor(rate + 0.5)
end
View.PresetRate = goingRate   -- (tests)
Sniper.PresetRate = goingRate

local function itemName(id)
    local name = F.API.GetItemInfo(id)
    if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return name
end

--- Presets made from your alts (only what can be told; nothing for
--- characters never read): greens your enchanter alt can disenchant,
--- mats your alts' professions still gain skill with (counting what your
--- alts hold), recipes they can learn. Each only with a price seen.
function View.AltPresets()
    local out = {}
    local X = F.Alts
    if not X then return out end
    -- Greens your enchanter can disenchant (AH-09).
    if X.BestProfession then
        local key, skill, _, at = X:BestProfession(ENCHANTING, { reach = true })
        skill = tonumber(skill)
        local noGate = A.Market and A.Market.DE_NO_GATE
        if key and skill and skill > 0 and key ~= F.PlayerKey() and noGate then
            -- No skill gate (Market.DE_NO_GATE): every green, any level.
            out[#out + 1] = { "Greens " .. firstName(key) .. " can disenchant",
                "Green armor and weapons " .. altName(key) .. " (Enchanting " .. skill .. readAge(at)
                    .. ") can disenchant - any item level (any Enchanting disenchants any green), listed under their DE value (Low roll), making at least 1s a purchase. Mail them over to disenchant.",
                function()
                    return { catPath = Sniper.GEAR, qualities = { [F_POOR + 2] = true }, minLevel = 1,
                        underDE = true, deRoll = "low", minProfit = 100, on = true }
                end }
        elseif key and skill and key ~= F.PlayerKey() then
            -- Core's rule (Alts deConfirmed): a dev probe answer wins,
            -- else Alts.DE_CONFIRMED once Walord flips it in code.
            local AP = F.AltProbe
            local okP, e = false, nil
            if AP and AP.Get then okP, e = pcall(AP.Get, "de.thresholds") end
            local sure
            if okP and type(e) == "table" and type(e.value) == "boolean" then
                sure = e.value
            else
                sure = X.DE_CONFIRMED == true
            end
            -- Until the probe confirms the skill table, the same spare
            -- skill the tooltip asks of an alt (Market.ALT_DE_SPARE).
            local usable = sure and skill or (skill - ((A.Market and A.Market.ALT_DE_SPARE) or 25))
            local top
            for _, st in ipairs(DE_STEPS) do
                if st[2] <= usable then top = st[1] end
            end
            if top then
                local wear = math.max(1, top - 5)
                out[#out + 1] = { "Greens " .. firstName(key) .. " can disenchant",
                    "Green armor and weapons " .. altName(key) .. " (Enchanting " .. skill .. readAge(at)
                        .. ") can disenchant: item level " .. (sure and "" or "about ") .. top .. " and under (about level "
                        .. wear .. " to wear), listed under their DE value (Low roll), making at least 1s a purchase. Mail them over to disenchant.",
                    function()
                        return { catPath = Sniper.GEAR, qualities = { [F_POOR + 2] = true }, minLevel = 1, maxLevel = wear,
                            underDE = true, deRoll = "low", minProfit = 100, on = true }
                    end }
            end
        end
    end
    local rows = (X.List and X:List({ mailableOnly = true })) or {}
    -- Mats their professions still gain skill with (AH-08).
    if X.SkillUpMats and X.Profs then
        local added = 0
        for _, row in ipairs(rows) do
            if added >= 3 or #out >= MAX_ALT_PRESETS then break end
            for _, p in ipairs(X:Profs(row.key)) do
                if added >= 3 then break end
                local okM, mats = pcall(X.SkillUpMats, X, row.key, p.skillLine)
                for _, id in ipairs(okM and mats or {}) do
                    local name, rate = itemName(id), goingRate(id)
                    if name and rate then
                        local prof = p.n or "its profession"
                        out[#out + 1] = { firstName(row.key) .. ": " .. name,
                            name .. " for " .. altName(row.key) .. "'s " .. prof .. " (" .. tostring(p.s or "?") .. readAge(p.at)
                                .. "), which still gains skill with it: up to 20, counting what your alts already hold, at up to "
                                .. A.MoneyPlain(rate) .. " each (your recent price). Change the price or amount before ADD TARGET.",
                            function()
                                return { search = name, exact = true, maxPrice = rate, maxQty = 20, countAlts = true,
                                    qualities = {}, on = true }
                            end }
                        added = added + 1
                        break
                    end
                end
            end
        end
    end
    -- Recipes they can learn (AH-08): one each, the highest first.
    if X.RecipesToLearn then
        local added = 0
        for _, row in ipairs(rows) do
            if added >= 2 or #out >= MAX_ALT_PRESETS then break end
            local okR, list = pcall(X.RecipesToLearn, X, row.key)
            for _, r in ipairs(okR and list or {}) do
                local name, rate = itemName(r.item), goingRate(r.item)
                if name and rate then
                    out[#out + 1] = { firstName(row.key) .. " can learn: " .. name,
                        altName(row.key) .. " has the skill for " .. name .. " (" .. tostring(r.skill) .. " of " .. tostring(r.need)
                            .. " needed) and its saved recipes say it doesn't know it yet. One, at up to " .. A.MoneyPlain(rate) .. " (your recent price).",
                        function()
                            return { search = name, exact = true, maxPrice = rate, maxQty = 1, qualities = {}, on = true }
                        end }
                    added = added + 1
                    break
                end
            end
        end
    end
    return out
end
Sniper.AltPresets = View.AltPresets

--- A target's price mode: "fixed", "vendor", "de" or "alts" (upgrades
--- for my alts: a fixed price, on gear for your other characters).
local function priceMode(t)
    if t.sell then return "sell" end
    if t.forAlts then return "alts" end
    if t.underMarket then return "market" end
    if t.underNext then return "next" end
    if t.underDE then return "de" end
    if t.underVendor then return "vendor" end
    return "fixed"
end

local function rollOf(t)
    for _, r in ipairs(Sniper.DE_ROLLS) do if r.key == (t.deRoll or "low") then return r end end
    return Sniper.DE_ROLLS[1]
end

--- The mode menu's button text.
local function modeText(t)
    local m = priceMode(t)
    if m == "sell" then return "Sell" end
    if m == "vendor" then return "Under vendor" end
    if m == "de" then return "DE: " .. rollOf(t).short end
    if m == "alts" then return "Alt upgrades" end
    if m == "market" then return "Usual: " .. (t.marketPct or Sniper.MARKET_PCT) .. "%" end
    if m == "next" then return "Next: " .. (t.nextPct or Sniper.NEXT_PCT) .. "%" end
    return "Fixed price"
end

--- A target's price and limits in one line: "4s each, up to 2g, 40 max".
--- A by-value target's least profit as words ("1s", "20%", "1s and 20%"),
--- or nil for none set (then any profit, even 1c).
local function profitText(t)
    local gold = (t.minProfit and t.minProfit > 0) and A.MoneyPlain(t.minProfit) or nil
    local pct = (t.minPct and t.minPct > 0) and (t.minPct .. "%") or nil
    if gold and pct then return gold .. " and " .. pct end
    return gold or pct
end

------------------------------------------------------------------ The log

local LOG_W, LOG_H, LOG_ROW = 520, 360, 18
local WHAT = {
    found = { "FOUND", "accent" }, bought = { "BOUGHT", "green" },
    missed = { "MISSED", "danger" }, noanswer = { "NO ANSWER", "amber" },
    posted = { "POSTED", "green" },   -- SELL targets (Parzival 11-14)
    skipped = { "SKIPPED", "amber" },   -- priced right, not this target's (11-15)
    passed = { "PASSED", "textMuted" },   -- PASS on the find (JackaMok 11-19)
    held = { "HELD BACK", "amber" },   -- would have been a find, and why not (2.8.13: from UNDER THE HOOD)
}
local logWin

local function ago(t)
    local s = math.max(0, time() - (t or time()))
    if s < 60 then return s .. "s" end
    if s < 3600 then return math.floor(s / 60) .. "m" end
    if s < 86400 then return math.floor(s / 3600) .. "h" end
    return math.floor(s / 86400) .. "d"
end

local function logText()
    local lines, counts = {}, { found = 0, bought = 0, missed = 0, noanswer = 0, posted = 0 }
    for _, e in ipairs(Sniper.Log()) do
        counts[e.what] = (counts[e.what] or 0) + 1
        local w = WHAT[e.what] or { e.what or "?", "textDim" }
        lines[#lines + 1] = string.format("%s%-4s|r %s%-9s|r %s%s%s%s",
            A.ccRole("textDim"), ago(e.at), A.ccRole(w[2]), w[1], (e.qty or 1) > 1 and (e.qty .. " ") or "", e.name or "?",
            e.unit and (A.ccRole("textDim") .. "  " .. A.MoneyPlain(e.unit) .. " ea|r") or "",
            e.why and (A.ccRole("textFaint") .. "  - " .. e.why .. "|r") or "")
    end
    return lines, counts
end

function View.ShowLog()
    if not logWin then
        local f = W:Window({
            name = "ForeverForgeSniperLog", width = LOG_W, height = LOG_H, strata = "DIALOG",
            title = A.BLIZZ and "Sniper log" or "SNIPER LOG",
            getPos = function() return A.CharDB().sniperLogPos end,
            setPos = function(pos) A.CharDB().sniperLogPos = pos and { x = pos.x, y = pos.y } or nil end,
            posFormat = "center", escClose = true,
        })
        local top = f:ContentTop() + 4
        local head = M:Label(f, "", "body", 11, M.color.textDim)
        head:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -top)
        head:SetPoint("RIGHT", f, "RIGHT", -100, 0)
        head:SetJustifyH("LEFT")
        f.head = head
        local clear = W:Button(f, "CLEAR", "ghost", 70, 22)
        clear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -(top - 4))
        clear:SetScript("OnClick", function() Sniper.ClearLog() end)
        local body = M:Label(f, "", "mono", 11, M.color.text)
        body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -10)
        body:SetPoint("RIGHT", f, "RIGHT", -14, 0)
        -- Down to the window's bottom, and line breaks honored: with no
        -- bottom and wrapping off, only the newest line showed
        -- (user_cocnxqzxe1pnd9gv 11-14: "only ever shows my latest").
        body:SetPoint("BOTTOM", f, "BOTTOM", 0, 14)
        body:SetJustifyH("LEFT")
        body:SetJustifyV("TOP")
        body:SetWordWrap(true)
        if body.SetNonSpaceWrap then body:SetNonSpaceWrap(false) end
        f.body = body
        f.rows = math.floor((LOG_H - top - 50) / LOG_ROW)
        -- The wheel scrolls the log (Equinox 11-17: "+185 older" was out of
        -- reach). While GO runs the wheel buys instead, as everywhere.
        f.offset = 0
        f:EnableMouseWheel(true)
        f:SetScript("OnMouseWheel", function(_, delta)
            local total = #(Sniper.Log() or {})
            local most = math.max(0, total - f.rows)
            f.offset = math.max(0, math.min(most, (f.offset or 0) - delta * 3))
            View.ShowLog()
        end)
        logWin = f
        A:On("SNIPER_LOG", function() if logWin:IsShown() then View.ShowLog() end end)
    end
    local lines, c = logText()
    logWin.head:SetText(string.format("%d found  \194\183  %s%d bought|r  \194\183  %s%d missed|r  \194\183  %d no answer%s   (newest first)",
        c.found, A.ccRole("green"), c.bought, A.ccRole("danger"), c.missed, c.noanswer,
        c.posted > 0 and ("  \194\183  " .. c.posted .. " posted") or ""))
    local shown = {}
    local rows = logWin.rows
    local offset = math.max(0, math.min(logWin.offset or 0, math.max(0, #lines - rows)))
    logWin.offset = offset
    for i = offset + 1, math.min(#lines, offset + rows) do shown[#shown + 1] = lines[i] end
    if #lines == 0 then shown[1] = "Nothing yet - press GO and it fills in." end
    if #lines > rows then
        local older = #lines - offset - rows
        shown[#shown + 1] = A.ccRole("textFaint") .. string.format("lines %d-%d of %d", offset + 1, math.min(#lines, offset + rows), #lines)
            .. (older > 0 and ("  \194\183  +" .. older .. " older") or "")
            .. "  \194\183  mouse wheel to scroll" .. (Sniper.running and not Sniper.WatchOnly() and " (STOP first)" or "") .. "|r"
    end
    logWin.body:SetText(table.concat(shown, "\n"))
    logWin:Show()
end
View.LogText = logText   -- (tests)

local function summary(t)
    local dim = A.ccRole("textDim")
    -- SELL: "at 12c or more, all you carry".
    if t.sell then
        local n = tonumber(t.sellQty)
        return dim .. "at |r" .. A.Money(t.minPrice or 0) .. dim .. " or more, "
            .. ((n and n > 0) and (n .. " max") or "all you carry") .. "|r"
    end
    local cap = (t.spendCap and t.spendCap > 0) and A.Money(t.spendCap) or "your money"
    local m = priceMode(t)
    local least = profitText(t)
    local price = (m == "market")
        and (A.ccRole("text") .. "under " .. (t.marketPct or Sniper.MARKET_PCT) .. "% of its usual price|r"
            .. dim .. (least and (", " .. least .. "+ a buy") or "") .. "|r")
        or (m == "next")
        and (A.ccRole("text") .. "under " .. (t.nextPct or Sniper.NEXT_PCT) .. "% of the next price|r"
            .. dim .. (least and (", " .. least .. "+ a buy") or "") .. "|r")
        or (m == "vendor" or m == "de")
        and (A.ccRole("text") .. (m == "de" and ("under DE value (" .. rollOf(t).short
            .. ((t.deSafe == "two" and ", 2 unverified") or (t.deSafe == "any" and ", any item") or ", verified") .. ")")
            or "under vendor")
            .. "|r" .. dim .. (least and (", " .. least .. "+ a buy") or "") .. "|r")
        or (A.Money(t.maxPrice or 0) .. dim .. (m == "alts" and " each, for an alt|r" or " each|r"))
    -- "(alts count)" only when it will: one item, named in full.
    local counted = Sniper.CountsAlts and Sniper.CountsAlts(t)
        and Sniper.TargetItemID and Sniper.TargetItemID(t) ~= nil
    -- COUNT DOWN (Wohee 11-23): "57 left, counts down"; used up: "0 left".
    local down = t.countDown and not (Sniper.CountsAlts and Sniper.CountsAlts(t)) and tonumber(t.maxQty) ~= nil
    return price .. dim .. ", up to |r" .. cap
        .. ((t.maxQty and t.maxQty > 0) and (dim .. ", " .. t.maxQty .. (down and " left, counts down" or " max")
            .. (counted and " (alts count)" or "") .. "|r")
            or down and (dim .. ", 0 left, counts down|r") or "")
        .. ((t.leave and t.leave > 0) and (dim .. ", leaves " .. t.leave .. "|r") or "")
        .. ((t.minQty and t.minQty > 1) and (dim .. ", " .. t.minQty .. "+ a buy|r") or "")
        .. ((t.maxStack and t.maxStack >= 1) and (dim .. ", " .. t.maxStack .. " at most a buy|r") or "")
        .. ((t.minSells and Sniper.UsesSells and Sniper.UsesSells(t)) and (dim .. ", sells " .. t.minSells .. "%+|r") or "")
end

--- Everything that makes a target what it is, as one string: two targets
--- with the same key buy the same things the same way (on/off aside).
local KEY_FIELDS = { "search", "exact", "catPath", "minLevel", "maxLevel", "underVendor", "underDE", "underMarket", "marketPct", "underNext", "nextPct", "deRoll", "deSafe",
    "maxPrice", "minProfit", "minPct", "spendCap", "maxQty", "leave", "minQty", "maxStack", "minSells", "forAlts", "countAlts",
    "countDown", "sell", "minPrice", "sellQty" }
local function targetKey(t)
    local parts = {}
    for _, k in ipairs(KEY_FIELDS) do
        local val = t[k]
        if k == "search" and type(val) == "string" then val = val:lower() end
        if val == false or val == "" or val == 0 then val = nil end
        parts[#parts + 1] = tostring(val)
    end
    local q = {}
    for f in pairs(t.qualities or {}) do q[#q + 1] = f end
    table.sort(q)
    parts[#parts + 1] = table.concat(q, ",")
    return table.concat(parts, "|")
end

-- For the saved-searches drawer (UI/SniperSaved.lua).
-- ModeText: the live board's item tooltip names a tile's mode with it.
A.SniperUI = { MAX_TARGETS = MAX_TARGETS, Summary = summary, Key = targetKey, ShowLog = View.ShowLog, ModeText = modeText }

local function build(parent)
    local v = setmetatable({ parent = parent }, { __index = View })
    draft = newDraft()

    local function caption(text, anchor)
        local l = Kit.Caption(parent, text, 9)
        l:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 2, 4)
        return l
    end

    ---------------------------------------------------------- Editor, line 1

    local search = W:SearchBox(parent, { placeholder = "Item name (optional)",
        onChange = function(t)
            draft.search = t
            if v.stock then v:ShowStock() end
        end })
    search:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -16)
    -- Blizzard's search box is drawn 24 px tall.
    search:SetSize(280, A.BLIZZ and 24 or 30)
    caption("SEARCH", search)
    v.search = search
    -- Walord 11-14: say which kind of search is faster, let people pick.
    W.AttachTooltip(search, "Search",
        "A full item name with Exact ticked is the fastest: several exact items are checked in one look.\n"
        .. "A word (\"linen\") finds every item that has it - Linen Cloth, Bolt of Linen Cloth, Linen Bag - "
        .. "but needs a search of its own each round, so the sniper goes round slower.\n"
        .. "Empty: everything in the category you pick.")

    local exact = W:Toggle(parent, function(on)
        draft.exact = on
        -- Count alts needs Exact: its note follows.
        if v.countAlts then v:ShowStock() end
    end)
    exact:SetPoint("LEFT", search, "RIGHT", 10, 0)
    local exactLabel = M:Label(parent, "Exact", "body", 13, M.color.text)
    exactLabel:SetPoint("LEFT", exact, "RIGHT", 4, 0)
    -- The word clicks the box too.
    local exactHit = F.NewFrame("Button", nil, parent)
    exactHit:SetPoint("TOPLEFT", exactLabel, "TOPLEFT", -4, 4)
    exactHit:SetPoint("BOTTOMRIGHT", exactLabel, "BOTTOMRIGHT", 2, -4)
    exactHit:SetScript("OnClick", function() exact:SetChecked(not exact.checked) end)
    -- The tooltip's hover lights the box from the word too.
    exactHit.fgHover = exact.fgHover
    for _, f in ipairs({ exact, exactHit }) do
        W.AttachTooltip(f, "Exact name",
            "Only the item with exactly this name: \"Linen Cloth\" but not \"Bolt of Linen Cloth\".\n"
            .. "Faster: exact items are checked several at a time in one look. Untick it to catch every item with the word in its name (slower).")
    end
    v.exact = exact

    local cat
    cat = W:Dropdown(parent, {
        width = 200, height = 30, listWidth = 260, maxRows = 16,
        items = function()
            local items = {
                { key = "", name = "Whole auction house", selected = draft.catPath == nil },
                { key = Sniper.GEAR, name = "Armor + Weapons", selected = draft.catPath == Sniper.GEAR },
            }
            for i, c in ipairs(_G.AuctionCategories or {}) do
                items[#items + 1] = { key = tostring(i), name = c.name, selected = draft.catPath == tostring(i) }
                for j, sub in ipairs(c.subCategories or {}) do
                    local path = i .. "." .. j
                    items[#items + 1] = { key = path, name = "     " .. sub.name, textColor = M.color.textMuted,
                        selected = draft.catPath == path }
                end
            end
            return items
        end,
        onSelect = function(item)
            draft.catPath = item.key ~= "" and item.key or nil
            -- Upgrades for my alts looks at armor and weapons only.
            if draft.forAlts and Sniper.IsGearPath and not Sniper.IsGearPath(draft.catPath) then
                draft.catPath = Sniper.GEAR
            end
            cat:SetSelected(Sniper.CategoryName(draft.catPath))
        end,
    })
    cat:SetPoint("LEFT", exactLabel, "RIGHT", 14, 0)
    v.catCaption = caption("CATEGORY", cat)
    v.cat = cat

    -- SELL (Parzival 11-14 / Walord): the item comes from your bags - in
    -- the category's place (a SELL target has none) - or is dropped on the
    -- search box, or typed there.
    local function bagItems()
        local seen, out = {}, {}
        local numSlots = F.API.GetContainerNumSlots
        for bag = 0, (NUM_BAG_SLOTS or 4) do
            for slot = 1, (numSlots and numSlots(bag) or 0) do
                local info = F.API.GetContainerItemInfo(bag, slot)
                local id = info and info.itemID
                if id and not info.isBound then
                    if not seen[id] then
                        seen[id] = { itemID = id, name = itemName(id), count = 0 }
                        out[#out + 1] = seen[id]
                    end
                    seen[id].count = seen[id].count + (info.stackCount or 1)
                end
            end
        end
        local named = {}
        for _, e in ipairs(out) do if e.name then named[#named + 1] = e end end
        table.sort(named, function(a, b) return a.name < b.name end)
        return named
    end
    View.BagItems = bagItems   -- (tests)
    local fromBags
    fromBags = W:Dropdown(parent, {
        width = 200, height = 30, listWidth = 300, maxRows = 16,
        items = function()
            local items = {}
            for _, e in ipairs(bagItems()) do
                items[#items + 1] = { key = e.itemID, name = e.name, meta = "x" .. e.count,
                    selected = draft.search == e.name }
            end
            if #items == 0 then
                items[1] = { key = "-", name = "Nothing in your bags to sell", selectable = false,
                    textColor = M.color.textMuted }
            end
            return items
        end,
        onSelect = function(item)
            if item.key == "-" then return end
            v:PickItem(item.key, item.name)
            fromBags:SetSelected("FROM BAGS")
        end,
    })
    fromBags:SetPoint("LEFT", exactLabel, "RIGHT", 14, 0)
    fromBags:SetSelected("FROM BAGS")
    v.fromBagsCaption = caption("ITEM TO SELL", fromBags)
    W.AttachTooltip(fromBags, "From your bags",
        "Pick the item to sell from what you carry. Or type its full name in the search box - or drop it there.")
    fromBags:Hide()
    v.fromBagsCaption:Hide()
    v.fromBags = fromBags
    -- An item dropped on the search box names it, with Exact ticked.
    local function dropped()
        local kind, id = nil, nil
        if GetCursorInfo then kind, id = GetCursorInfo() end
        if kind ~= "item" or not id then return end
        if ClearCursor then ClearCursor() end
        local name = itemName(id)
        if name then v:PickItem(id, name) end
    end
    if search.editBox and search.editBox.HookScript then
        search.editBox:HookScript("OnReceiveDrag", dropped)
        search.editBox:HookScript("OnMouseDown", dropped)
    end

    local rarity = Kit.Multi(parent, {
        width = 130,
        text = function()
            local names = {}
            for q = 0, (M.MAX_QUALITY or 5) do
                if draft.qualities[F_POOR + q] then names[#names + 1] = M.qualityNames[q] end
            end
            if #names == 0 then return "Any rarity" end
            if #names <= 2 then return table.concat(names, ", ") end
            return #names .. " rarities"
        end,
        items = function()
            local out = {}
            for q = 0, (M.MAX_QUALITY or 5) do
                out[#out + 1] = { key = F_POOR + q, name = M.qualityNames[q], color = M.quality[q],
                    checked = draft.qualities[F_POOR + q] and true or false }
            end
            return out
        end,
        onToggle = function(f, on) draft.qualities[f] = on or nil end,
        actions = {
            { "ALL", function() for q = 0, (M.MAX_QUALITY or 5) do draft.qualities[F_POOR + q] = true end end },
            { "NONE", function() wipe(draft.qualities) end },
        },
    })
    rarity:SetPoint("LEFT", cat, "RIGHT", 10, 0)
    v.rarityCaption = caption("RARITY", rarity)
    v.rarity = rarity

    local minL = Kit.Input(parent, { width = 42, numeric = true, maxLetters = 3, justify = "CENTER",
        onChange = function(t) draft.minLevel = tonumber(t) end })
    minL:SetPoint("LEFT", rarity, "RIGHT", 12, 0)
    v.levelCaption = caption("LEVEL", minL)
    local dash = M:Label(parent, "-", "body", 13, M.color.textDim)
    dash:SetPoint("LEFT", minL, "RIGHT", 4, 0)
    local maxL = Kit.Input(parent, { width = 42, numeric = true, maxLetters = 3, justify = "CENTER",
        onChange = function(t) draft.maxLevel = tonumber(t) end })
    maxL:SetPoint("LEFT", dash, "RIGHT", 4, 0)
    minL.nextBox = maxL
    v.minL, v.maxL, v.dash = minL, maxL, dash

    -- Ready-made targets in one menu: each fills in every box below. It
    -- sits at the end of line 1, where you start (Walord 10-11 layout).
    local row1 = F.NewFrame("Frame", nil, parent)
    row1:SetHeight(1)
    row1:SetPoint("LEFT", search, "LEFT", 0, 0)
    row1:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    local presetMenu
    presetMenu = W:Dropdown(parent, {
        width = 130, height = 28, listWidth = 340,
        items = function()
            local items = {}
            for i, p in ipairs(presets()) do
                items[#items + 1] = { key = i, name = p[1], desc = p[2] }
            end
            return items
        end,
        onSelect = function(item)
            local p = presets()[item.key]
            if p then v:Load(p[3]()) end
            presetMenu:SetSelected("PRESETS")
        end,
    })
    presetMenu:SetPoint("RIGHT", row1, "RIGHT", 0, 0)
    presetMenu:SetSelected("PRESETS")
    W.AttachTooltip(presetMenu, "Presets",
        "Ready-made targets: Linen Cloth, greens to disenchant, or anything under vendor price. Fills in every box; ADD TARGET when it looks right.")

    ---------------------------------------------------------- Editor, line 2

    -- How it's priced, in the order you decide it (Walord 10-11): BUY
    -- first - it says what the boxes after it mean - then the price boxes,
    -- then a sentence reading the target back.
    --
    -- How a target's price is set: a fixed max price, under what a vendor
    -- pays, or under what it disenchants into - at the roll you pick (Low,
    -- Average or High, each explained in the menu). Was an "Under vendor"
    -- checkbox; the disenchant modes are holyjezus's idea (10-04).
    local function setMode(mode, roll)
        local was = Sniper.ByValue(draft)
        local wasSell = draft.sell and true or false
        -- SELL (Parzival 11-14): one item, by its exact name.
        draft.sell = (mode == "sell") or nil
        if draft.sell then
            draft.exact = true
            v.exact:SetChecked(true, true)
        end
        draft.underVendor = (mode == "vendor") or nil
        draft.underDE = (mode == "de") or nil
        draft.deRoll = (mode == "de") and roll or nil
        draft.underMarket = (mode == "market") or nil
        draft.marketPct = (mode == "market") and (draft.marketPct or Sniper.MARKET_PCT) or nil
        draft.underNext = (mode == "next") or nil
        draft.nextPct = (mode == "next") and (draft.nextPct or Sniper.NEXT_PCT) or nil
        -- Upgrades for my alts: a fixed price on armor and weapons only,
        -- so a category that isn't gear becomes Armor + Weapons.
        draft.forAlts = (mode == "alts") or nil
        if draft.forAlts and Sniper.IsGearPath and not Sniper.IsGearPath(draft.catPath) then
            draft.catPath = Sniper.GEAR
            v.cat:SetSelected(Sniper.CategoryName(draft.catPath))
        end
        if Sniper.ByValue(draft) ~= was or (draft.sell and true or false) ~= wasSell then
            v.price:SetValue(draft.sell and draft.minPrice or Sniper.ByValue(draft) and draft.minProfit or draft.maxPrice)
        end
        v.mode:SetSelected(modeText(draft))
        v:ShowPriceFields()
        v:ShowPrices()
    end
    local dim = M.color.textFaint
    local mode = W:Dropdown(parent, {
        width = 124, height = 30, listWidth = 380, maxRows = 14,
        items = function()
            local m = priceMode(draft)
            local items = {
                { key = "fixed", name = "Fixed price", meta = "at or under your price", selected = m == "fixed" },
                { key = "vendor", name = "Under vendor", meta = "sell it to a vendor", selected = m == "vendor" },
                { key = "market", name = "Under usual price", meta = "a share of what it usually goes for",
                    selected = m == "market" },
                { key = "next", name = "Under the next price", meta = "mistakes: far under the next one up",
                    selected = m == "next" },
                -- Parzival 11-14 / Walord: post instead of buying.
                { key = "sell", name = "Sell", meta = "sell when the price is at least ...", selected = m == "sell" },
                { key = "-", name = "Under disenchant value - pick the roll:", selectable = false,
                    textColor = M.color.textMuted },
            }
            for _, r in ipairs(Sniper.DE_ROLLS) do
                items[#items + 1] = { key = "de:" .. r.key, name = "DE: " .. r.name,
                    selected = m == "de" and (draft.deRoll or "low") == r.key }
                items[#items + 1] = { key = "-", name = "      " .. r.line, selectable = false, textColor = dim }
            end
            -- Gear for your other characters (ForeverForge 2.0 core).
            if Sniper.AltsReady then
                local ready, why = Sniper.AltsReady()
                if ready then
                    items[#items + 1] = { key = "alts", name = "Upgrades for my alts", meta = "gear an alt can use",
                        selected = m == "alts" }
                else
                    items[#items + 1] = { key = "-", name = "Upgrades for my alts", selectable = false,
                        textColor = M.color.textMuted,
                        meta = why == "off" and "alt features are off" or "needs ForeverForge 2.0" }
                end
            end
            return items
        end,
        onSelect = function(item)
            if item.key == "fixed" or item.key == "vendor" or item.key == "alts" or item.key == "market" or item.key == "next"
                or item.key == "sell" then setMode(item.key)
            elseif type(item.key) == "string" and item.key:find("^de:") then setMode("de", item.key:sub(4)) end
        end,
    })
    mode:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -26)
    caption("BUY", mode)
    W.AttachTooltip(mode, "How the price is set",
        "Fixed price: buys at or under the price you type.\n\nUnder vendor: buys anything listed for less than a vendor pays for it - what you were really paid once you've sold one.\n\nUnder usual price: buys anything listed for less than the share you set (50% to start) of what it usually goes for - the middle of its prices from your full scans over the last two weeks. Items need at least two days of full scans first, so it finds more the longer you scan.\n\nUnder disenchant value: buys armor and weapons listed for less than they disenchant into, priced from your scans - items whose materials you haven't scanned are skipped, and so are items that can't be disenchanted. Pick the roll it's judged by:\n  Low - the worst result: every buy pays off.\n  Average - over many: some buys lose a little.\n  High - the lucky result: most buys make less.\n\nUnder vendor and under disenchant value can ask for a least profit: in gold, as a percent of the price, both, or neither.\n\nPick a category to look further down its list.\n\nUpgrades for my alts: buys armor and weapons at or under your max price when they're an upgrade for one of your other characters (included, this faction), within that character's level window. Each buy is noted for that character (ForeverForge Bags sets it aside, ready to mail); one of each kind per character until their gear is next read. Your characters are set up under Core \194\187 Your characters.\n\nSell: posts one item you carry when the cheapest other seller asks at least the lowest price you'll take - your Posting undercut under them, never under your price. Spin the wheel to post, just like buying (buys go first). Name the item, drop it on the search box, or pick it FROM BAGS.")
    v.mode = mode

    -- The captions read the price back ("MAX PRICE EACH  4s"), so a typo
    -- like 34s shows before it buys anything. Under vendor / DE value the
    -- same boxes are the least profit a purchase must make.
    local price = Kit.Money(parent, { compact = true, onChange = function()
        if draft.sell then draft.minPrice = v.price:GetValue()
        elseif Sniper.ByValue(draft) then draft.minProfit = v.price:GetValue() else draft.maxPrice = v.price:GetValue() end
        v:ShowPrices()
    end })
    price:SetPoint("LEFT", mode, "RIGHT", 18, 0)
    v.priceCaption = caption("MAX PRICE EACH", price)
    v.price = price
    W.AttachTooltip(price.boxes[1], "Price",
        "Fixed price: the most you'll pay for one.\n\nUnder vendor / DE value: the least a purchase must make, in gold - 40 Linen Cloth at 3c under vendor is 1s 20c. Fill this, MIN PROFIT %, both or neither.")

    -- Least profit as a percent of what the buy costs (PlutoYork 10-11):
    -- 1s on a 3s item is a fine flip, 1s on a 5g item isn't worth the
    -- vendor run. Gold, percent, both or neither - a buy must meet every
    -- one filled in. Only under vendor / DE value.
    local pct = Kit.Input(parent, { width = 56, height = 24, numeric = true, maxLetters = 4, justify = "RIGHT",
        onChange = function(t)
            draft.minPct = tonumber(t)
            v:ShowPrices()
        end })
    pct:SetPoint("LEFT", price, "RIGHT", 18, 0)
    local pctSign = M:Label(parent, "%", "body", 13, M.color.text)
    pctSign:SetPoint("LEFT", pct, "RIGHT", 4, 0)
    v.pctCaption = caption("MIN PROFIT %", pct)
    W.AttachTooltip(pct, "Min profit %",
        "The least a purchase must make, as a share of what it costs: at 20%, 1s on a 3s item passes, 1s on a 5g item is skipped. Works best for pricier items; MIN PROFIT PER BUY works best for cheap ones.\n\nFill one, both or neither - a buy must meet every one you fill. Both blank: anything under the value, even by 1c.")
    v.pct, v.pctSign = pct, pctSign

    -- What the target will do, in words, as you fill it in.
    local hint = M:Label(parent, "", "body", 11, M.color.textDim)
    hint:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    hint:SetJustifyH("LEFT")
    hint:SetWordWrap(false)
    v.hint = hint

    ---------------------------------------------------------- Editor, line 3

    -- When to stop, then add it.
    local spend = Kit.Money(parent, { compact = true, onChange = function()
        draft.spendCap = v.spend:GetValue()
        v:ShowPrices()
    end })
    spend:SetPoint("TOPLEFT", mode, "BOTTOMLEFT", 0, -26)
    v.spendCaption = caption("SPEND UP TO", spend)
    W.AttachTooltip(spend.boxes[1], "Spend up to",
        "The sniper stops once this target has spent this much. Blank: until your money runs out.")
    v.spend = spend

    local qty = Kit.Input(parent, { width = 64, height = 24, numeric = true, maxLetters = 5, justify = "RIGHT",
        placeholder = "any", onChange = function(t)
            draft.maxQty = tonumber(t)
            v:ShowStock()
        end })
    qty:SetPoint("LEFT", spend, "RIGHT", 18, 0)
    v.qtyCaption = caption("HOW MANY", qty)
    W.AttachTooltip(qty, "How many", "The sniper stops once this target has bought this many. Blank: no limit.\n\nCount alts (fixed price): what your other characters already hold counts too - buy up to 200 with 60 on your alts, and it buys 140.")
    v.qty = qty

    local leave = Kit.Input(parent, { width = 44, height = 24, numeric = true, maxLetters = 4, justify = "RIGHT",
        placeholder = "0", onChange = function(t) draft.leave = tonumber(t) end })
    leave:SetPoint("LEFT", qty, "RIGHT", 12, 0)
    v.leaveCaption = caption("LEAVE", leave)
    W.AttachTooltip(leave, "Leave some up",
        "Don't buy every cheap one: this many of the priciest items under your limit stay on the auction house, so it keeps showing a low price and others keep listing there - the sniper buys the extras. Blank or 0: buy them all.")
    v.leave = leave

    -- MIN STACK (Bruno 11-11): skip the small ones and go straight for the
    -- big stacks - each buy is a notch and a race, so a few big ones win
    -- more than many small ones.
    local minQty = Kit.Input(parent, { width = 44, height = 24, numeric = true, maxLetters = 4, justify = "RIGHT",
        placeholder = "1", onChange = function(t) draft.minQty = tonumber(t) end })
    minQty:SetPoint("LEFT", leave, "RIGHT", 12, 0)
    v.minQtyCaption = caption("MIN STACK", minQty)
    W.AttachTooltip(minQty, "Smallest buy",
        "Only buys when at least this many come in one purchase: a stack of gear or bags this big, or - for cloth, ore and other stackables - this many under your price. Smaller ones are left for others. Blank or 1: any.\n\nNear the end of HOW MANY it takes what's left, so a target can always finish.")
    v.minQty = minQty

    -- MAX STACK (zen__zo 11-25): the most one purchase brings. Unlike HOW
    -- MANY the target keeps going - big stacks posted back to back are
    -- bought this many at a time instead of the sniper stopping.
    local maxStack = Kit.Input(parent, { width = 44, height = 24, numeric = true, maxLetters = 4, justify = "RIGHT",
        placeholder = "any", onChange = function(t)
            local n = tonumber(t)
            draft.maxStack = (n and n >= 1) and n or nil
        end })
    maxStack:SetPoint("LEFT", minQty, "RIGHT", 12, 0)
    v.maxStackCaption = caption("MAX STACK", maxStack)
    W.AttachTooltip(maxStack, "Biggest buy",
        "The most one purchase brings: cloth, ore and other stackables are bought this many at a time - spin again for more - and a stack of gear or bags bigger than this is left. Unlike HOW MANY, the target keeps going. Blank: any.")
    v.maxStack = maxStack

    -- SELLS (Walord 11-12): only items that sell - the share of the cheap
    -- ones that sell in a day, from your full scans (Sniper.SellsOK).
    local sells = Kit.Input(parent, { width = 40, height = 24, numeric = true, maxLetters = 3, justify = "RIGHT",
        placeholder = "any", onChange = function(t)
            local n = tonumber(t)
            draft.minSells = (n and n >= 1 and n <= 100) and n or nil
        end })
    sells:SetPoint("LEFT", maxStack, "RIGHT", 12, 0)
    local sellsSign = M:Label(parent, "%", "body", 13, M.color.text)
    sellsSign:SetPoint("LEFT", sells, "RIGHT", 3, 0)
    v.sellsCaption = caption("SELLS", sells)
    W.AttachTooltip(sells, "Only what sells",
        "Only buys items that sell: at 30, an item is bought only when at least 30% of its cheap listings sell in a day.\n\n"
        .. "How it's told: between two of your full scans, how much of the item's cheap end (listed at or under its going rate) is gone - between scans a few hours apart that's mostly bought. Kept for two weeks. It also buys at most about 2 days of sales, less what you and your alts already hold - no more stacks coming back in the mail. An item whose sales aren't known yet gets a test of 2 (ever), so your own sales can start telling.\n\n"
        .. "Fixed price and under usual price only - for buying to sell again. Blank: any. Hold the tooltip detail key over an item to see its rate.")
    v.sells, v.sellsSign = sells, sellsSign

    local row3 = F.NewFrame("Frame", nil, parent)
    row3:SetHeight(1)
    row3:SetPoint("LEFT", spend, "LEFT", 0, 0)
    row3:SetPoint("RIGHT", parent, "RIGHT", 0, 0)

    local clear = W:Button(parent, "CLEAR", "ghost", 70, 28)
    clear:SetPoint("RIGHT", row3, "RIGHT", 0, 0)
    clear:SetScript("OnClick", function() v:Load(newDraft()) end)
    W.AttachTooltip(clear, "Clear", "Empties every box to start a new target. A target being edited stays as it was.")

    local add = W:Button(parent, "ADD TARGET", "primary", 120, 28)
    add:SetPoint("RIGHT", clear, "LEFT", -8, 0)
    add:SetScript("OnClick", function() v:Commit() end)
    v.add = add

    -- "Count what my alts already have" (AH-12): HOW MANY takes away what
    -- your other characters hold, counted once at GO. Fixed price only,
    -- with alt features on; the note beside it reads the count back.
    local countAlts = W:Toggle(parent, function(on)
        draft.countAlts = on or nil
        -- Count alts and COUNT DOWN read HOW MANY two ways: one at a time.
        if on and draft.countDown and v.countDown then v.countDown:SetChecked(false) end
        v:ShowStock()
    end)
    countAlts:SetPoint("LEFT", sellsSign, "RIGHT", 16, 0)
    local countLabel = M:Label(parent, "Count alts", "body", 13, M.color.text)
    countLabel:SetPoint("LEFT", countAlts, "RIGHT", 4, 0)
    local countHit = F.NewFrame("Button", nil, parent)
    countHit:SetPoint("TOPLEFT", countLabel, "TOPLEFT", -4, 4)
    countHit:SetPoint("BOTTOMRIGHT", countLabel, "BOTTOMRIGHT", 2, -4)
    countHit:SetScript("OnClick", function() countAlts:SetChecked(not countAlts.checked) end)
    countHit.fgHover = countAlts.fgHover
    for _, f in ipairs({ countAlts, countHit }) do
        W.AttachTooltip(f, "Count what my alts already have",
            "HOW MANY counts what you and your other characters already have - bags, bank, keyring, worn (as last read), and your mail: what was in your mailbox at your last visit plus what the sniper bought since (purchases come by mail). Buy up to 200 with 60 already about, and it buys 140; stop and press GO again and it still stops at 200. Counted when you press GO.\n\nThe search must be the item's full name, with Exact ticked. Fixed price only.")
    end
    local stock = M:Label(parent, "", "body", 11, M.color.textDim)
    stock:SetPoint("LEFT", countLabel, "RIGHT", 10, 0)
    stock:SetPoint("RIGHT", add, "LEFT", -10, 0)
    stock:SetJustifyH("LEFT")
    stock:SetWordWrap(false)
    v.countAlts, v.countLabel, v.countHit, v.stock = countAlts, countLabel, countHit, stock

    -- DE SAFETY (Walord 10-17): under disenchant value, only items whose
    -- disenchant table is verified unless you choose otherwise - a little
    -- less found, never 20 buys that disenchant into less than we thought.
    -- In Count alts' place (that one is fixed price only).
    local function safeOf(t)
        for _, sf in ipairs(Sniper.DE_SAFE) do if sf.key == (t.deSafe or "verified") then return sf end end
        return Sniper.DE_SAFE[1]
    end
    local deSafe = W:Dropdown(parent, {
        width = 150, height = 28, listWidth = 420, maxRows = 8,
        items = function()
            local cur = draft.deSafe or "verified"
            local items = {}
            for _, sf in ipairs(Sniper.DE_SAFE) do
                items[#items + 1] = { key = sf.key, name = sf.name, selected = cur == sf.key }
                items[#items + 1] = { key = "-", name = "      " .. sf.line, selectable = false,
                    textColor = M.color.textFaint }
            end
            return items
        end,
        onSelect = function(item)
            if item.key == "-" then return end
            draft.deSafe = (item.key ~= "verified") and item.key or nil
            v.deSafe:SetSelected(safeOf(draft).short)
            v:ShowPrices()
        end,
    })
    deSafe:SetPoint("LEFT", maxStack, "RIGHT", 16, 0)
    v.deSafeCaption = caption("DE SAFETY", deSafe)
    W.AttachTooltip(deSafe, "Disenchant safety",
        "How sure the sniper must be of what an item disenchants into before it buys.\n\n"
        .. "Verified only (the default, safest): only items whose disenchant table is verified - two of your disenchants agreed with it, or Classic's recorded disenchants match it. It finds a little less, but never buys a pile of items that disenchant into less than we thought.\n\n"
        .. "Up to 2 unverified: also buys up to 2 of each unverified item, so your own disenchants can verify it - it takes 2 disenchants. Low risk, but those 2 may be worth less than the addon assumes.\n\n"
        .. "Any item (risky): trusts the predicted table for everything. The most finds, but an item that doesn't follow the usual disenchant rules can be bought many times at a loss.")
    v.deSafe, v.safeOf = deSafe, safeOf

    -- Under usual price: the share of the usual price it pays at most
    -- (Wrest 10-20). In DE SAFETY's place (that one is disenchant only).
    local mpct = Kit.Input(parent, { width = 56, height = 24, numeric = true, maxLetters = 2, justify = "RIGHT",
        onChange = function(t)
            local n = tonumber(t)
            if draft.underNext then
                draft.nextPct = (n and n >= 1 and n <= 99) and n or Sniper.NEXT_PCT
                v.mode:SetSelected(modeText(draft))
                v:ShowPrices()
                return
            end
            if not draft.underMarket then return end
            draft.marketPct = (n and n >= 1 and n <= 99) and n or Sniper.MARKET_PCT
            v.mode:SetSelected(modeText(draft))
            v:ShowPrices()
        end })
    mpct:SetPoint("LEFT", sellsSign, "RIGHT", 16, 0)
    local mpctSign = M:Label(parent, "% of usual", "body", 13, M.color.text)
    mpctSign:SetPoint("LEFT", mpct, "RIGHT", 4, 0)
    v.mpctCaption = caption("PAY AT MOST", mpct)
    W.AttachTooltip(mpct, "Pay at most", function()
        if draft and draft.underNext then
            return "Under the next price: buys a listing at or under this share of the next price up - at 50, with cloth at 10s a stack, one listed at 5s or less (a missing zero, a slip of the mouse). 1 to 99.\n\nThe next price is the cheapest listing above the limit; with nothing above it, nothing is bought - there's nothing to call a mistake. Never more than reselling would bring after the 5% cut and the deposit."
        end
        return "The most it pays, as a share of the item's usual price: at 50, an item that usually goes for 10s is bought at 5s or less. 1 to 99.\n\nThe usual price is the middle of its going rates from your full scans over the last two weeks; an item needs two days of scans before it's bought."
    end)
    v.mpct, v.mpctSign = mpct, mpctSign

    -- COUNT DOWN (Wohee 11-23): each purchase comes off HOW MANY, saved -
    -- stop and GO again and it carries on where it left off. Buying
    -- targets only; placed after whatever ends line 3 (View:PlaceCountDown).
    local countDown = W:Toggle(parent, function(on)
        draft.countDown = on or nil
        if on and draft.countAlts then v.countAlts:SetChecked(false) end
    end)
    countDown:SetPoint("LEFT", maxStack, "RIGHT", 16, 0)
    local countDownLabel = M:Label(parent, "Count down", "body", 13, M.color.text)
    countDownLabel:SetPoint("LEFT", countDown, "RIGHT", 4, 0)
    local countDownHit = F.NewFrame("Button", nil, parent)
    countDownHit:SetPoint("TOPLEFT", countDownLabel, "TOPLEFT", -4, 4)
    countDownHit:SetPoint("BOTTOMRIGHT", countDownLabel, "BOTTOMRIGHT", 2, -4)
    countDownHit:SetScript("OnClick", function() countDown:SetChecked(not countDown.checked) end)
    countDownHit.fgHover = countDown.fgHover
    for _, f in ipairs({ countDown, countDownHit }) do
        W.AttachTooltip(f, "Count down",
            "Each purchase takes its quantity off HOW MANY, saved - stop and GO again later and it carries on where it left off. Off: HOW MANY starts again at each GO.\n\n"
            .. "At 0 the target stops and is skipped at GO until you set HOW MANY again. Blank HOW MANY (no limit): nothing to count down. Not with Count alts (that one already counts what you hold).")
    end
    v.countDown, v.countDownLabel, v.countDownHit = countDown, countDownLabel, countDownHit

    -- Tab walks the boxes in reading order - search, levels, the price
    -- boxes, the percent, the spend boxes, how many, leave - skipping any
    -- that are hidden, and wraps round; Shift+Tab goes back.
    local chain = { search.editBox, minL.box, maxL.box }
    for _, b in ipairs(price.boxes) do chain[#chain + 1] = b.box end
    chain[#chain + 1] = pct.box
    for _, b in ipairs(spend.boxes) do chain[#chain + 1] = b.box end
    chain[#chain + 1] = qty.box
    chain[#chain + 1] = leave.box
    chain[#chain + 1] = minQty.box
    chain[#chain + 1] = maxStack.box
    chain[#chain + 1] = sells.box
    for i, box in ipairs(chain) do
        box:SetScript("OnTabPressed", function()
            local step = IsShiftKeyDown() and -1 or 1
            local j = i
            for _ = 1, #chain do
                j = j + step
                if j < 1 then j = #chain elseif j > #chain then j = 1 end
                if chain[j]:IsVisible() then chain[j]:SetFocus() return end
            end
        end)
    end
    v.tabChain = chain

    ---------------------------------------------------------- Target list

    local listTitle = Kit.Caption(parent, "TARGETS", 10, M.color.textMuted)
    listTitle:SetPoint("TOPLEFT", spend, "BOTTOMLEFT", 2, -18)

    -- The skip list: items no target ever buys. Edited under Auction »
    -- Sniper; right-click something in BOUGHT THIS RUN to add it.
    local skipB = W:Button(parent, "SKIP LIST", "ghost", 110, 22)
    skipB:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    skipB:SetPoint("BOTTOM", listTitle, "BOTTOM", 0, -4)
    skipB:SetScript("OnClick", function()
        if F.Settings and F.Settings.Show then F.Settings:Show("auction", "sniper") end
    end)
    W.AttachTooltip(skipB, "Skip list", function()
        local n = A.Skip and A.Skip:Count() or 0
        return "Items the sniper never buys, on any target - like the crafted Magic Wands when you're after gear to disenchant. "
            .. (n > 0 and (n .. " on it now. ") or "")
            .. "Type part of a name, or drag an item in, under Auction \194\187 Sniper. Right-click anything in BOUGHT THIS RUN to add it."
    end)
    v.skipB = skipB

    -- Empty the target list in one go - to load other saved searches. Asks
    -- first only when something would be lost (a target not saved).
    local clearAll = W:Button(parent, "CLEAR ALL", "ghost", 96, 22)
    clearAll:SetPoint("RIGHT", skipB, "LEFT", -8, 0)
    clearAll:SetScript("OnClick", function()
        local list = Sniper.State().targets
        if Sniper.running or #list == 0 then return end
        local unsaved = 0
        for _, t in ipairs(list) do
            if not (A.SniperSaved and A.SniperSaved:Has(t)) then unsaved = unsaved + 1 end
        end
        local function clear()
            if Sniper.ForgetDef then
                for _, t in ipairs(Sniper.State().targets) do Sniper.ForgetDef(t) end
            end
            wipe(Sniper.State().targets)
            if draft and draft.editing then draft.editing = nil; v:Load(draft) end
            v:Refresh()
        end
        if unsaved == 0 or not W.Confirm then clear() return end
        W:Confirm(string.format("%d of your targets %s saved - clearing the list loses %s. SAVE on a target keeps a copy.",
            unsaved, unsaved == 1 and "isn't" or "aren't", unsaved == 1 and "it" or "them"),
            clear, nil, { title = "Clear all targets?", yesText = "CLEAR ALL", noText = "CANCEL" })
    end)
    W.AttachTooltip(clearAll, "Clear all targets",
        "Empties the target list. Saved searches stay in the drawer on the window's right edge. Not while the sniper runs.")
    v.clearAll = clearAll

    -- LOG (Sucette 11-13): what the sniper found, bought and missed.
    local logB = W:Button(parent, "LOG", "ghost", 60, 22)
    logB:SetPoint("RIGHT", clearAll, "LEFT", -8, 0)
    logB:SetScript("OnClick", function() View.ShowLog() end)
    W.AttachTooltip(logB, "Sniper log",
        "Everything the sniper found, bought and missed - with the price each and why a buy didn't happen (someone was faster, the price went up, no answer). The last 200, kept across reloads.")
    v.logB = logB

    local listFrame = F.NewFrame("Frame", nil, parent)
    listFrame:SetPoint("TOPLEFT", listTitle, "BOTTOMLEFT", -2, -6)
    listFrame:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    listFrame:SetHeight(ROW_H)
    v.listFrame = listFrame
    v.rows = {}
    v.listTitle = listTitle
    v.listOffset, v.visibleRows = 0, 1
    -- Scrolls only while the sniper is stopped - while it runs the wheel
    -- is for buying (Layout turns it off).
    listFrame:SetScript("OnMouseWheel", function(_, delta)
        v.listOffset = v.listOffset - delta
        v:Layout()
    end)

    local emptyList = M:Label(listFrame, "No targets yet. Build one above (or pick from PRESETS) and ADD TARGET - or click a saved search in the drawer on the right.",
        "body", 12, M.color.textFaint)
    emptyList:SetPoint("TOPLEFT", listFrame, "TOPLEFT", 4, -8)
    v.emptyList = emptyList

    ---------------------------------------------------------- Run panel

    local panel = F.NewFrame("Frame", nil, parent)
    panel:SetPoint("TOPLEFT", listFrame, "BOTTOMLEFT", 0, -10)
    panel:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    M:CreatePanel(panel, "flat")
    v.panel = panel

    local go = W:Button(panel, "GO", "primary", 200, 56)
    go:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -14)
    go:SetScript("OnClick", function()
        if Sniper.running then
            Sniper:Stop()
        else
            local ok, why = Sniper:Start()
            if not ok then
                A.Say(why)
            else
                if Sniper.WatchOnly and Sniper.WatchOnly() then
                    A.Say("watching only - nothing is bought or posted; finds light up on the live board. The mouse wheel scrolls as normal.")
                end
                -- WATCH LIST (Parzival 11-14): looked at too, never bought.
                local nWatch = #(Sniper.watchRuns or {})
                if nWatch > 0 then
                    A.Say(string.format("watching %d item%s on the live board - never bought.", nWatch, nWatch == 1 and "" or "s"))
                end
                for _, r in ipairs(Sniper.run) do
                    local d = r.def
                    local m = priceMode(d)
                    if m == "sell" then
                        local n = tonumber(d.sellQty)
                        A.Say(string.format("selling %s - posting %s when the cheapest other seller asks %s or more, never under it.",
                            d.search or "?", (n and n > 0) and ("up to " .. n) or "all you carry", A.MoneyPlain(d.minPrice or 0)))
                    else
                        local least = A.MoneyPlain(math.max(1, d.minProfit or 0))
                            .. ((d.minPct and d.minPct > 0) and (" and " .. d.minPct .. "% of the price") or "")
                            .. " profit a purchase"
                        local price = m == "vendor"
                            and ("under vendor price, at least " .. least)
                            or m == "de" and ("under disenchant value (" .. rollOf(d).name .. "), at least " .. least)
                            or m == "alts" and ("up to " .. A.MoneyPlain(d.maxPrice) .. " each, when it's an upgrade for one of your "
                                .. #(Sniper.altRows or {}) .. " alts")
                            or ("up to " .. A.MoneyPlain(d.maxPrice) .. " each")
                        -- Count alts: what was counted at GO.
                        local have = (r.have and r.have > 0)
                            and string.format(", %d already on your alts%s - buying up to %d more", r.have,
                                Sniper.AgeNote and Sniper.AgeNote(r.haveAt) or "", d.maxQty - r.have) or ""
                        A.Say(string.format("sniping %s - %s%s%s.", Sniper.Describe(d), price,
                            (d.spendCap and d.spendCap > 0) and (", spending up to " .. A.MoneyPlain(d.spendCap)) or "", have))
                    end
                end
            end
        end
    end)
    W.AttachTooltip(go, "GO / STOP",
        "GO starts looking for your targets; spin the mouse wheel to buy. Until you press STOP (or it finishes), the mouse wheel only buys - chat and other windows won't scroll.")
    v.go = go

    -- WATCH ONLY (Parzival 11-14 / Walord): GO looks as usual but never
    -- buys or posts; finds just light their tiles on the live board, and
    -- the wheel keeps scrolling. Remembered per character.
    local watchOnly = W:Toggle(panel, function(on)
        if Sniper.SetWatchOnly then Sniper.SetWatchOnly(on) end
        v:RefreshStatus()
    end)
    watchOnly:SetPoint("TOPLEFT", go, "BOTTOMLEFT", 2, -8)
    local watchLabel = M:Label(panel, "Watch only", "body", 12, M.color.text)
    watchLabel:SetPoint("LEFT", watchOnly, "RIGHT", 4, 0)
    local watchHit = F.NewFrame("Button", nil, panel)
    watchHit:SetPoint("TOPLEFT", watchLabel, "TOPLEFT", -4, 4)
    watchHit:SetPoint("BOTTOMRIGHT", watchLabel, "BOTTOMRIGHT", 2, -4)
    watchHit:SetScript("OnClick", function() watchOnly:SetChecked(not watchOnly.checked) end)
    watchHit.fgHover = watchOnly.fgHover
    for _, f in ipairs({ watchOnly, watchHit }) do
        W.AttachTooltip(f, "Watch only",
            "GO looks at your targets and watched items as usual, but never buys or posts anything: finds just light up their tiles on the live board (it opens with GO). The mouse wheel keeps scrolling as normal. Untick it to buy again.")
    end
    v.watchOnly, v.watchLabel = watchOnly, watchLabel

    -- The three sounds, picked right here ("None" for silence) - the same
    -- settings as Auction » Sniper, so either place changes both. The row
    -- sits under GO or the status text, whichever reaches lower
    -- (PlaceSounds).
    local soundRow = F.NewFrame("Frame", nil, panel)
    soundRow:SetHeight(24)
    soundRow:SetPoint("TOPLEFT", go, "BOTTOMLEFT", 0, -22)
    soundRow:SetPoint("RIGHT", panel, "RIGHT", -14, 0)
    v.soundRow = soundRow
    v.soundPickers, v.soundCaptions = {}, {}
    local SOUND_ROW = {
        { "found", "SOUND: FOUND", "Plays when the sniper finds something to buy (at most every 1.5 seconds): spin the mouse wheel." },
        { "bought", "BOUGHT", "Plays for every purchase." },
        { "done", "FINISHED", "Plays when the sniper stops by itself: every target has reached its item or money limit." },
    }
    local prevPicker
    for _, sdef in ipairs(SOUND_ROW) do
        local s = Sniper.SOUNDS[sdef[1]]
        local picker = W.SoundPicker and W:SoundPicker(soundRow, {
            width = 190, height = 24, compact = true, none = true, channel = "Master",
            get = function() return A.Get(s.key, s.default) end,
            set = function(name) A.Set(s.key, name) end,
            onChanged = function()
                if F.Settings and F.Settings.RefreshIfShowing then F.Settings:RefreshIfShowing("auction") end
            end,
        })
        if picker then
            if prevPicker then
                picker:SetPoint("LEFT", prevPicker, "RIGHT", 16, 0)
            else
                picker:SetPoint("LEFT", soundRow, "LEFT", 0, 0)
            end
            v.soundCaptions[#v.soundCaptions + 1] = caption(sdef[2], picker)
            W.AttachTooltip(picker.dropdown, sdef[2] == "SOUND: FOUND" and "Found" or (sdef[2]:sub(1, 1) .. sdef[2]:sub(2):lower()),
                sdef[3] .. " None for silence.")
            v.soundPickers[#v.soundPickers + 1] = picker
            prevPicker = picker
        end
    end
    -- KEEP GOLD (Wildclaws 11-23): the sniper's gold floor right here, as
    -- well as in Auction » Sniper - found only by chance, after sniping down
    -- to no gold left for deposits. Typed, not a list (Parzival 11-23); the
    -- same setting, in copper.
    local function keepNow() return math.max(0, math.floor(tonumber(A.Get("sniper.keepGold", 0)) or 0)) end
    local keepBox
    keepBox = Kit.Money(soundRow, { compact = true, onChange = function()
        if keepBox.fgFilling then return end
        A.Set("sniper.keepGold", math.max(0, math.floor(keepBox:GetValue() or 0)))
    end })
    local function keepFill()
        local c = keepNow()
        keepBox.fgFilling = true
        keepBox:SetValue(c > 0 and c or nil)
        keepBox.fgFilling = nil
    end
    if prevPicker then
        keepBox:SetPoint("LEFT", prevPicker, "RIGHT", 16, 0)
    else
        keepBox:SetPoint("LEFT", soundRow, "LEFT", 0, 0)
    end
    v.soundCaptions[#v.soundCaptions + 1] = caption("KEEP GOLD", keepBox)
    keepFill()
    for _, b in ipairs(keepBox.boxes or {}) do
        W.AttachTooltip(b, "Keep this much gold",
            "The sniper never spends below this, so you always have gold left for posting deposits and repairs. It stops buying when the next purchase would take you under it, and says so once. Empty: none. The same setting as Auction 9487 Sniper 9487 Keep this much gold.")
    end
    v.keepBox, v.keepFill = keepBox, keepFill

    -- Changed under Auction » Sniper: show it here too.
    if F.Registry and F.Registry.On then
        F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
            if moduleKey ~= nil and moduleKey ~= "auction" then return end
            local ps = path and tostring(path) or nil
            if ps and not (ps:find("^sniper%.sound") or ps == "sniper.keepGold") then return end
            for _, p in ipairs(v.soundPickers) do p:Refresh() end
            if v.keepBox and not v.keepBox:HasFocus() then v.keepFill() end
        end)
    end


    -- LIVE BOARD (Parzival 11-14 / Walord): what the sniper sees, in a
    -- panel docked under the auction window (UI/LiveBoard.lua).
    local boardB = W:Button(panel, A.BLIZZ and "Live board" or "LIVE BOARD", "ghost", 110, 24)
    boardB:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -14, -14)
    boardB:SetScript("OnClick", function() if A.LiveBoard then A.LiveBoard:Toggle() end end)
    W.AttachTooltip(boardB, "Live board",
        "Opens (or closes) a board under the auction window: every target's item, its lowest price and how many are listed, the change since the last look, how many the wheel would take right now, and how old each reading is. It only shows what the sniper already sees - it never asks the server for more. Click a tile to find its target here.")
    v.boardB = boardB

    -- PASS (JackaMok 11-19): let the find the wheel would buy next go and
    -- move on to the next one. Shown while there's a find to pass on.
    local pass = W:Button(panel, "PASS", "ghost", 70, 24)
    pass:SetPoint("RIGHT", boardB, "LEFT", -8, 0)
    pass:SetScript("OnClick", function() Sniper.PassFind() end)
    W.AttachTooltip(pass, "Pass", function()
        local e = Sniper.CurrentFind and Sniper.CurrentFind()
        local what = e and View.FindWords(e)
        return (what and ("Next up: " .. what .. ".\n\n") or "") .. Sniper.PASS_TIP
    end)
    pass:Hide()
    v.pass = pass

    -- BUY (Yugitoe 11-24, on a controller: the bound key never bought and
    -- there was nothing on screen to click - buying was the wheel or the
    -- key only). One click is one wheel notch: the next find is bought (or,
    -- with no buys left, the next SELL find posted). A real click, so a
    -- controller's on-screen cursor can press it. Shown while a find waits.
    local buyB = W:Button(panel, "BUY", "primary", 70, 24)
    buyB:SetPoint("RIGHT", pass, "LEFT", -6, 0)
    buyB:SetScript("OnClick", function() Sniper:Next() end)
    W.AttachTooltip(buyB, "Buy the next find", function()
        local e = Sniper.CurrentFind and Sniper.CurrentFind()
        local what = e and View.FindWords(e)
        return (what and ("Next up: " .. what .. ".\n\n") or "")
            .. "The same as one notch of the mouse wheel (or the buy key): buys the next find, best deal first. Handy on a controller - point the cursor here and press A."
    end)
    buyB:Hide()
    v.buyB = buyB

    local big = M:Label(panel, "", "display", 20, M.color.text)
    big:SetPoint("TOPLEFT", go, "TOPRIGHT", 20, -2)
    big:SetPoint("RIGHT", buyB, "LEFT", -10, 0)
    big:SetJustifyH("LEFT")
    v.big = big

    -- FIND INFO (Parzival 11-19): the find the wheel buys next, under the
    -- green SPIN - item, price each, how many and the whole price ("qty
    -- checking..." while the search after a look is out), and its target.
    local findLine = M:Label(panel, "", "body", 13, M.color.text)
    findLine:SetPoint("TOPLEFT", big, "BOTTOMLEFT", 0, -6)
    findLine:SetPoint("RIGHT", panel, "RIGHT", -14, 0)
    findLine:SetJustifyH("LEFT")
    findLine:SetWordWrap(false)
    findLine:Hide()
    v.findLine = findLine

    local line2 = M:Label(panel, "", "body", 13, M.color.text)
    line2:SetPoint("TOPLEFT", big, "BOTTOMLEFT", 0, -8)
    line2:SetPoint("RIGHT", panel, "RIGHT", -14, 0)
    line2:SetJustifyH("LEFT")
    v.line2 = line2

    local line3 = M:Label(panel, "", "mono", 11, M.color.textDim)
    line3:SetPoint("TOPLEFT", line2, "BOTTOMLEFT", 0, -6)
    line3:SetPoint("RIGHT", panel, "RIGHT", -14, 0)
    line3:SetJustifyH("LEFT")
    v.line3 = line3

    -- Everything bought this run, newest first, four to a row across the
    -- whole panel. The mouse wheel scrolls it only while the sniper is
    -- stopped - while it runs the wheel is for buying.
    local lastTitle = Kit.Caption(panel, "BOUGHT", 9)
    lastTitle:SetPoint("TOPLEFT", soundRow, "BOTTOMLEFT", 2, -10)
    v.lastTitle = lastTitle
    -- Kept until CLEAR (user_m7uims 11-13); its title's tooltip adds up
    -- each item: how many, what they cost, the price each.
    local titleHit = F.NewFrame("Frame", nil, panel)
    titleHit:SetAllPoints(lastTitle)
    v.titleHit = titleHit
    titleHit:EnableMouse(true)
    W.AttachTooltip(titleHit, "Bought - totals", function()
        local rows, total = Sniper.BoughtTotals()
        if #rows == 0 then return "Nothing bought since the last CLEAR." end
        local lines = {}
        for i, t in ipairs(rows) do
            if i > 15 then lines[#lines + 1] = "+" .. (#rows - 15) .. " more items" break end
            lines[#lines + 1] = string.format("%d %s - %s (%s ea)", t.qty, t.name or "?", A.MoneyPlain(t.cost), A.MoneyPlain(t.each))
        end
        return "Since the last CLEAR, kept through reloads:\n\n" .. table.concat(lines, "\n") .. "\n\nAll together: " .. A.MoneyPlain(total)
    end)
    local clearB = W:Button(panel, "CLEAR", "ghost", 56, 18)
    clearB:SetPoint("LEFT", lastTitle, "RIGHT", 10, 0)
    clearB:SetScript("OnClick", function() Sniper.ClearBought() end)
    W.AttachTooltip(clearB, "Clear the bought list", "Empties BOUGHT. The sniper LOG keeps its own copy.")
    v.boughtClear = clearB
    -- COPY (pantora1988 11-13): the list as text, to check against the mail.
    local copyB = W:Button(panel, "COPY", "ghost", 56, 18)
    copyB:SetPoint("LEFT", clearB, "RIGHT", 6, 0)
    copyB:SetScript("OnClick", function() if A.CopyList then A.CopyList.Show("bought") end end)
    W.AttachTooltip(copyB, "Copy the bought list", "Opens the list as text, ready for Ctrl+C: when, what, how many, what it cost - then totals per item. Paste it anywhere to check against your mail.")
    v.boughtCopy = copyB

    local grid = F.NewFrame("Frame", nil, panel)
    grid:SetPoint("TOPLEFT", lastTitle, "BOTTOMLEFT", -2, -4)
    grid:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -14, 2)
    if grid.SetClipsChildren then grid:SetClipsChildren(true) end
    grid.cells, grid.offset = {}, 0
    grid:SetScript("OnMouseWheel", function(_, delta)
        grid.offset = math.max(0, grid.offset - delta)
        v:RefreshBought()
    end)
    grid:SetScript("OnSizeChanged", function() v:RefreshBought() end)
    parent:HookScript("OnSizeChanged", function() v:Layout() end)
    v.grid = grid

    -- MORE (compact GO panel only): opens the speed line, the sounds and
    -- BOUGHT under the slim row; LESS folds them away again. Remembered
    -- per character.
    local moreB = W:Button(panel, "MORE", "ghost", 70, 24)
    moreB:SetScript("OnClick", function()
        local c = A.CharDB()
        c.sniperGoMore = not c.sniperGoMore or nil
        v:ApplyGoLayout()
        v:RefreshStatus()
    end)
    W.AttachTooltip(moreB, "More / less", function()
        return v:GoMoreOpen()
            and "Folds the sounds and the BOUGHT list away, so the target list gets the room back."
            or "Opens the rest of the GO panel: how fast the sniper looks, the three sounds and the BOUGHT list (CLEAR, COPY, totals). The target list makes room.\n\nThe big GO panel: turn off Compact GO panel under Auction \194\187 Sniper."
    end)
    v.moreB = moreB

    -- The slim row's text is cut to one line each: pointing at it shows
    -- every status line in full.
    local statusHit = F.NewFrame("Frame", nil, panel)
    statusHit:SetPoint("TOPLEFT", big, "TOPLEFT", -2, 2)
    statusHit:SetPoint("BOTTOMRIGHT", line2, "BOTTOMRIGHT", 2, -2)
    statusHit:EnableMouse(true)
    W.AttachTooltip(statusHit, "Sniper", function()
        local out = {}
        for _, fs in ipairs({ v.big, v.findLine, v.line2, v.line3 }) do
            local t = fs:GetText()
            if t and t ~= "" and (fs ~= v.findLine or fs:IsShown()) then out[#out + 1] = t end
        end
        return table.concat(out, "\n\n")
    end)
    v.statusHit = statusHit

    -- Compact GO panel switched under Auction » Sniper: lay it out again.
    if F.Registry and F.Registry.On then
        F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
            if moduleKey ~= nil and moduleKey ~= "auction" then return end
            if path ~= nil and path ~= "sniper.compactGo" then return end
            v:ApplyGoLayout()
            if parent:IsVisible() then v:RefreshStatus() end
        end)
    end
    v:ApplyGoLayout()

    -- (One redraw on the next frame for a burst of them - View:RequestRefresh.)
    A:On("SNIPER_CHANGED", function() v:RequestRefresh() end)
    A:On("SNIPER_TICK", function() v:RequestRefresh(true) end)

    -- Saved searches: the drawer on the window's right edge.
    if A.SniperSaved then A.SniperSaved:Attach(v, parent) end

    -- The LIVE BOARD's tile clicks find their target here.
    A.SniperUI.view = v
    v:Load(draft)
    return v
end

----------------------------------------------------------------- Editor

function View:Load(t)
    draft = F.CopyTable(t)
    draft.qualities = draft.qualities or {}
    self.search:SetText(draft.search or "")
    self.exact:SetChecked(draft.exact, true)
    self.cat:SetSelected(Sniper.CategoryName(draft.catPath))
    self.rarity:UpdateText()
    self.minL:SetText(draft.minLevel and tostring(draft.minLevel) or "")
    self.maxL:SetText(draft.maxLevel and tostring(draft.maxLevel) or "")
    self.mode:SetSelected(modeText(draft))
    self.price:SetValue(draft.sell and draft.minPrice or Sniper.ByValue(draft) and draft.minProfit or draft.maxPrice)
    self.pct:SetText(draft.minPct and tostring(draft.minPct) or "")
    self:ShowPriceFields()
    self.spend:SetValue(draft.spendCap)
    -- A SELL target's HOW MANY is its own (sellQty): never a buying limit.
    -- (The box's number is the draft's too, in any mode it's switched to.)
    if draft.sell then draft.maxQty = draft.sellQty end
    self.qty:SetText(draft.maxQty and tostring(draft.maxQty) or "")
    -- (COUNT DOWN: HOW MANY as it was loaded - see Commit.)
    self.loadedQty = draft.maxQty
    self.leave:SetText((draft.leave and draft.leave > 0) and tostring(draft.leave) or "")
    self.minQty:SetText((draft.minQty and draft.minQty > 1) and tostring(draft.minQty) or "")
    self.maxStack:SetText((draft.maxStack and draft.maxStack >= 1) and tostring(draft.maxStack) or "")
    self.sells:SetText(draft.minSells and tostring(draft.minSells) or "")
    self.countAlts:SetChecked(draft.countAlts and true or false, true)
    if self.countDown then self.countDown:SetChecked(draft.countDown and true or false, true) end
    self:ShowStock()
    self:ShowPrices()
    self.add:SetText(draft.editing and "SAVE TARGET" or "ADD TARGET")
end

--- An item picked FROM BAGS or dropped on the search box: named in full,
--- with Exact ticked.
function View:PickItem(itemID, name)
    if not name then return end
    self.search:SetText(name)
    draft.search = name
    draft.itemID = itemID
    draft.exact = true
    self.exact:SetChecked(true, true)
    self:ShowStock()
end

--- SELL: line 1 is the item (FROM BAGS in the category's place), line 3
--- only HOW MANY - what's for buying is hidden; back for any other mode.
function View:ShowSellFields()
    local sell = draft.sell and true or false
    for _, w in ipairs({ self.cat, self.catCaption, self.rarity, self.rarityCaption, self.minL, self.maxL,
        self.dash, self.levelCaption, self.spend, self.spendCaption, self.leave, self.leaveCaption,
        self.minQty, self.minQtyCaption, self.maxStack, self.maxStackCaption }) do
        if w then w:SetShown(not sell) end
    end
    if self.fromBags then
        self.fromBags:SetShown(sell)
        self.fromBagsCaption:SetShown(sell)
    end
    self.qty:ClearAllPoints()
    if sell then
        self.qty:SetPoint("TOPLEFT", self.mode, "BOTTOMLEFT", 0, -26)
        self.qtyCaption:SetText("HOW MANY (blank: all)")
    else
        self.qty:SetPoint("LEFT", self.spend, "RIGHT", 18, 0)
        self.qtyCaption:SetText("HOW MANY")
    end
end

--- The percent box shows only under vendor / DE value; the read-back
--- sentence follows whatever is last on the line.
function View:ShowPriceFields()
    self:ShowSellFields()
    local byValue = Sniper.ByValue(draft)
    self.pct:SetShown(byValue)
    self.pctSign:SetShown(byValue)
    self.pctCaption:SetShown(byValue)
    self.hint:ClearAllPoints()
    self.hint:SetPoint("LEFT", byValue and self.pctSign or self.price, "RIGHT", 18, 0)
    self.hint:SetPoint("RIGHT", self.parent, "RIGHT", 0, 0)
    -- PAY AT MOST: under usual price and under the next price.
    local market = (draft.underMarket or draft.underNext) and true or false
    if self.mpct then
        self.mpct:SetShown(market)
        self.mpctSign:SetShown(market)
        self.mpctCaption:SetShown(market)
        if draft.underNext then
            self.mpct:SetText(tostring(draft.nextPct or Sniper.NEXT_PCT))
            self.mpctSign:SetText("% of next")
        elseif market then
            self.mpct:SetText(tostring(draft.marketPct or Sniper.MARKET_PCT))
            self.mpctSign:SetText("% of usual")
        end
    end
    -- DE SAFETY: disenchant targets only.
    local de = draft.underDE and true or false
    if self.deSafe then
        self.deSafe:SetShown(de)
        self.deSafeCaption:SetShown(de)
        if de then self.deSafe:SetSelected(self.safeOf(draft).short) end
    end
    -- SELLS: buying to sell again only (fixed price, under usual price).
    if self.sells then
        local sells = Sniper.UsesSells(draft) and true or false
        self.sells:SetShown(sells)
        self.sellsSign:SetShown(sells)
        self.sellsCaption:SetShown(sells)
        local after = sells and self.sellsSign or self.maxStack
        self.countAlts:ClearAllPoints()
        self.countAlts:SetPoint("LEFT", after, "RIGHT", 16, 0)
        if self.mpct then
            self.mpct:ClearAllPoints()
            self.mpct:SetPoint("LEFT", after, "RIGHT", 16, 0)
        end
    end
    self:PlaceCountDown()
    self:ShowStock()
end

--- COUNT DOWN: buying targets only, after whatever ends line 3 (SELLS,
--- PAY AT MOST or DE SAFETY); Count alts follows it.
function View:PlaceCountDown()
    if not self.countDown then return end
    local show = not draft.sell
    self.countDown:SetShown(show)
    self.countDownLabel:SetShown(show)
    self.countDownHit:SetShown(show)
    local after = (Sniper.UsesSells(draft) and self.sellsSign) or self.maxStack
    if (draft.underMarket or draft.underNext) and self.mpctSign then
        after = self.mpctSign
    elseif draft.underDE and self.deSafe then
        after = self.deSafe
    end
    self.countDown:ClearAllPoints()
    self.countDown:SetPoint("LEFT", after, "RIGHT", 16, 0)
    self.countAlts:ClearAllPoints()
    self.countAlts:SetPoint("LEFT", show and self.countDownLabel or after, "RIGHT", 16, 0)
end

--- Count alts: shown for a fixed-price target while alt features are on,
--- with what it would count read back beside it.
function View:ShowStock()
    local AL = Sniper.AltsAPI and Sniper.AltsAPI()
    local show = (AL and AL.Totals and not draft.forAlts and not draft.sell and not Sniper.ByValue(draft)) and true or false
    self.countAlts:SetShown(show)
    self.countLabel:SetShown(show)
    self.countHit:SetShown(show)
    self.stock:SetShown(show and draft.countAlts and true or false)
    if not (show and draft.countAlts) then return end
    local have, _, oldest = Sniper.AltStock(draft)
    local want = draft.maxQty
    local text
    if not have then
        text = "Type the item's full name to count it."
    elseif not draft.exact then
        -- Without Exact other items sharing the words are bought too, and
        -- the count of this one says nothing about them.
        text = "Tick Exact to count it - only that one item is counted."
    else
        -- The oldest read counted, red once it's stale (core's setting).
        local age = (have > 0 and Sniper.AgeNote) and Sniper.AgeNote(oldest) or ""
        if not want or want <= 0 then
            text = have .. " on your alts" .. age .. " - set HOW MANY."
        elseif have >= want then
            text = "Your alts hold " .. have .. age .. " - nothing to buy."
        else
            text = have .. " on your alts" .. age .. " \194\183 " .. (want - have) .. " to go"
        end
    end
    self.stock:SetText(text)
end

--- How many alts "Upgrades for my alts" shops for, or nil and why it can't.
local function altsHint(profit)
    local ready, why = Sniper.AltsReady()
    if not ready then
        return why == "off" and "Alt-aware features are off - turn them on under Core \194\187 Your characters."
            or "Upgrades for my alts needs ForeverForge 2.0 (the core addon)."
    end
    local n = #Sniper.AltRows()
    if n == 0 then return "No alts to shop for yet - include them under Core \194\187 Your characters." end
    if not (profit and profit > 0) then return "Type the most you'll pay for one piece of gear." end
    local who = n == 1 and "your alt (in its level window)" or ("one of your " .. n .. " alts (in their level window)")
    return "Buys gear at or under " .. A.MoneyPlain(profit) .. " each that's an upgrade for " .. who
        .. (bagsFiles() and ", filed for that alt." or ".")
end

--- What the target will buy, in words, from the boxes as they are now.
local function hintText(d, profit, pct)
    if d.sell then
        if not (profit and profit > 0) then return "Type the lowest price you'll take for one." end
        return "Posts it when the cheapest other seller asks " .. A.MoneyPlain(profit)
            .. " or more - your undercut under them, never under " .. A.MoneyPlain(profit) .. "."
    end
    if d.forAlts then return altsHint(profit) end
    if not Sniper.ByValue(d) then
        if profit and profit > 0 then return "Buys anything at or under " .. A.MoneyPlain(profit) .. " each." end
        return "Type the most you'll pay for one."
    end
    local m = priceMode(d)
    local under = m == "de"
        and ("under its disenchant value (" .. rollOf(d).name .. ")")
        or m == "market" and ("at " .. (d.marketPct or Sniper.MARKET_PCT) .. "% of its usual price or less")
        or m == "next" and ("at " .. (d.nextPct or Sniper.NEXT_PCT) .. "% of the next price up or less")
        or "under vendor price"
    local gold = profit and profit > 0 and ("at least " .. A.MoneyPlain(profit)) or nil
    local share = pct and pct > 0 and ((gold and "" or "at least ") .. pct .. "% of its price") or nil
    if not gold and not share then
        return "Buys anything " .. under .. ", even by 1c. Add a min profit to skip tiny flips."
    end
    return "Buys " .. under .. " when a buy makes " .. (gold and share and (gold .. " and " .. share) or gold or share) .. "."
end

function View:ShowPrices()
    local s, p = self.spend:GetValue(), self.price:GetValue()
    local byValue = Sniper.ByValue(draft)
    self.priceCaption:SetText((draft.sell and "LOWEST PRICE YOU'LL TAKE" or byValue and "MIN PROFIT PER BUY" or "MAX PRICE EACH")
        .. (p and p > 0 and ("  |cffffffff" .. A.MoneyPlain(p) .. "|r") or ""))
    local n = byValue and self.pct:GetNumber() or nil
    self.pctCaption:SetText("MIN PROFIT %" .. (n and n > 0 and ("  |cffffffff" .. n .. "%|r") or ""))
    self.spendCaption:SetText("SPEND UP TO" .. (s and s > 0 and ("  |cffffffff" .. A.MoneyPlain(s) .. "|r") or ""))
    self.hint:SetText(hintText(draft, p, n))
end

function View:Commit()
    -- SELL (Parzival 11-14 / Walord): one item by its full name, the
    -- lowest price you'll take (required), HOW MANY (blank: all you carry).
    -- Nothing that's for buying is kept.
    if draft.sell then
        draft.minPrice = self.price:GetValue()
        if not draft.minPrice or draft.minPrice <= 0 then
            A.Say("set the lowest price you'll take first - the sniper never posts under it.")
            return
        end
        if type(draft.search) ~= "string" or draft.search == "" then
            A.Say("name the item to sell first - type its full name, drop it on the search box, or pick it FROM BAGS.")
            return
        end
        draft.exact = true
        -- The item: by its name (a picked item's ID only while the name is still its own).
        local id = Sniper.TargetItemID(draft)
        if not id and draft.itemID and itemName(draft.itemID) == draft.search then id = draft.itemID end
        draft.itemID = id
        -- HOW MANY as the box reads now (blank: all you carry).
        local n = self.qty:GetNumber()
        draft.sellQty = (n and n > 0) and n or nil
        for _, k in ipairs({ "maxPrice", "minProfit", "minPct", "spendCap", "maxQty", "leave", "minQty", "maxStack", "minSells",
            "countAlts", "countDown", "forAlts", "underVendor", "underDE", "deRoll", "deSafe", "underMarket", "marketPct",
            "underNext", "nextPct", "catPath", "minLevel", "maxLevel", "profitBy" }) do
            draft[k] = nil
        end
        draft.qualities = {}
    else
        draft.sell, draft.minPrice, draft.sellQty, draft.itemID = nil, nil, nil, nil
        -- Under vendor / DE value: gold, percent, both or neither (blank = any
        -- profit, even 1c). Fixed price: the max price only.
        if Sniper.ByValue(draft) then
            draft.minProfit, draft.minPct = self.price:GetValue(), self.pct:GetNumber()
            if draft.minPct and draft.minPct <= 0 then draft.minPct = nil end
        else
            draft.maxPrice, draft.minPct = self.price:GetValue(), nil
        end
        draft.profitBy = nil
        draft.spendCap = self.spend:GetValue()
        -- Count alts belongs to a fixed-price target only.
        if draft.forAlts or Sniper.ByValue(draft) then draft.countAlts = nil end
        draft.countAlts = draft.countAlts or nil
        -- COUNT DOWN or Count alts, never both (Count alts wins).
        if draft.countAlts then draft.countDown = nil end
        draft.countDown = draft.countDown or nil
        draft.forAlts = draft.forAlts or nil
        if not Sniper.ByValue(draft) and (not draft.maxPrice or draft.maxPrice <= 0) then
            A.Say("set a max price each first - the sniper never buys above it.")
            return
        end
    end
    local list = Sniper.State().targets
    local t = F.CopyTable(draft)
    local at = t.editing
    t.editing = nil
    if at and list[at] then
        -- A new copy replaces the target: what the live board and the
        -- loop keep for it moves to the copy (Parzival round 9: the tile
        -- reset - loop icon off, price list gone - while the loop went on).
        local old = list[at]
        -- COUNT DOWN: purchases since this target was opened lowered its
        -- saved HOW MANY; a box left as it was loaded keeps that, not the
        -- older number it showed.
        if t.countDown and old.countDown and not t.sell and tonumber(t.maxQty) and t.maxQty == self.loadedQty
            and tonumber(old.maxQty) and old.maxQty < t.maxQty then
            t.maxQty = old.maxQty
        end
        list[at] = t
        if Sniper.ReplaceDef then Sniper.ReplaceDef(old, t) end
    else
        if #list >= MAX_TARGETS then A.Say("that's the most targets at once - remove one first.") return end
        list[#list + 1] = t
    end
    if Sniper.running then A.Say("saved - it takes effect next time you press GO.") end
    self:Load(newDraft())
    self:Refresh()
end

----------------------------------------------------------------- List

local function makeRow(v, i)
    local row = F.NewFrame("Frame", nil, v.listFrame)
    row:SetHeight(ROW_H - 4)
    M:CreatePanel(row, "flat")
    -- Lit for a moment when a LIVE BOARD tile finds this target (View:Focus).
    row.flash = row:CreateTexture(nil, "OVERLAY")
    row.flash:SetTexture(M.texture.blank)
    local ac = M.color.accent
    row.flash:SetVertexColor(ac[1], ac[2], ac[3], 0.22)
    row.flash:SetAllPoints(row)
    row.flash:Hide()

    row.on = W:Toggle(row, function(on)
        local t = Sniper.State().targets[row.index]
        if t then t.on = on end
    end)
    row.on:SetPoint("LEFT", row, "LEFT", 8, 0)
    W.AttachTooltip(row.on, "Look for this", function()
        -- A SELL target with none in your bags (Parzival 11-14): greyed out.
        if row.noneInBags then return "None in your bags - it can still be watched on the board." end
        return "Unchecked: the sniper skips this target and keeps it for later. While GO runs, unticking pauses its searches "
            .. "(your other targets get its share) - tick it again to carry on."
    end)

    -- Priority: higher in the list wins when two finds cost the same each
    -- (cheapest always wins first). Works while the sniper runs too.
    local function move(delta)
        local list = Sniper.State().targets
        local i, j = row.index, row.index + delta
        if not (list[i] and list[j]) then return end
        list[i], list[j] = list[j], list[i]
        -- A target open in the editor keeps pointing at the same target.
        if draft and draft.editing == i then draft.editing = j
        elseif draft and draft.editing == j then draft.editing = i end
        if Sniper.SortQueue then Sniper.SortQueue() end
        if j <= v.listOffset then v.listOffset = j - 1
        elseif j > v.listOffset + v.visibleRows then v.listOffset = j - v.visibleRows end
        v:Refresh()
    end
    row.arrows = W.ArrowButtons and W:ArrowButtons(row, function() move(-1) end, function() move(1) end, 18)
    if row.arrows then
        row.arrows:SetPoint("LEFT", row.on, "RIGHT", 8, 0)
        -- Parzival 11-19: with "Which find comes first" on Target order (the
        -- default) this order is each target's priority.
        local PRIO = "With Which find comes first on Target order (the default, Auction settings \194\187 Sniper), a higher target's finds are bought first. On Best deal or Cheapest, the higher target only wins a tie."
        row.arrows.up:SetTooltip("Higher priority", PRIO)
        row.arrows.down:SetTooltip("Lower priority", PRIO)
    end

    -- Show on the LIVE BOARD (Parzival 11-14 / Walord): the eye, on by
    -- default. Off: no tile on the board - it's still sniped.
    row.eye = F.NewFrame("Button", nil, row)
    row.eye:SetSize(18, 18)
    row.eye:SetPoint("LEFT", row.arrows or row.on, "RIGHT", 8, 0)
    row.eye.tex = row.eye:CreateTexture(nil, "ARTWORK")
    row.eye.tex:SetAllPoints(row.eye)
    row.eye.tex:SetTexture("Interface\\Icons\\INV_Misc_Eye_01")
    row.eye.tex:SetTexCoord(0.1, 0.9, 0.1, 0.9)
    row.eye:SetScript("OnClick", function()
        local t = Sniper.State().targets[row.index]
        if not t then return end
        if t.board == false then t.board = nil else t.board = false end
        -- Hidden from the board: its loop ends (a loop you can't see would
        -- hold the usual looks - round 9).
        if t.board == false and Sniper.ForgetDef then Sniper.ForgetDef(t) end
        v:Refresh()
        A:Fire("SNIPER_BOARD")
    end)
    W.AttachTooltip(row.eye, "Show on the live board", function()
        local t = Sniper.State().targets[row.index]
        -- Switched off (Parzival 11-15): its tile shows as "watching".
        if t and t.on == false then
            return t.board == false and "Hidden from the live board. Click to show it there as watching (switched off: never bought)."
                or "Switched off: its tile shows on the live board as watching - never bought. Click to hide it."
        end
        return (t and t.board == false) and "Hidden from the live board (still sniped). Click to show its tiles again."
            or "Its tiles show on the live board. Click to hide them - it's still sniped."
    end)

    -- Text at the list text size (Kit.Sz); the row keeps its height,
    -- which has room for the largest.
    row.desc = Kit.Label(row, "", "body", 13, M.color.text)
    row.desc:SetPoint("LEFT", row.eye, "RIGHT", 8, 0)
    row.desc:SetWidth(Kit.Sz(row.arrows and 312 or 352))
    row.desc:SetJustifyH("LEFT")
    row.desc:SetWordWrap(false)

    row.remove = W:Button(row, "\195\151", "danger", 26, 22)
    row.remove:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.remove:SetScript("OnClick", function()
        local gone = table.remove(Sniper.State().targets, row.index)
        -- Its loop ends with it (round 9: it ran on unseen).
        if gone and Sniper.ForgetDef then Sniper.ForgetDef(gone) end
        -- The target open in the editor keeps pointing at the same target
        -- (round 9: removing one above it made SAVE TARGET overwrite the
        -- next one); the one removed is saved as a new target.
        if draft and draft.editing then
            if draft.editing == row.index then
                draft.editing = nil
                v.add:SetText("ADD TARGET")
            elseif draft.editing > row.index then
                draft.editing = draft.editing - 1
            end
        end
        v:Refresh()
        A:Fire("SNIPER_BOARD")
    end)

    row.edit = W:Button(row, "EDIT", "ghost", 56, 22)
    row.edit:SetPoint("RIGHT", row.remove, "LEFT", -6, 0)
    row.edit:SetScript("OnClick", function()
        local t = F.CopyTable(Sniper.State().targets[row.index])
        t.editing = row.index
        v:Load(t)
    end)

    -- Keep a copy in the saved searches (the drawer on the window's right
    -- edge), to put back in the list any time.
    row.save = W:Button(row, "SAVE", "ghost", 52, 22)
    row.save:SetPoint("RIGHT", row.edit, "LEFT", -6, 0)
    row.save:SetScript("OnClick", function()
        local t = Sniper.State().targets[row.index]
        if t and A.SniperSaved then A.SniperSaved:Save(t) end
    end)
    W.AttachTooltip(row.save, "Save this search",
        "Keeps a copy in SAVED SEARCHES - the drawer on the window's right edge. Click it there to put it back in your targets any time.")

    row.progress = Kit.Label(row, "", "mono", 11, M.color.textMuted)
    row.progress:SetPoint("RIGHT", row.save, "LEFT", -14, 0)
    row.progress:SetWidth(Kit.Sz(200))
    row.progress:SetJustifyH("RIGHT")

    row.money = Kit.Label(row, "", "mono", 12, M.color.text)
    row.money:SetPoint("LEFT", row.desc, "RIGHT", 10, 0)
    row.money:SetPoint("RIGHT", row.progress, "LEFT", -10, 0)
    row.money:SetJustifyH("LEFT")
    -- One line per target (Walord 10-11): the progress column only takes
    -- room while the sniper runs (View:Refresh), leaving the rest to this.
    row.money:SetWordWrap(false)
    return row
end

local function runFor(t)
    for _, r in ipairs(Sniper.run or {}) do
        -- (newDef: saved again while GO runs - Sniper.ReplaceDef.)
        if r.def == t or (t and r.newDef == t) then return r end
    end
end

-- ONE REDRAW A FRAME (2.8.13, Parzival 11-22): SNIPER_CHANGED (the list
-- and the status lines) and SNIPER_TICK (the status lines alone) come in
-- bursts while GO runs; they only mark the tab (v.dirty / v.statusDirty)
-- and ONE redraw runs on the next frame (only one timer is ever waiting:
-- v.flushPending). A click, opening the tab or a setting redraws at once,
-- and the waiting one then has nothing to do. A hidden tab does no work:
-- it stays marked, and opening it (View:OnShow) redraws it.

--- Mark the tab for a redraw on the next frame (`statusOnly`: only the
--- status lines and BOUGHT).
function View:RequestRefresh(statusOnly)
    if statusOnly then self.statusDirty = true else self.dirty = true end
    if not self.parent:IsVisible() or self.flushPending then return end
    if not (C_Timer and C_Timer.After) then return self:Flush() end
    self.flushPending = true
    C_Timer.After(0, function()
        self.flushPending = nil
        self:Flush()
    end)
end

--- The waiting redraw: the whole tab, or only its status lines, or
--- nothing when a redraw ran since it was asked for.
function View:Flush()
    if not self.parent:IsVisible() then return end
    if self.dirty then
        self:Refresh()
    elseif self.statusDirty then
        self:RefreshStatus()
    end
end

function View:Refresh()
    if not self.parent:IsVisible() then
        self.dirty = true   -- (View:OnShow redraws it)
        return
    end
    self.dirty = nil
    self.refreshes = (self.refreshes or 0) + 1   -- (tests)
    local list = Sniper.State().targets
    for i = 1, MAX_TARGETS do
        local t = list[i]
        local row = self.rows[i]
        if t and not row then row = makeRow(self, i); self.rows[i] = row end
        if row then
            if t then
                row.index = i
                row.on:SetChecked(t.on ~= false, true)
                row.eye:SetAlpha(t.board == false and 0.25 or 1)
                -- SELL with none in your bags: the box greys out (the
                -- target stays - Parzival 11-14).
                row.noneInBags = t.sell and Sniper.InBags and Sniper.SellItem
                    and Sniper.InBags(Sniper.SellItem(t)) < 1 or false
                if row.noneInBags then
                    if row.on.Disable then row.on:Disable() end
                elseif row.on.Enable then
                    row.on:Enable()
                end
                row.desc:SetText(Sniper.Describe(t))
                if row.arrows then row.arrows:SetEnds(i > 1, i < #list) end
                row.money:SetText(summary(t))
                local r = Sniper.running and runFor(t)
                if r and r.sell then
                    row.progress:SetText(string.format("%d posted", r.posted or 0))
                else
                    -- A target that reached its limit says so (it stops;
                    -- the others carry on - Equinox 11-19).
                    local done = r and Sniper.Finished and Sniper.Finished(r)
                    row.progress:SetText(r and string.format("%d bought%s, %s%s", r.bought,
                        (r.have and r.have > 0) and (" (+" .. r.have .. " on alts)") or "", A.MoneyPlain(r.spent),
                        done and " \194\183 done" or "") or "")
                end
                row.progress:SetWidth(r and Kit.Sz(200) or 1)
                -- Editing a running target would change the rules mid-run.
                row.edit:SetEnabledState(not Sniper.running)
                row.remove:SetEnabledState(not Sniper.running)
                if A.SniperSaved then row.save:SetEnabledState(not A.SniperSaved:Has(t)) end
            end
        end
    end
    self.emptyList:SetShown(#list == 0)
    self.clearAll:SetEnabledState(#list > 0 and not Sniper.running)
    if self.saved then self.saved:Refresh() end
    self.add:SetEnabledState(true)
    self:RefreshStatus()
end

--- A find in words: "5 Silk Cloth at 1s 2c each".
function View.FindWords(e)
    if not e then return nil end
    local key = e.key or (e.itemID and { itemID = e.itemID })
    local info = key and A.KeyInfo(key)
    local name = (info and info.name) or (e.itemID and ("item " .. e.itemID)) or "?"
    local qty = e.qty or 1
    return (qty > 1 and (qty .. " ") or "") .. name .. (e.unit and (" at " .. A.MoneyPlain(math.floor(e.unit + 0.5)) .. " each") or "")
end

--- Is the compact GO panel on (Auction » Sniper, on by default)?
function View.GoCompact()
    return A.Get("sniper.compactGo", true) and true or false
end

--- Compact, with MORE open: the rest of the panel shows under the row.
function View:GoMoreOpen()
    return View.GoCompact() and (A.CharDB().sniperGoMore and true or false)
end

--- The speed line, the sounds and BOUGHT show: always in the big panel,
--- with MORE open in the compact one.
function View:GoRestShown()
    return not View.GoCompact() or self:GoMoreOpen()
end

--- A font string's line height, from its font (the text may be empty).
local function lineHeight(fs, fallback)
    local _, size = fs:GetFont()
    return math.ceil((tonumber(size) or fallback) * 1.15)
end

--- Lay the GO panel out, compact or big (Lazerdiller 11-20). The big
--- panel's points are exactly the ones it always had.
function View:ApplyGoLayout()
    local compact = View.GoCompact()
    local more = self:GoMoreOpen()
    local panel, go, big = self.panel, self.go, self.big
    M:ApplyFont(big, "display", compact and CGO_BIG or 20)
    big:SetWordWrap(not compact)
    self.line2:SetWordWrap(not compact)
    go:ClearAllPoints(); self.watchOnly:ClearAllPoints(); self.boardB:ClearAllPoints()
    big:ClearAllPoints(); self.findLine:ClearAllPoints(); self.line3:ClearAllPoints()
    self.moreB:ClearAllPoints()
    panel:ClearAllPoints()
    if compact then
        -- One row: GO, Watch only, two lines of status, PASS, LIVE BOARD, MORE.
        local inner = math.max(CGO_GO_H, lineHeight(big, CGO_BIG) + 3 + lineHeight(self.line2, 13))
        self.compactH = inner + 2 * CGO_PAD
        local function midTop(h) return -(CGO_PAD + math.floor((inner - h) / 2)) end
        if more then
            panel:SetPoint("TOPLEFT", self.listFrame, "BOTTOMLEFT", 0, -10)
            panel:SetPoint("BOTTOMRIGHT", self.parent, "BOTTOMRIGHT", 0, 0)
        else
            panel:SetPoint("BOTTOMLEFT", self.parent, "BOTTOMLEFT", 0, 0)
            panel:SetPoint("BOTTOMRIGHT", self.parent, "BOTTOMRIGHT", 0, 0)
            panel:SetHeight(self.compactH)
        end
        go:SetSize(CGO_GO_W, CGO_GO_H)
        go:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, midTop(CGO_GO_H))
        self.watchOnly:SetPoint("LEFT", go, "RIGHT", 12, 0)
        self.moreB:SetText(more and (A.BLIZZ and "Less" or "LESS") or (A.BLIZZ and "More" or "MORE"))
        self.moreB:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, midTop(self.moreB:GetHeight() or 24))
        self.boardB:SetPoint("RIGHT", self.moreB, "LEFT", -8, 0)
        -- Status over the next find (or the run's totals), between Watch
        -- only and PASS.
        big:SetPoint("BOTTOMLEFT", self.watchLabel, "RIGHT", 16, 1)
        big:SetPoint("BOTTOMRIGHT", self.buyB or self.pass, "LEFT", -10, 1)
        self.findLine:SetPoint("TOPLEFT", big, "BOTTOMLEFT", 0, -3)
        self.findLine:SetPoint("TOPRIGHT", big, "BOTTOMRIGHT", 0, -3)
        -- MORE: the speed line under the row, the sounds under it (PlaceSounds).
        self.line3:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -(CGO_PAD + inner + 8))
        self.line3:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -14, -(CGO_PAD + inner + 8))
    else
        panel:SetPoint("TOPLEFT", self.listFrame, "BOTTOMLEFT", 0, -10)
        panel:SetPoint("BOTTOMRIGHT", self.parent, "BOTTOMRIGHT", 0, 0)
        go:SetSize(200, 56)
        go:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -14)
        self.watchOnly:SetPoint("TOPLEFT", go, "BOTTOMLEFT", 2, -8)
        self.boardB:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -14, -14)
        big:SetPoint("TOPLEFT", go, "TOPRIGHT", 20, -2)
        big:SetPoint("RIGHT", self.buyB or self.pass, "LEFT", -10, 0)
        self.findLine:SetPoint("TOPLEFT", big, "BOTTOMLEFT", 0, -6)
        self.findLine:SetPoint("RIGHT", panel, "RIGHT", -14, 0)
        self.line3:SetPoint("TOPLEFT", self.line2, "BOTTOMLEFT", 0, -6)
        self.line3:SetPoint("RIGHT", panel, "RIGHT", -14, 0)
    end
    self.moreB:SetShown(compact)
    self.statusHit:SetShown(compact)
    local rest = self:GoRestShown()
    for _, r in ipairs({ self.line3, self.soundRow, self.lastTitle, self.titleHit, self.grid }) do r:SetShown(rest) end
    for _, c in ipairs(self.soundCaptions or {}) do c:SetShown(rest) end
    -- CLEAR / COPY: RefreshBought shows them again with the list.
    if not rest then self.boughtClear:Hide(); self.boughtCopy:Hide() end
    -- The panel's height changed: work the rows out again (even mid-run).
    self.laidOut = false
end

function View:RefreshStatus()
    self.statusDirty = nil
    self.statusPasses = (self.statusPasses or 0) + 1   -- (tests)
    local S = Sniper
    if self.pass then
        self.pass:SetShown((S.CurrentFind and S.CurrentFind()) ~= nil)
    end
    if self.buyB then
        -- Buys waiting, or SELL finds to post (the wheel posts those too).
        local watching = S.WatchOnly and S.WatchOnly()
        local buys, posts = #(S.queue or {}), #(S.sellQueue or {})
        self.buyB:SetShown(S.running and not watching and (buys > 0 or posts > 0) and true or false)
        self.buyB:SetText(buys == 0 and posts > 0 and "POST" or "BUY")
    end
    -- FIND INFO: its own line under SPIN while there's a find (line 2
    -- moves down under it). In the compact row it takes line 2's place
    -- (the status tooltip still has line 2).
    if self.findLine then
        local text = S.running and S.FindInfoText and S.FindInfoText() or nil
        self.findLine:SetText(text and ("|cff55ff55Next:|r  " .. text) or "")
        self.findLine:SetShown(text ~= nil)
        self.line2:ClearAllPoints()
        if View.GoCompact() then
            self.line2:SetPoint("TOPLEFT", self.big, "BOTTOMLEFT", 0, -3)
            self.line2:SetPoint("TOPRIGHT", self.big, "BOTTOMRIGHT", 0, -3)
            self.line2:SetShown(text == nil)
        else
            self.line2:SetPoint("TOPLEFT", text and self.findLine or self.big, "BOTTOMLEFT", 0, text and -6 or -8)
            self.line2:SetPoint("RIGHT", self.panel, "RIGHT", -14, 0)
            self.line2:Show()
        end
    end
    if S.running then
        self.go:SetText("STOP")
        local ready = #S.queue
        -- SELL finds wait for the wheel too (after the buys).
        local toPost = #(S.sellQueue or {})
        self.big:SetText((ready > 0 or toPost > 0)
            and ("|cff55ff55SPIN!|r  " .. (ready > 0 and (ready .. " ready to buy") or "")
                .. ((ready > 0 and toPost > 0) and ", " or "") .. (toPost > 0 and (toPost .. " ready to post") or ""))
            or "Spin the mouse wheel - anywhere. Watching...")
        -- Watch only: nothing is bought, whatever is found.
        if S.WatchOnly and S.WatchOnly() then
            self.big:SetText((ready > 0 and (ready .. " found  \194\183  ") or "") .. "Watching only - nothing is bought.")
        end
        -- Listings of your own other characters are never bought: say so.
        local altSkipped = S.stats.altSkipped or 0
        local posted = S.stats.posted or 0
        self.line2:SetText(string.format("Bought |cffffffff%d|r for |cffffffff%s|r   \194\183   missed %d   \194\183   %s%s%s",
            S.stats.bought, A.MoneyPlain(S.stats.spent), S.stats.missed,
            #S.inflight > 0 and (#S.inflight .. " waiting for the server") or (S.posting and "posting" or "nothing waiting"),
            altSkipped > 0 and string.format("   \194\183   skipped %d from your alts", altSkipped) or "",
            posted > 0 and string.format("   \194\183   POSTED |cffffffff%d|r", posted) or ""))
        local st = S.stats
        self.line3:SetText(string.format("looking %.1f/s   searching %.1f/s   server answers in %s   wheel %s",
            S:Rate("looks"), S:Rate("searches"),
            st.answers > 0 and string.format("%.2fs", st.answer / st.answers) or "-",
            (S.WatchOnly and S.WatchOnly()) and "scrolls as normal (watching only)"
                or S.wheelBound and "buys only - STOP for normal scrolling" or "|cffff9900not bound - leave combat|r"))
    else
        self.go:SetText("GO")
        self.big:SetText(S.stats.bought > 0
            and string.format("Last run: bought %d for %s.", S.stats.bought, A.MoneyPlain(S.stats.spent))
            or "Add targets, press GO, then spin the mouse wheel.")
        -- One line each, so BOUGHT THIS RUN keeps its room (GO's tooltip
        -- has the rest).
        self.line2:SetText("Each wheel notch buys the next find. Nothing waiting: just keep spinning.")
        self.line3:SetText("While GO is on the wheel only buys (chat won't scroll) - STOP for normal scrolling.")
    end
    self:RefreshBought()
    self:PlaceSounds()
    self:Layout()
end

--- How many target rows show: all of them when there's room, otherwise as
--- many as fit with MIN_BOUGHT_LINES left for BOUGHT THIS RUN, and the
--- list scrolls. Measured from the page, so it holds at any text size.
function View:Layout()
    local list = Sniper.State().targets
    local n = #list
    local fit = MAX_TARGETS
    local listTop, pageBottom = self.listFrame:GetTop(), self.parent:GetBottom()
    local pt, sb = self.panel:GetTop(), self.soundRow:GetBottom()
    if not self:GoRestShown() then
        -- The compact row alone, at the page's foot: the rest is the list's.
        if listTop and pageBottom then
            fit = math.floor(((listTop - pageBottom) - 10 - (self.compactH or 51)) / ROW_H)
        end
    elseif listTop and pageBottom and pt and sb then
        local titleH = (self.lastTitle.GetStringHeight and self.lastTitle:GetStringHeight()) or 12
        -- The run panel: GO, status, sounds, the caption, then the lines.
        local panelNeed = (pt - sb) + 10 + titleH + 4 + MIN_BOUGHT_LINES * Kit.Sz(CELL_H) + 4
        fit = math.floor(((listTop - pageBottom) - 10 - panelNeed) / ROW_H)
    end
    local visible = math.max(1, math.min(math.max(n, 1), fit))
    -- While it runs the status text grows: keep the rows still (no jump
    -- at GO), BOUGHT THIS RUN gives up a line instead.
    if Sniper.running and self.laidOut then visible = math.min(math.max(n, 1), self.visibleRows) end
    -- A target just added: scroll to it.
    if n > (self.lastCount or n) then self.listOffset = n - visible end
    self.lastCount = n
    self.listOffset = math.max(0, math.min(self.listOffset or 0, n - visible))
    if visible ~= self.visibleRows or not self.laidOut then
        self.visibleRows, self.laidOut = visible, true
        self.listFrame:SetHeight(visible * ROW_H)
    end
    self.listFrame:EnableMouseWheel(not Sniper.WheelTaken() and n > visible)
    if n > visible then
        self.listTitle:SetText(string.format("TARGETS %d-%d OF %d%s", self.listOffset + 1, self.listOffset + visible, n,
            Sniper.running and "" or "  -  scroll for more"))
    else
        self.listTitle:SetText("TARGETS")
    end
    self:PlaceRows()
end

function View:PlaceRows()
    local list = Sniper.State().targets
    local first, last = self.listOffset + 1, self.listOffset + self.visibleRows
    for i, row in pairs(self.rows) do
        local show = list[i] ~= nil and i >= first and i <= last
        row:SetShown(show)
        if show then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", self.listFrame, "TOPLEFT", 0, -(i - first) * ROW_H)
            row:SetPoint("RIGHT", self.listFrame, "RIGHT", 0, 0)
        end
    end
end

--- A LIVE BOARD tile clicked (Parzival 11-14): its target scrolled into
--- view in the list and lit for a moment. Returns its index, or nil.
function View:Focus(def)
    local list = Sniper.State().targets
    for i, t in ipairs(list) do
        if t == def then
            if i <= self.listOffset then
                self.listOffset = i - 1
            elseif i > self.listOffset + self.visibleRows then
                self.listOffset = i - self.visibleRows
            end
            self:Layout()
            local row = self.rows[i]
            if row and row.flash then
                row.flash:Show()
                local token = {}
                row.flashToken = token
                if C_Timer and C_Timer.After then
                    C_Timer.After(1.5, function() if row.flashToken == token then row.flash:Hide() end end)
                end
            end
            self.focused = i
            return i
        end
    end
end

--- From the LIVE BOARD: show the Sniper tab with that target in view.
function A.SniperUI.Focus(def)
    local Win = A.Window
    if Win and Win.Current and Win:Current() ~= "snipe" and Win.Select then Win:Select("snipe") end
    local v = A.SniperUI.view
    if v then return v:Focus(def) end
end

--- The sound row goes under GO or the status lines, whichever is lower,
--- so long status text never runs into it.
function View:PlaceSounds()
    local pt, gb, lb = self.panel:GetTop(), self.go:GetBottom(), self.line3:GetBottom()
    if not (pt and gb and lb) then return end
    local wb = self.watchOnly and self.watchOnly:GetBottom()
    if wb then gb = math.min(gb, wb - 4) end
    local low = math.min(gb, lb)
    self.soundRow:ClearAllPoints()
    self.soundRow:SetPoint("TOPLEFT", self.panel, "TOPLEFT", 14, -(pt - low) - 22)
    self.soundRow:SetPoint("RIGHT", self.panel, "RIGHT", -14, 0)
end

function View:RefreshBought()
    local grid, list = self.grid, Sniper.Bought()
    -- Lines at the list text size.
    local cellH = Kit.Sz(CELL_H)
    local w, h = grid:GetWidth(), grid:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local rows = math.max(1, math.floor(h / cellH))
    local cellW = math.floor(w / COLS)
    -- Newest top-left, down the column, then the next column. Scrolling
    -- moves a whole column.
    local totalCols = math.ceil(#list / rows)
    grid.offset = math.max(0, math.min(grid.offset, totalCols - COLS))
    grid:EnableMouseWheel(not Sniper.WheelTaken() and totalCols > COLS)

    local first = grid.offset * rows
    local shown = rows * COLS
    for i = 1, math.max(shown, #grid.cells) do
        local c = grid.cells[i]
        if i <= shown and not c then
            c = F.NewFrame("Frame", nil, grid)
            c:SetHeight(cellH)
            -- A clear gap and a faint rule between columns, so a price
            -- never reads as part of the item to its right.
            c.money = Kit.Label(c, "", "mono", 11, M.color.text)
            c.money:SetPoint("RIGHT", c, "RIGHT", -GAP, 0)
            c.rule = c:CreateTexture(nil, "ARTWORK")
            c.rule:SetTexture(M.texture.blank)
            c.rule:SetVertexColor(unpackColor(M.color.divider))
            c.rule:SetWidth(1)
            c.rule:SetPoint("TOPRIGHT", c, "TOPRIGHT", -GAP / 2, -2)
            c.rule:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -GAP / 2, 2)
            c.money:SetJustifyH("RIGHT")
            c.name = Kit.Label(c, "", "body", 12, M.color.textMuted)
            c.name:SetPoint("LEFT", c, "LEFT", 2, 0)
            c.name:SetPoint("RIGHT", c.money, "LEFT", -6, 0)
            c.name:SetJustifyH("LEFT")
            c.name:SetWordWrap(false)
            -- Right-click: never buy this item again (the skip list).
            c:EnableMouse(true)
            c:SetScript("OnEnter", function(self)
                if not self.itemID then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID)
                -- Upgrades for my alts: who it was bought for.
                if self.alt then
                    local deltas = self.altResult and self.altResult.deltas
                    local up = deltas and A.Upgrade and A.Upgrade.Format and A.Upgrade.Format(deltas) or ""
                    Kit.TipLine("Bought for " .. Sniper.AltName(self.alt, true) .. (up ~= "" and ("  " .. up) or ""), "tipBody", true)
                    Kit.TipLine(bagsFiles() and "It's set aside for them in your bags, ready to mail."
                        or "Mail it to them.", "tipHint", true)
                end
                if (self.qty or 1) > 1 and self.cost then
                    Kit.TipLine(string.format("Bought %d at %s each - %s", self.qty,
                        A.MoneyPlain(math.floor(self.cost / self.qty + 0.5)), A.MoneyPlain(self.cost)), "tipBody", true)
                end
                Kit.TipLine("Right-click: the sniper never buys this again (skip list).", "tipHint", true)
                GameTooltip:Show()
            end)
            c:SetScript("OnLeave", function() GameTooltip:Hide() end)
            c:SetScript("OnMouseUp", function(self, button)
                if button == "LeftButton" and self.itemID then
                    A.ModifiedItemClick("item:" .. self.itemID)
                    return
                end
                if button ~= "RightButton" or not self.itemID or not A.Skip then return end
                A.Skip:AddID(self.itemID)
                A.Say(string.format("the sniper won't buy %s again - it's on the skip list (Auction \194\187 Sniper).",
                    self.itemName or "that"))
                if F.Settings and F.Settings.RefreshIfShowing then F.Settings:RefreshIfShowing("auction") end
            end)
            grid.cells[i] = c
        end
        if c then
            local b = i <= shown and list[first + i]
            if b then
                local col, row = math.floor((i - 1) / rows), (i - 1) % rows
                c:ClearAllPoints()
                c:SetPoint("TOPLEFT", grid, "TOPLEFT", col * cellW, -row * cellH)
                c:SetWidth(cellW)
                c.name:SetText(b.name .. (b.qty > 1 and (" x" .. b.qty) or ""))
                c.itemID, c.itemName = b.itemID, b.name
                c.alt, c.altResult = b.alt, b.altResult
                -- The price each beside the total (Bruno 11-11: "I do it
                -- manually").
                c.money:SetText(Sniper.BoughtMoneyText(b))
                c.qty, c.cost = b.qty, b.cost
                c.rule:SetShown(col < COLS - 1)
                c:Show()
            else
                c:Hide()
            end
        end
    end

    local more = ""
    if #list > shown then more = Sniper.running and "  -  newest first" or "  -  scroll for more" end
    local _, spent = Sniper.BoughtTotals()
    self.lastTitle:SetText(#list > 0 and string.format("BOUGHT (%d, %s)%s", #list, A.MoneyPlain(spent), more) or "BOUGHT")
    -- (Folded away with the compact panel's MORE shut.)
    local rest = self:GoRestShown()
    if self.boughtClear then self.boughtClear:SetShown(rest and #list > 0 and not Sniper.running) end
    if self.boughtCopy then
        -- Beside CLEAR, or in its place while GO hides it.
        local c = self.boughtClear
        local by = (c and c:IsShown()) and c or self.lastTitle
        self.boughtCopy:ClearAllPoints()
        self.boughtCopy:SetPoint("LEFT", by, "RIGHT", by == c and 6 or 10, 0)
        self.boughtCopy:SetShown(rest and #list > 0)
    end
end

function View:OnShow()
    self.rarity:UpdateText()
    if self.watchOnly and Sniper.WatchOnly then self.watchOnly:SetChecked(Sniper.WatchOnly(), true) end
    for _, p in ipairs(self.soundPickers or {}) do p:Refresh() end
    self:Refresh()
    -- The first time, positions exist only after a frame: lay out again.
    if C_Timer and C_Timer.After then C_Timer.After(0, function() self:Layout() end) end
end

A.Window:AddPage("snipe", "Sniper", build, 2)
