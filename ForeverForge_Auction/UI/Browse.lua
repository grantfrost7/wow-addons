--[[---------------------------------------------------------------------------
    ForeverForge Auction - UI/Browse.lua

    The browse tab: filter bar on top, Blizzard's category list on the left,
    results (with the upgrade columns) on the right. Click an item and its
    listings open underneath it; click one to pick it, double-click to buy.
    The bar along the bottom has the buy button, and the quantity for cloth,
    ore and other stackables.

    Searching is one browse query - the same call Blizzard's window makes -
    so results come back as fast as they do there. The suffix filter ("of
    the Bear") runs here on the results, after the server has sent them.

    Shopping for an alt (the window's "Shopping for" picker, A.ShopFor):
    the UPGRADE column compares with what that alt wears, on its stats and
    level window ("UPGRADE (Brandy)"); Usable only / Upgrades only are
    checked here for it instead of by the server (which only knows the
    character you're playing); and what you buy is noted for it. Each
    item's answer is worked out once per search and kept - never per
    redraw. The buy bar says how many your alts already have (core's
    F.Alts:Who). With You picked, everything is as it always was.

    More for your alts (ForeverForge 2.0, each its own switch in Auction »
    Your alts, all nil-checked and worked out once per search):
      - Filters: "Upgrades for any of my characters" (AH-06) keeps gear
        that is an upgrade for you or any included alt of your faction.
      - Class-colored dots after the name (AH-05): every alt the item
        upgrades (3, then "+N"); the hover names each with its gain.
      - Recipes (AH-13): "Brandy can learn" / "Brandy at 100 (has 92)" /
        "Brandy: open Tailoring once" in the UPGRADE column.
      - DE (AH-09/14): the hover says who can disenchant it (you, an alt
        with its Enchanting and age, or "nobody yet (needs 150)"); the
        value is dimmed with a lock when nobody can.
      - ALTS beside BUY (AH-20 / SRCH-05): hover for up to 8 of your
        characters, best fit first; click to open "Which alt?" on it.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction
local M, W, Kit = F.Media, F.Widgets, A.Kit
local unpackColor = M.unpackColor
local AH = C_AuctionHouse

local FILTER = (Enum and Enum.AuctionHouseFilter) or {}
local F_USABLE = FILTER.UsableOnly or 2
local F_UPGRADES = FILTER.UpgradesOnly or 4
local F_UNCOLLECTED = FILTER.UncollectedOnly or 1
local F_CURRENT = FILTER.CurrentExpansionOnly or 3
local F_POOR = FILTER.PoorQuality or 6

-- The suffix list's two mode rows (never a suffix's name).
local SUFFIX_SHOW, SUFFIX_HIDE = "\1show", "\1hide"

-- Forever's own suffix names (ItemNameDescription, build 1.60.1.70235).
local SUFFIXES = {
    "of the Bear", "of the Eagle", "of the Tiger", "of the Monkey", "of the Falcon",
    "of the Owl", "of the Whale", "of the Boar", "of the Wolf", "of the Gorilla",
    "of Strength", "of Agility", "of Stamina", "of Intellect", "of Spirit",
    "of Power", "of Magic", "of Healing", "of Defense", "of Eluding",
    "of Regeneration", "of Concentration",
    "of the Bandit", "of the Beast", "of the Champion", "of the Channeler",
    "of the Defender", "of the Elder", "of the Hierophant", "of the Knight",
    "of the Physician", "of the Prophet", "of the Sorcerer",
    "of Arcane Wrath", "of Fiery Wrath", "of Frozen Wrath", "of Nature's Wrath",
    "of Shadow Wrath", "of Holy Wrath",
    "of Arcane Protection", "of Fire Protection", "of Frost Protection",
    "of Nature Protection", "of Shadow Protection",
    "of Fire Resistance", "of Frost Resistance", "of Nature Resistance",
    "of Shadow Resistance", "of Arcane Resistance",
}

local TIME_LEFT = { [0] = "< 30m", [1] = "30m - 2h", [2] = "2 - 12h", [3] = "12 - 48h" }

local function timeLeftText(band)
    if AuctionHouseUtil and AuctionHouseUtil.GetTimeLeftBandText then
        local ok, t = pcall(AuctionHouseUtil.GetTimeLeftBandText, band)
        if ok and t then return t end
    end
    return TIME_LEFT[band] or ""
end

local function state()
    local db = A.CharDB()
    db.browse = db.browse or {}
    local s = db.browse
    s.qualities = s.qualities or {}
    s.options = s.options or {}
    s.suffixes = s.suffixes or {}
    -- "Upgrades for any of my characters" is checked here, never sent: it
    -- lives apart from the server filters (a string key there broke the
    -- 1.x search, which sends every key in options as is).
    if s.options.anyAlt ~= nil then
        s.anyAlt = s.anyAlt or s.options.anyAlt or nil
        s.options.anyAlt = nil
    end
    return s
end

--- The suffix list (SkullCandyEdit 11-08: "save/lock this filter"): one
--- for every character on the account, and in Hide mode it stays through
--- RESET and item searches - only the list's own CLEAR empties it.
--- { picks = { [suffix] = true }, mode = nil (show only) | "hide" }
local function suffixState()
    local db = A.DB()
    local s = db.browseSuffix
    if type(s) ~= "table" then
        -- First time: this character's picks from 2.1.7 carry over.
        local old = A.CharDB().browse
        s = { picks = {}, mode = old and old.suffixMode or nil }
        if old and type(old.suffixes) == "table" then
            for k, v in pairs(old.suffixes) do s.picks[k] = v end
        end
        db.browseSuffix = s
    end
    s.picks = s.picks or {}
    return s
end

--- The rarity filters this client offers, from its own filter groups.
local function rarityFilters()
    local out = {}
    for _, group in ipairs(AH.GetFilterGroups and AH.GetFilterGroups() or {}) do
        for _, f in ipairs(group.filters or {}) do
            if f >= F_POOR and f <= F_POOR + (M.MAX_QUALITY or 5) then out[#out + 1] = f end
        end
    end
    if #out == 0 then for q = 0, (M.MAX_QUALITY or 5) do out[#out + 1] = F_POOR + q end end
    return out
end

local OPTIONS = {
    { F_USABLE, "Usable only" },
    { F_UPGRADES, "Upgrades only" },
    { F_UNCOLLECTED, "Uncollected only" },
    { F_CURRENT, "Current expansion only" },
}

-- "Upgrades for any of my characters": our own filter, never sent.
local ANY_ALT = "anyAlt"
-- Auction 2.8.13 (SkullCandyEdit 11-22), ours too, never sent:
-- "Upgrades for me" (this character only, on your three stats, enchants
-- counted) and "Enchanted only" (gear carrying an enchant, armor kit or
-- spikes).
local ME_UP, ENCH_ONLY = "meUp", "enchOnly"
local Ench = A.Enchant
-- Your own record's sections that change the alt answers (core's
-- FG_ALTS_CHANGED for you): gear, level, professions.
local OWN_CHANGES = { equip = true, level = true, prof = true, profs = true, skills = true, gear = true, stats = true }
-- Sections that change who can be mailed at all, or who is listed: the
-- "any of my characters" roster is read again.
local ROSTER_CHANGES = { rules = true, forgotten = true, replaced = true, renamed = true, linked = true, all = true }
-- An alt's sections that never change its gear, level, professions or
-- stats (A.ALT_NOT_GEAR, Core.lua): the dots, recipe tags and DE answers
-- stay. Anything else forgets that alt's answers, to be safe.
local NOT_GEAR = A.ALT_NOT_GEAR or {}

local function optionOffered(f)
    local groups = AH.GetFilterGroups and AH.GetFilterGroups()
    if not groups then return true end
    for _, group in ipairs(groups) do
        for _, g in ipairs(group.filters or {}) do if g == f then return true end end
    end
    return false
end

---------------------------------------------------------------- The view

local View = {}
A.BrowseView = View   -- (tests)

local function build(parent)
    local v = setmetatable({ parent = parent, expanded = {}, rows = {}, upgradeCache = {}, deCache = {},
        altCells = {}, altLinkCells = {}, altUse = {}, haveCache = {} }, { __index = View })
    v:BuildBar()
    v:BuildCategories()
    v:BuildResults()
    v:Wire()
    return v
end

------------------------------------------------------------- Filter bar

function View:BuildBar()
    local p, s = self.parent, state()
    local bar = F.NewFrame("Frame", nil, p)
    bar:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, 0)
    bar:SetHeight(32)
    self.bar = bar

    local search = W:SearchBox(bar, { placeholder = "Search the auction house",
        onEnter = function() self:Search() end })
    search:SetPoint("LEFT", bar, "LEFT", 0, 0)
    -- Blizzard's search box is drawn 24 px tall.
    search:SetSize(230, A.BLIZZ and 24 or 30)
    self.searchBox = search

    local lvl = Kit.Caption(bar, "LEVEL", 9)
    lvl:SetPoint("LEFT", search, "RIGHT", 10, 0)
    local minL = Kit.Input(bar, { width = 42, numeric = true, maxLetters = 3, justify = "CENTER",
        onChange = function(t) state().minLevel = tonumber(t) end, onEnter = function() self:Search() end })
    minL:SetPoint("LEFT", lvl, "RIGHT", 6, 0)
    minL:SetText(s.minLevel and tostring(s.minLevel) or "")
    local dash = M:Label(bar, "-", "body", 13, M.color.textDim)
    dash:SetPoint("LEFT", minL, "RIGHT", 4, 0)
    local maxL = Kit.Input(bar, { width = 42, numeric = true, maxLetters = 3, justify = "CENTER",
        onChange = function(t) state().maxLevel = tonumber(t) end, onEnter = function() self:Search() end })
    maxL:SetPoint("LEFT", dash, "RIGHT", 4, 0)
    maxL:SetText(s.maxLevel and tostring(s.maxLevel) or "")
    minL.nextBox = maxL
    self.minL, self.maxL = minL, maxL

    local rarity = Kit.Multi(bar, {
        width = 128,
        text = function()
            local n, only = 0, nil
            for f, on in pairs(state().qualities) do if on then n = n + 1; only = f end end
            if n == 0 then return "Rarity: all" end
            if n == 1 then return M.qualityNames[only - F_POOR] or "Rarity: 1" end
            return "Rarity: " .. n
        end,
        items = function()
            local out = {}
            for _, f in ipairs(rarityFilters()) do
                local q = f - F_POOR
                out[#out + 1] = { key = f, name = M.qualityNames[q] or ("Quality " .. q),
                    color = M.quality[q], checked = state().qualities[f] and true or false }
            end
            return out
        end,
        onToggle = function(f, on) state().qualities[f] = on or nil end,
        actions = {
            { "ALL", function() for _, f in ipairs(rarityFilters()) do state().qualities[f] = true end end },
            { "NONE", function() wipe(state().qualities) end },
        },
    })
    rarity:SetPoint("LEFT", maxL, "RIGHT", 10, 0)
    W.AttachTooltip(rarity, "Rarity", "Nothing checked searches every rarity.")

    local optSpec = {
        width = 128, listWidth = 210,
        text = function()
            local n = 0
            for f, on in pairs(state().options) do
                if on and type(f) == "number" then n = n + 1 end
            end
            -- (Ours counts only while it's offered.)
            if state().anyAlt and View.AnyAltOn() then n = n + 1 end
            if state().meUp then n = n + 1 end
            if state().enchOnly then n = n + 1 end
            return n == 0 and "Filters" or ("Filters: " .. n)
        end,
        items = function()
            local out = {}
            -- Shopping for an alt: Usable and Upgrades are about that alt.
            local short = self.target and A.ShopFor and A.ShopFor:ShortName(self.target)
            for _, o in ipairs(OPTIONS) do
                if optionOffered(o[1]) then
                    local name = o[2]
                    if short and o[1] == F_USABLE then name = "Usable by " .. short .. " only"
                    elseif short and o[1] == F_UPGRADES then name = "Upgrades for " .. short .. " only" end
                    out[#out + 1] = { key = o[1], name = name, checked = state().options[o[1]] and true or false }
                end
            end
            -- Checked here, never sent to the server (AH-06; 2.8.13).
            -- Shopping for an alt: it means that alt (SkullCandyEdit 11-24).
            out[#out + 1] = { key = ME_UP,
                name = short and ("Upgrades for " .. short .. " (shopping for)") or "Upgrades for me (this character)",
                checked = state().meUp and true or false }
            if View.AnyAltOn() then
                out[#out + 1] = { key = ANY_ALT, name = "Upgrades for any of my characters",
                    checked = state().anyAlt and true or false }
            end
            out[#out + 1] = { key = ENCH_ONLY, name = "Enchanted only",
                checked = state().enchOnly and true or false }
            return out
        end,
        onToggle = function(f, on)
            if f == ANY_ALT then state().anyAlt = on or nil
            elseif f == ME_UP then state().meUp = on or nil
            elseif f == ENCH_ONLY then state().enchOnly = on or nil
            else state().options[f] = on or nil end
        end,
        actions = { { "CLEAR", function()
            wipe(state().options)
            local st = state()
            st.anyAlt, st.meUp, st.enchOnly = nil, nil, nil
        end } },
    }
    local options = Kit.Multi(bar, optSpec)
    self.filterSpec = optSpec   -- (tests)
    options:SetPoint("LEFT", rarity, "RIGHT", 8, 0)

    local suffix = Kit.Multi(bar, {
        width = 140, listWidth = 220,
        -- SkullCandyEdit (11-07): "Hide these" leaves plain items and every
        -- other suffix in the list and drops only the ones you never want
        -- ("of Fire Protection"), so the filter can stay on. The choice is
        -- kept with the picks (suffixState().mode, nil = show only).
        text = function()
            local n, only = 0, nil
            for name, on in pairs(suffixState().picks) do if on then n = n + 1; only = name end end
            local hide = suffixState().mode == "hide"
            if n == 0 then return "Suffix: any" end
            if hide then return n == 1 and ("Hide: " .. only) or ("Hiding " .. n .. " suffixes") end
            if n == 1 then return only end
            return "Suffixes: " .. n
        end,
        items = function()
            local hide = suffixState().mode == "hide"
            local out = {
                { header = true, name = "THE PICKED SUFFIXES" },
                { key = SUFFIX_SHOW, name = "Show only these", checked = not hide },
                { key = SUFFIX_HIDE, name = "Hide these (show everything else)", checked = hide },
                { divider = true },
            }
            for _, name in ipairs(SUFFIXES) do
                out[#out + 1] = { key = name, name = name, checked = suffixState().picks[name] and true or false }
            end
            return out
        end,
        onToggle = function(name, on)
            if name == nil then return end
            if name == SUFFIX_SHOW then
                suffixState().mode = nil
            elseif name == SUFFIX_HIDE then
                suffixState().mode = "hide"
            else
                suffixState().picks[name] = on or nil
            end
            self:ApplyFilter()
        end,
        actions = { { "CLEAR", function() wipe(suffixState().picks) self:ApplyFilter() end } },
    })
    suffix:SetPoint("LEFT", options, "RIGHT", 8, 0)
    W.AttachTooltip(suffix, "Random suffix",
        "Pick suffixes like \"of the Bear\", then either show only items with them or hide them and see everything else (plain items too) - the choice is at the top of the list. Hidden suffixes stay hidden on all your characters, through RESET and item searches; CLEAR in the list shows everything again.")

    local go = W:Button(bar, "SEARCH", "primary", 86, 30)
    go:SetPoint("LEFT", suffix, "RIGHT", 10, 0)
    go:SetScript("OnClick", function() self:Search() end)

    local reset = W:Button(bar, "RESET", "ghost", 66, 30)
    reset:SetPoint("LEFT", go, "RIGHT", 6, 0)
    reset:SetScript("OnClick", function()
        self:ClearFilters()
        self.searchBox:SetText("")
    end)
    W.AttachTooltip(reset, "Reset filters", "Clears the search text, level range, rarity, filters, suffixes and category.")
    self.resetBtn = reset   -- (tests: the row's right end)
    self.multis = { rarity, options, suffix }
end

------------------------------------------------------------ Categories

function View:BuildCategories()
    local p = self.parent
    -- FAVORITES (CurseForge 11-15): every item you starred, in one search.
    -- At the top of the categories, as wide as they are (Parzival round 9:
    -- at the end of the search row it ran past the window's right edge).
    local favs = W:Button(p, "FAVORITES", "ghost", Kit.Sz(176), 26)
    favs:SetPoint("TOPLEFT", self.bar, "BOTTOMLEFT", 0, -8)
    favs:SetScript("OnClick", function() self:SearchFavorites() end)
    W.AttachTooltip(favs, "Your favorites",
        "Shows every item you starred, with its lowest price. Star an item with the star on the bar at the bottom once it's open. "
        .. "It's the game's own favorites list, so the stars you set in Blizzard's auction window show here too.")
    self.favsBtn = favs
    local list = Kit.List(p, {
        rowHeight = Kit.Sz(24),
        build = function(row)
            row.text = Kit.Label(row, "", "body", 13, M.color.text)
            row.text:SetPoint("LEFT", row, "LEFT", 8, 0)
            row.text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            row.text:SetJustifyH("LEFT")
            row.text:SetWordWrap(false)
            row:SetScript("OnClick", function(r) self:ClickCategory(r.item) end)
        end,
        update = function(row, node)
            row.text:SetPoint("LEFT", row, "LEFT", 8 + node.depth * Kit.Sz(12), 0)
            row.text:SetText(node.cat.name)
            local selected = node.path == self.selectedPath
            if A.BLIZZ then
                -- Like Blizzard's category list: groups gold, the rest
                -- and the picked one white.
                row.text:SetTextColor(unpackColor((node.depth == 0 and not selected) and M.color.title
                    or M.color.text))
            else
                row.text:SetTextColor(unpackColor(selected and M.color.textBright
                    or (node.depth == 0 and M.color.text or M.color.textMuted)))
            end
            row.sel:SetShown(selected)
        end,
    })
    list:SetPoint("TOPLEFT", favs, "BOTTOMLEFT", 0, -6)
    list:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)
    list:SetWidth(Kit.Sz(176))
    self.catList = list
end

local function skipCategory(cat)
    return cat.HasFlag and (cat:HasFlag("WOW_TOKEN_FLAG") or cat:HasFlag("WOW_TOKEN"))
end

function View:RefreshCategories()
    local out = {}
    local cats = _G.AuctionCategories or {}
    local function add(list, depth, prefix)
        for i, cat in ipairs(list or {}) do
            if not skipCategory(cat) then
                local path = prefix and (prefix .. "." .. i) or tostring(i)
                out[#out + 1] = { cat = cat, depth = depth, path = path }
                if depth < 2 and self.expanded[path] then add(cat.subCategories, depth + 1, path) end
            end
        end
    end
    add(cats, 0, nil)
    self.catList:SetItems(out, true)
end

function View:ClickCategory(node)
    if not node then return end
    if self.selectedPath == node.path then
        -- Clicking the selected category again unselects it and folds it.
        self.selectedPath, self.category = nil, nil
        self.expanded[node.path] = nil
    else
        self.selectedPath, self.category = node.path, node.cat
        if node.cat.subCategories then self.expanded[node.path] = true end
    end
    self:RefreshCategories()
    self:Search()
end

--------------------------------------------------------------- Results

-- The results list's columns, left to right after NAME. NAME is always
-- there and takes whatever room the others leave. The rest can be hidden,
-- resized and moved: right-click the headings for the menu (font, font
-- size, which columns), drag a heading's left edge to size it, drag the
-- heading itself to move it. Widths are kept at the default text size
-- (12) and grow or shrink with the size picked.
local COLUMNS = {
    { key = "ilvl", title = "ILVL", menu = "Item level", width = 34, min = 24 },
    { key = "qty", title = "AVAILABLE", menu = "Available", width = 60, min = 36 },
    { key = "price", title = "PRICE", menu = "Price", width = 112, min = 56 },
    { key = "de", title = "DE", menu = "Disenchant value (DE)", width = 92, min = 56 },
    { key = "profit", title = "PROFIT", menu = "Disenchant profit", width = 76, min = 40 },
    { key = "profitpct", title = "PROFIT %", menu = "Disenchant profit %", width = 62, min = 40 },
    { key = "upgrade", title = "UPGRADE", menu = "Upgrade", width = 120, min = 56, justify = "CENTER" },
    -- 2.8.13 (SkullCandyEdit 11-22): the enchant a listing carries. Hidden
    -- until ticked in the headings' menu.
    { key = "enchant", title = "ENCHANT", menu = "Enchant", width = 110, min = 50, justify = "LEFT", hidden = true },
}
local COL_BY_KEY = {}
for _, c in ipairs(COLUMNS) do COL_BY_KEY[c.key] = c end

-- Room between columns, the least the names keep, the text sizes offered.
local GAP, NAME_MIN = 6, 100
local BASE_SIZE, SIZES = 12, { 10, 11, 12, 13, 14, 15, 16 }

-- The row's left side: the open / shut arrow, the icon, then the name
-- (a listing's name sits a little further in). Set by View:ReadLook for
-- the text size in use.
local ROW_H, ARROW_W, ICON_X, ICON_W, NAME_X, LISTING_X, MODE_W = 26, 10, 18, 20, 46, 58, 16
local BAR_H = 44

--- The column order: the saved one (unknown keys dropped), then any
--- column it doesn't name yet, at the end.
local function colOrder()
    local out, seen = {}, {}
    local saved = A.Get("browse.cols.order")
    if type(saved) == "string" then
        for k in saved:gmatch("[^,]+") do
            if COL_BY_KEY[k] and not seen[k] then
                out[#out + 1] = k
                seen[k] = true
            end
        end
    end
    for _, c in ipairs(COLUMNS) do
        if not seen[c.key] then out[#out + 1] = c.key end
    end
    return out
end

-- The disenchant columns (worked out together, from one spread per item).
local DE_COLS = { de = true, profit = true, profitpct = true }

--- Hidden from the menu? DE, PROFIT and PROFIT % also follow the old
--- Buying switch ("Disenchant value and profit in Browse") until they are
--- ticked here.
local function colHidden(key)
    local v = A.Get("browse.cols.hide_" .. key)
    if v ~= nil then return v and true or false end
    if DE_COLS[key] and A.Get("browse.deColumns", true) == false then return true end
    if COL_BY_KEY[key] and COL_BY_KEY[key].hidden then return true end
    return false
end

--- A column's width at the default text size (saved, or its default).
local function baseWidth(key)
    local c = COL_BY_KEY[key]
    local w = tonumber(A.Get("browse.cols.w_" .. key))
    if not w then return c.width end
    return math.max(c.min, math.floor(w + 0.5))
end

------------------------------------------------------- Disenchant columns

-- DE: what the item disenchants into, as one number - LOW (a bad roll,
-- the default), AVG (over many) or HIGH (a lucky roll). The small L / A /
-- H button beside it switches all rows. PROFIT: that number less the
-- price: green for a profit, red for a loss. PROFIT %: that profit as a
-- share of the price (JackaMok, CurseForge 11-19), in the same colors.
local DE_MODES = { "low", "avg", "high" }
local DE_LETTER = { low = "L", avg = "A", high = "H" }
local DE_NAME = { low = "Low", avg = "Average", high = "High" }

--- Is any disenchant column wanted (so values are worked out)?
local function deOn() return not (colHidden("de") and colHidden("profit") and colHidden("profitpct")) end

--- The disenchant profit as a percent of the buy price, or nil without a
--- value or a price to buy it at.
local function profitPct(value, price)
    if not value or not price or price <= 0 then return nil end
    return (value - price) / price * 100
end

--- "+42%" / "-15%" / "0%" (whole percents, rounded away from 0 at .5;
--- past 10000% in thousands: "+12k%").
local function pctText(pct)
    if not pct then return "" end
    local a = math.floor(math.abs(pct) + 0.5)
    if a == 0 then return "0%" end
    local sign = pct < 0 and "-" or "+"
    if a >= 10000 then return sign .. math.floor(a / 1000) .. "k%" end
    return sign .. a .. "%"
end
View.ProfitPct, View.PctText = profitPct, pctText   -- (tests)
local function deMode()
    local m = A.Get("browse.deMode", "low")
    return DE_LETTER[m] and m or "low"
end

local function nextDeMode()
    local cur = deMode()
    for i, m in ipairs(DE_MODES) do
        if m == cur then return DE_MODES[i % #DE_MODES + 1] end
    end
    return "low"
end

--- The spread for a result row, cached per search (prices don't move
--- while you look). false when it can't be disenchanted.
local function spreadFor(view, item)
    local id = A.KeyId(item.key)
    local hit = view.deCache[id]
    if hit ~= nil then return hit or nil end
    local link = A.ListingLink(item.key) or A.LinkFromKey(item.key)
    if not link and not F.API.GetItemInfo(item.key.itemID) then return nil end
    local s = A.Market:DisenchantSpread(item.key.itemID, link)
    -- Remember a miss only once the item's info has loaded.
    if s or F.API.GetItemInfo(link or item.key.itemID) then view.deCache[id] = s or false end
    return s
end

-- A small lock before a DE value nobody of yours can get.
local LOCK = "|TInterface\\LFGFrame\\UI-LFG-ICON-LOCK:11:11:0:0|t "

local function profitColor(profit)
    if profit > 0 then return M.color.green end
    if profit < 0 then return M.color.danger end
    return M.color.textDim
end

--- The tooltip's "Profit: +X (+Y%) of the buy price" line for a value and
--- price, colored for a gain or a loss; nil without both.
local function profitTipLine(value, price)
    local pct = profitPct(value, price)
    if not pct then return nil end
    local p = value - price
    local cc = p > 0 and A.ccRole("green") or p < 0 and A.ccRole("danger") or A.ccRole("textDim")
    return "Profit: " .. cc .. (p < 0 and "-" or "+") .. A.MoneyPlain(math.abs(p))
        .. " (" .. pctText(pct) .. ")|r of the buy price"
end
View.ProfitTipLine = profitTipLine   -- (tests)

--- The tooltip for the DE / PROFIT cells: all three numbers and what's
--- behind them.
local function deTooltip(owner, s, price, who)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    Kit.TipLine("Disenchant value", "tipTitle")
    local cur = deMode()
    for _, m in ipairs(DE_MODES) do
        local v = s[m]
        local right = v and A.MoneyPlain(v) or "-"
        if v and price then
            local p = v - price
            right = right .. "   " .. (p >= 0 and (A.ccRole("green") .. "+") or A.ccRole("danger") .. "-")
                .. A.MoneyPlain(math.abs(p)) .. "|r"
        end
        local on = m == cur
        GameTooltip:AddDoubleLine((on and "> " or "   ") .. DE_NAME[m], right,
            on and 1 or 0.8, on and 1 or 0.8, on and 1 or 0.8, 0.9, 0.9, 0.9)
    end
    -- The value shown, as a share of the price (PROFIT %).
    local line = profitTipLine(s[cur], price)
    if line then GameTooltip:AddLine(line, 0.9, 0.9, 0.9) end
    GameTooltip:AddLine(" ")
    Kit.TipLine("One disenchant gives one of:", "tipMuted")
    for _, l in ipairs(s.lines or {}) do
        local name = F.API.GetItemInfo(l.itemID) or ("item " .. l.itemID)
        local qty = l.min == l.max and tostring(l.min) or (l.min .. "-" .. l.max)
        GameTooltip:AddDoubleLine(string.format("%d%%  %s x%s", l.chance, name, qty),
            l.each and (A.MoneyPlain(l.each) .. " each") or "no price yet", 0.85, 0.85, 0.85, 0.7, 0.7, 0.7)
    end
    if #(s.missing or {}) > 0 then
        Kit.TipLine("Not priced yet - left out until a scan sees them.", "tipNote", true)
    end
    -- Who can disenchant it (AH-14): you, your enchanter alts, or nobody.
    if who and who.text then
        GameTooltip:AddLine(" ")
        Kit.TipLine(who.text, who.nobody and "tipNote" or "tipBody", true)
    end
    GameTooltip:AddLine(" ")
    Kit.TipLine("L / A / H switches Low, Average and High for every row.", "tipHint", true)
    GameTooltip:Show()
end

----------------------------------------------------------- Text and font

--- The text size and font picked for the list (right-click the headings),
--- and every size that follows from them.
function View:ReadLook()
    local size = math.floor(tonumber(A.Get("browse.textSize", BASE_SIZE)) or BASE_SIZE)
    size = math.max(SIZES[1], math.min(SIZES[#SIZES], size))
    local name = A.Get("browse.font")
    local path = type(name) == "string" and M.Fetch and M:Fetch("font", name) or nil
    if size == self.fsize and path == self.fontPath then return false end
    self.fsize, self.factor, self.fontPath = size, size / BASE_SIZE, path
    local function sz(n) return math.floor(n * self.factor + 0.5) end
    ROW_H, ARROW_W, ICON_W, MODE_W = sz(26), sz(10), sz(20), sz(16)
    ICON_X = 4 + ARROW_W + 4
    NAME_X = ICON_X + ICON_W + 8
    LISTING_X = NAME_X + 12
    return true
end

--- A size at the list's text size.
function View:Sz(n) return math.floor(n * (self.factor or 1) + 0.5) end

--- A row's text in the skin's font for its role, or in the font picked.
function View:SetFont(fs, role, size)
    M:ApplyFont(fs, role, size)
    if self.fontPath then
        local _, got, flags = fs:GetFont()
        pcall(fs.SetFont, fs, self.fontPath, got or size, flags or "")
    end
end

------------------------------------------------------------ Column layout

--- How far in from the list's right edge the rows end (the scroll
--- gutter): the headings line up with the cells.
function View:Gutter()
    local col = self.resultList and self.resultList.scrollColumn
    return (col and col:GetWidth()) or 11
end

--- Work out which columns show, how wide and where, and lay out the
--- headings. Rows pick it up as they redraw (View:LayoutRow).
function View:LayoutColumns()
    self:ReadLook()
    local hideEmpty = A.Get("browse.hideEmpty", true)
    local order = colOrder()
    self.order = order
    self.colOn, self.colW, self.colX = {}, {}, {}
    local shown = {}
    for _, k in ipairs(order) do
        local on = not colHidden(k)
        if on and hideEmpty and self.hasValue and not self.hasValue[k] then on = false end
        self.colOn[k] = on
        if on then shown[#shown + 1] = k end
    end
    local sum = 0
    for _, k in ipairs(shown) do
        local w = (self.resizing and self.resizing.key == k) and self.resizing.w or self:Sz(baseWidth(k))
        self.colW[k] = w
        sum = sum + w
    end
    -- Too wide for the window (a big text size): every column gives a
    -- little, so the names keep their room.
    local g = self:Gutter()
    local rowW = (self.head:GetWidth() or 0) - 4 - g
    local room = rowW - NAME_X - NAME_MIN - #shown * GAP
    if rowW > 0 and room > 0 and sum > room and not self.resizing then
        local f = room / sum
        for _, k in ipairs(shown) do
            self.colW[k] = math.max(self:Sz(COL_BY_KEY[k].min), math.floor(self.colW[k] * f))
        end
    end
    local x = 0
    for i = #shown, 1, -1 do
        local k = shown[i]
        self.colX[k] = x
        x = x + self.colW[k] + GAP
    end
    self.nameRight = x
    self.shown = shown

    for _, c in ipairs(COLUMNS) do
        local h = self.headers[c.key]
        local on = self.colOn[c.key]
        h:SetShown(on)
        if on then
            h:ClearAllPoints()
            h:SetWidth(self.colW[c.key])
            h:SetPoint("RIGHT", self.head, "RIGHT", -(g + self.colX[c.key]), 0)
        end
    end
    self.hName:ClearAllPoints()
    self.hName:SetPoint("LEFT", self.head, "LEFT", NAME_X + 2, 0)
    self.hName:SetPoint("RIGHT", self.head, "RIGHT", -(g + self.nameRight), 0)

    self.layoutGen = (self.layoutGen or 0) + 1
    local list = self.resultList
    if list then
        if list.SetRowHeight and list.RowHeight and list:RowHeight() ~= ROW_H then
            list:SetRowHeight(ROW_H)   -- redraws
        else
            list:Refresh()
        end
    end
end

--- The cells of one row, placed and sized for the layout in use (only
--- when it changed since the row was last drawn).
function View:LayoutRow(row)
    if row.fgGen == self.layoutGen then return end
    row.fgGen = self.layoutGen
    local n = self.fsize or BASE_SIZE
    self:SetFont(row.name, "body", n + 1)
    for _, fs in ipairs({ row.up, row.profitPct, row.profit, row.de, row.price, row.qty, row.ilvl, row.ench }) do
        self:SetFont(fs, "mono", n)
    end
    self:SetFont(row.deMode.text, "mono", math.max(8, n - 2))
    row.icon:SetSize(ICON_W, ICON_W)
    row.icon:ClearAllPoints()
    row.icon:SetPoint("LEFT", row, "LEFT", ICON_X, 0)
    row.arrow:SetSize(ARROW_W, ARROW_W)
    row.deMode:SetSize(MODE_W, MODE_W)

    local cells = { ilvl = row.ilvl, qty = row.qty, price = row.price, profit = row.profit,
        profitpct = row.profitPct, upgrade = row.up, enchant = row.ench }
    for key, fs in pairs(cells) do
        local on = self.colOn[key]
        fs:ClearAllPoints()
        if on then
            fs:SetPoint("RIGHT", row, "RIGHT", -self.colX[key], 0)
            fs:SetWidth(self.colW[key])
        end
        -- (PROFIT and PROFIT % show or hide in View:UpdateDe.)
        if key ~= "profit" and key ~= "profitpct" then fs:SetShown(on) end
    end
    -- DE: the value, then the L / A / H switch at the column's right.
    row.deMode:ClearAllPoints()
    row.de:ClearAllPoints()
    if self.colOn.de then
        row.deMode:SetPoint("RIGHT", row, "RIGHT", -self.colX.de, 0)
        row.de:SetPoint("RIGHT", row.deMode, "LEFT", -3, 0)
        row.de:SetWidth(math.max(1, self.colW.de - MODE_W - 3))
    end
    row.name:SetPoint("RIGHT", row, "RIGHT", -self.nameRight, 0)
end

--- Which columns have anything to show for these results (Hide empty
--- columns). Kept while a new search has nothing back yet, so the
--- headings don't jump about.
function View:CheckEmpty(items)
    if not A.Get("browse.hideEmpty", true) then
        if self.hasValue then
            self.hasValue = nil
            self:LayoutColumns()
        end
        return
    end
    if #items == 0 then return end
    local has = { qty = true, price = true }
    local wantDe = deOn()
    for _, item in ipairs(items) do
        if not has.ilvl and (item.key.itemLevel or 0) > 0 then has.ilvl = true end
        if not has.upgrade then
            if self:Varies(item) then
                has.upgrade = true
            elseif self.target then
                local res = self:AltCell(item, A.KeyInfo(item.key))
                if res and not res.pending then has.upgrade = true end
            elseif self:Deltas(item, A.KeyInfo(item.key)) then
                has.upgrade = true
            elseif self:RecipeTag(item) then
                has.upgrade = true
            end
        end
        if wantDe and not has.de and spreadFor(self, item) then
            has.de, has.profit, has.profitpct = true, true, true
        end
        if not has.enchant and Ench and Ench.GroupLabel(item.key) then has.enchant = true end
        if has.ilvl and has.upgrade and has.enchant and (has.de or not wantDe) then break end
    end
    local old = self.hasValue
    local same = old ~= nil
    if same then
        for _, c in ipairs(COLUMNS) do
            if (old[c.key] or false) ~= (has[c.key] or false) then same = false break end
        end
    end
    if same then return end
    self.hasValue = has
    self:LayoutColumns()
end

---------------------------------------------------------- Heading menu

--- The fonts to pick from: the skin's own first, then every font by
--- style (a style's fonts open beside it), each name in its own font.
--- An older core opens one level only: then one long list.
function View:FontItems()
    if not (M.MediaList and M.Fetch) then return nil end
    local cur = A.Get("browse.font")
    local out = { { text = "Default (the skin's)", selected = cur == nil, fn = function() A.Set("browse.font", nil) end } }
    local names = M:MediaList("font")
    table.sort(names)
    local function item(name)
        return { text = name, font = M:Fetch("font", name), selected = name == cur,
            fn = function() A.Set("browse.font", name) end }
    end
    if not ((W.MENU_DEPTH or 1) >= 2 and M.FontCategory and M.FONT_CATEGORIES) then
        for _, name in ipairs(names) do out[#out + 1] = item(name) end
        return out
    end
    local groups, cats = {}, {}
    for _, name in ipairs(names) do
        local cat = M:FontCategory(name)
        if not groups[cat] then
            groups[cat] = {}
            cats[#cats + 1] = cat
        end
        table.insert(groups[cat], item(name))
    end
    local rank = {}
    for i, cat in ipairs(M.FONT_CATEGORIES) do rank[cat] = i end
    table.sort(cats, function(a, b)
        local ra, rb = rank[a] or 1000, rank[b] or 1000
        if ra ~= rb then return ra < rb end
        return a < b
    end)
    for _, cat in ipairs(cats) do
        local list = groups[cat]
        local holds = false
        for _, it in ipairs(list) do if it.selected then holds = true end end
        out[#out + 1] = { text = cat, meta = tostring(#list), selected = holds, children = list }
    end
    return out
end

function View:MenuItems()
    local items = {}
    local fonts = self:FontItems()
    if fonts then
        items[#items + 1] = { text = "Font", meta = A.Get("browse.font") or "Default", children = fonts }
    end
    local cur = self.fsize or BASE_SIZE
    local sizes = {}
    for _, n in ipairs(SIZES) do
        sizes[#sizes + 1] = { text = n == BASE_SIZE and (n .. "  (default)") or tostring(n), selected = n == cur,
            fn = function() A.Set("browse.textSize", n) end }
    end
    items[#items + 1] = { text = "Font size", meta = tostring(cur), children = sizes }
    items[#items + 1] = { divider = true }
    items[#items + 1] = { header = true, text = "COLUMNS" }
    items[#items + 1] = { text = "Name", checked = true, disabled = true }
    for _, k in ipairs(colOrder()) do
        local c = COL_BY_KEY[k]
        local hidden = colHidden(k)
        -- Ticked but not showing: nothing in it for these results.
        local empty = not hidden and self.colOn and self.colOn[k] == false
        items[#items + 1] = { text = c.menu, checked = not hidden, meta = empty and "empty" or nil,
            fn = function(on) A.Set("browse.cols.hide_" .. k, not on) end }
    end
    items[#items + 1] = { divider = true }
    items[#items + 1] = { text = "Hide empty columns", checked = A.Get("browse.hideEmpty", true) and true or false,
        fn = function(on) A.Set("browse.hideEmpty", on and true or false) end }
    items[#items + 1] = { text = "Reset columns", fn = function() self:ResetColumns() end }
    return items
end

function View:OpenMenu()
    if not W.Menu then return end
    W:Menu(nil, function() return self:MenuItems() end, {
        title = "Browse list",
        subtitle = "Drag a heading to move it, its left edge to size it",
        width = 220, autoHide = 1.5,
    })
end

--- Columns back as they came: all shown, default widths and order.
function View:ResetColumns()
    A.Set("browse.cols.order", nil)
    for _, c in ipairs(COLUMNS) do
        A.Set("browse.cols.hide_" .. c.key, nil)
        A.Set("browse.cols.w_" .. c.key, nil)
    end
    self:LayoutColumns()
end

------------------------------------------------- Resizing and moving

local function cursorX(frame)
    local x = GetCursorPosition()
    return (x or 0) / ((frame and frame:GetEffectiveScale()) or 1)
end

--- Drag a heading's left edge: that column gets wider or narrower (the
--- names give or take the room). Saved when the button goes up.
function View:StartResize(key)
    local g = self:Gutter()
    local rowW = (self.head:GetWidth() or 0) - 4 - g
    local w = self.colW[key] or self:Sz(baseWidth(key))
    local nameW = rowW - NAME_X - self.nameRight
    self.resizing = { key = key, w = w, from = w, x = cursorX(self.head),
        max = w + math.max(0, nameW - NAME_MIN), min = self:Sz(COL_BY_KEY[key].min) }
    self.head:SetScript("OnUpdate", function()
        local r = self.resizing
        if not r then return end
        if not IsMouseButtonDown("LeftButton") then self:StopResize() return end
        local want = math.floor(r.from + (r.x - cursorX(self.head)) + 0.5)
        want = math.max(r.min, math.min(r.max, want))
        if want ~= r.w then
            r.w = want
            self:LayoutColumns()
        end
    end)
end

function View:StopResize()
    local r = self.resizing
    self.head:SetScript("OnUpdate", nil)
    if not r then return end
    self.resizing = nil
    if r.w ~= r.from then
        A.Set("browse.cols.w_" .. r.key, math.floor(r.w / (self.factor or 1) + 0.5))
    end
    self:LayoutColumns()
end

--- Where a dragged heading would go: before which shown column (nil =
--- last), and the x of that gap from the heading strip's left.
function View:DropSpot(key)
    local left = self.head:GetLeft() or 0
    local cx = cursorX(self.head) - left
    local headW = self.head:GetWidth() or 0
    local g = self:Gutter()
    for _, k in ipairs(self.shown or {}) do
        local right = headW - g - self.colX[k]
        local l = right - self.colW[k]
        if cx < (l + right) / 2 then
            if k == key then return k, l - GAP / 2 end
            return k, l - GAP / 2
        end
    end
    return nil, headW - g + 2
end

function View:StartMove(key)
    if not self.marker then
        local m = self.head:CreateTexture(nil, "OVERLAY")
        m:SetTexture(M.texture.blank)
        m:SetVertexColor(unpackColor(M.color.accent))
        m:SetWidth(2)
        self.marker = m
    end
    self.moving = key
    self.headers[key]:SetAlpha(0.45)
    self.head:SetScript("OnUpdate", function()
        if not self.moving then return end
        if not IsMouseButtonDown("LeftButton") then self:StopMove() return end
        local _, x = self:DropSpot(key)
        self.marker:ClearAllPoints()
        self.marker:SetPoint("TOP", self.head, "TOPLEFT", x, 2)
        self.marker:SetPoint("BOTTOM", self.head, "BOTTOMLEFT", x, -2)
        self.marker:Show()
    end)
end

function View:StopMove()
    local key = self.moving
    self.head:SetScript("OnUpdate", nil)
    if self.marker then self.marker:Hide() end
    if not key then return end
    self.moving = nil
    self.headers[key]:SetAlpha(1)
    local before = self:DropSpot(key)
    if before == key then return end
    local order = {}
    for _, k in ipairs(colOrder()) do
        if k ~= key then order[#order + 1] = k end
    end
    local at = #order + 1
    if before then
        for i, k in ipairs(order) do
            if k == before then at = i break end
        end
    end
    table.insert(order, at, key)
    A.Set("browse.cols.order", table.concat(order, ","))
    self:LayoutColumns()
end

------------------------------------------------------------- The list

function View:BuildResults()
    local p = self.parent
    self:ReadLook()

    local head = F.NewFrame("Frame", nil, p)
    -- (Level with the categories' top, FAVORITES included.)
    head:SetPoint("TOPLEFT", self.favsBtn or self.catList, "TOPRIGHT", 8, 0)
    head:SetPoint("RIGHT", p, "RIGHT", 0, 0)
    head:SetHeight(22)
    -- A right-click anywhere on the headings opens the menu.
    head:EnableMouse(true)
    head:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then self:OpenMenu() end
    end)
    head:SetScript("OnSizeChanged", function() if self.colOn then self:LayoutColumns() end end)
    self.head = head
    self.headers = {}

    local function header(text, sortKey, justify)
        local b = F.NewFrame("Button", nil, head)
        b:SetHeight(22)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b.text = Kit.Caption(b, text, 10)
        b.text:SetAllPoints(b)
        b.text:SetJustifyH(justify or "RIGHT")
        b:SetScript("OnMouseDown", function() b.moved = nil end)
        b:SetScript("OnClick", function(_, button)
            if button == "RightButton" then self:OpenMenu() return end
            if b.moved then b.moved = nil return end
            self:SortBy(sortKey)
        end)
        -- Hover: the accent (ForeverForge) or white on the gold (Blizzard).
        local hover = A.BLIZZ and M.color.text or M.color.accent
        b:SetScript("OnEnter", function() b.text:SetTextColor(unpackColor(hover)) end)
        b:SetScript("OnLeave", function() b.text:SetTextColor(unpackColor(Kit.CaptionColor())) end)
        return b
    end

    for _, c in ipairs(COLUMNS) do
        local b = header(c.title, c.key, c.justify)
        self.headers[c.key] = b
        -- Drag the heading to move the column.
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", function()
            b.moved = true
            self:StartMove(c.key)
        end)
        b:SetScript("OnDragStop", function() self:StopMove() end)
        -- Its left edge sizes it: a thin line lights up under the pointer.
        local grip = F.NewFrame("Button", nil, b)
        grip:EnableMouse(true)
        grip:SetWidth(8)
        grip:SetPoint("TOP", b, "TOPLEFT", -GAP / 2, 0)
        grip:SetPoint("BOTTOM", b, "BOTTOMLEFT", -GAP / 2, 0)
        grip:SetFrameLevel(b:GetFrameLevel() + 5)
        grip.line = grip:CreateTexture(nil, "OVERLAY")
        grip.line:SetTexture(M.texture.blank)
        grip.line:SetVertexColor(unpackColor(M.color.accent))
        grip.line:SetWidth(2)
        grip.line:SetPoint("TOP", grip, "TOP", 0, -3)
        grip.line:SetPoint("BOTTOM", grip, "BOTTOM", 0, 3)
        grip.line:Hide()
        grip:SetScript("OnEnter", function() grip.line:Show() end)
        grip:SetScript("OnLeave", function() if not self.resizing then grip.line:Hide() end end)
        grip:SetScript("OnMouseDown", function(_, button)
            if button == "LeftButton" then self:StartResize(c.key) end
        end)
        grip:SetScript("OnMouseUp", function()
            self:StopResize()
            if not grip:IsMouseOver() then grip.line:Hide() end
        end)
    end
    local hProfit, hDe, hPct = self.headers.profit, self.headers.de, self.headers.profitpct
    for _, h in ipairs({ hProfit, hDe, hPct }) do
        h:HookScript("OnEnter", function(b)
            GameTooltip:SetOwner(b, "ANCHOR_TOP")
            Kit.TipLine(b == hDe and "Disenchant value" or b == hPct and "Disenchant profit %"
                or "Disenchant profit", "tipTitle")
            Kit.TipLine(b == hDe
                and "What it disenchants into, priced from your scans. The letter beside each value is the one shown: L = a bad roll (Low), A = Average over many, H = a lucky roll (High). Click a letter to switch every row."
                or b == hPct and "The disenchant profit as a share of the price: +50% means it disenchants into half as much again as it costs, -20% loses a fifth. Green for a profit, red for a loss."
                or "The disenchant value shown, less the price: green for a profit, red for a loss.",
                "tipBody", true)
            Kit.TipLine("Right-click the headings to hide or show columns.", "tipNote", true)
            GameTooltip:Show()
        end)
        h:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end
    self.hProfit, self.hDe, self.hPrice, self.hUp = hProfit, hDe, self.headers.price, self.headers.upgrade
    self.upHeader = self.headers.upgrade
    self.upHeader:HookScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        if self.target then
            self:AltHeaderTip()
            return
        end
        Kit.TipLine("Upgrade", "tipTitle")
        Kit.TipLine("How each item compares with what you wear, on your three stats (Core \194\187 Upgrades). Click to sort by the first stat; click again for the next one. The lit stat is the one sorted by.", "tipBody", true)
        Kit.TipLine("Gear with a random suffix (\"of the Bear\") comes in different rolls: once you've pointed at or opened a line, it shows the real stats - as a range (\"+2~+6\") when its listings differ. Before that it says \"varies - open\".", "tipNote", true)
        Kit.TipLine("Right-click the headings to hide or show columns.", "tipNote", true)
        GameTooltip:Show()
    end)
    self.upHeader:HookScript("OnLeave", function() GameTooltip:Hide() end)
    local hEnch = self.headers.enchant
    hEnch:HookScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        Kit.TipLine("Enchant", "tipTitle")
        Kit.TipLine("A permanent enchant, armor kit or spikes the gear on sale already carries - often listed at the plain price. Click to sort: enchanted first.", "tipBody", true)
        Kit.TipLine("An item's listings are looked up quietly after a search while this column or the \"Enchanted only\" filter is on (up to " .. View.ENCH_MAX .. " lines a search, from the server's 100 item searches a minute; they wait while the sniper runs). Opening or pointing at a line also tells.", "tipNote", true)
        Kit.TipLine("Right-click the headings to hide or show columns.", "tipNote", true)
        GameTooltip:Show()
    end)
    hEnch:HookScript("OnLeave", function() GameTooltip:Hide() end)
    local hName = header("NAME", "name", "LEFT")
    self.hName = hName

    local list = Kit.List(p, {
        rowHeight = ROW_H,
        build = function(row)
            row.icon = Kit.Icon(row, ICON_W)
            row.icon:SetPoint("LEFT", row, "LEFT", ICON_X, 0)
            row.icon:EnableMouse(false)
            row.arrow = row:CreateTexture(nil, "OVERLAY")
            row.arrow:SetSize(ARROW_W, ARROW_W)
            -- Inside the row: hung off the icon it poked out past the list's edge.
            row.arrow:SetPoint("LEFT", row, "LEFT", 4, 0)
            row.up = M:Label(row, "", "mono", 12, M.color.text)
            row.up:SetJustifyH("CENTER")
            row.profit = M:Label(row, "", "mono", 12, M.color.text)
            row.profit:SetJustifyH("RIGHT")
            row.profitPct = M:Label(row, "", "mono", 12, M.color.text)
            row.profitPct:SetJustifyH("RIGHT")
            -- DE value, then the L / A / H switch at its right.
            row.deMode = F.NewFrame("Button", nil, row)
            row.deMode:SetSize(MODE_W, MODE_W)
            row.deMode.bg = row.deMode:CreateTexture(nil, "BACKGROUND")
            row.deMode.bg:SetAllPoints()
            row.deMode.bg:SetColorTexture(1, 1, 1, 0.08)
            row.deMode.text = M:Label(row.deMode, "", "mono", 10, M.color.textMuted)
            row.deMode.text:SetPoint("CENTER", 0, 0)
            row.deMode:SetScript("OnClick", function()
                A.Set("browse.deMode", nextDeMode())
                self.resultList:Refresh()
                if row.deMode:IsMouseOver() and row.spread then deTooltip(row.deMode, row.spread, row.item and row.item.minPrice, row.deWho) end
            end)
            row.deMode:SetScript("OnEnter", function(b)
                b.text:SetTextColor(unpackColor(A.BLIZZ and M.color.text or M.color.accent))
                if row.spread then deTooltip(b, row.spread, row.item and row.item.minPrice, row.deWho) end
            end)
            row.deMode:SetScript("OnLeave", function(b)
                b.text:SetTextColor(unpackColor(M.color.textMuted))
                GameTooltip:Hide()
            end)
            row.de = M:Label(row, "", "mono", 12, M.color.text)
            row.de:SetJustifyH("RIGHT")
            -- Hovering the DE, PROFIT or PROFIT % text shows the same breakdown.
            local function hover(target)
                local f = F.NewFrame("Frame", nil, row)
                f:SetAllPoints(target)
                f:EnableMouse(true)
                if f.SetMouseClickEnabled then f:SetMouseClickEnabled(false) end
                f:SetScript("OnEnter", function(b)
                    if row.spread then
                        deTooltip(b, row.spread, row.item and row.item.minPrice, row.deWho)
                    else
                        local enter = row:GetScript("OnEnter")
                        if enter then enter(row) end
                    end
                end)
                f:SetScript("OnLeave", function() GameTooltip:Hide() end)
                return f
            end
            row.deHover = hover(row.de)
            row.profitHover = hover(row.profit)
            row.profitPctHover = hover(row.profitPct)
            row.deMode:SetFrameLevel(row.deHover:GetFrameLevel() + 2)
            row.price = M:Label(row, "", "mono", 12, M.color.text)
            row.price:SetJustifyH("RIGHT")
            row.qty = M:Label(row, "", "mono", 12, M.color.textMuted)
            row.qty:SetJustifyH("RIGHT")
            row.ilvl = M:Label(row, "", "mono", 12, M.color.textMuted)
            row.ilvl:SetJustifyH("RIGHT")
            -- ENCHANT (2.8.13): green, cut short when it doesn't fit.
            row.ench = M:Label(row, "", "mono", 12, M.color.text)
            row.ench:SetJustifyH("LEFT")
            if row.ench.SetWordWrap then row.ench:SetWordWrap(false) end
            row.name = M:Label(row, "", "body", 13, M.color.text)
            row.name:SetPoint("LEFT", row, "LEFT", NAME_X, 0)
            row.name:SetJustifyH("LEFT")
            row.name:SetWordWrap(false)
            row:SetScript("OnClick", function(r, button)
                if button == "RightButton" or not r.item then return end
                -- Ctrl+click: try it on (Wohee 11-22); Shift+click: link in chat.
                if A.ModifiedItemClick(function()
                    return r.item.link or A.ListingLink(r.item.key) or A.LinkFromKey(r.item.key)
                end) then return end
                if r.item.listing then self:ClickListing(r.item) return end
                if IsModifiedClick and IsModifiedClick("CHATLINK") then
                    local link = A.LinkFromKey(r.item.key)
                    if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
                    return
                end
                self:Toggle(r.item)
            end)
            row:SetScript("OnDoubleClick", function(r)
                if r.item and r.item.listing then self:DoubleClickListing(r.item) end
            end)
            row:SetScript("OnEnter", function(r)
                if not r.item then return end
                if r.item.listing then
                    local key = self.selected and self.selected.key
                    if r.item.link or key then Kit.ItemTooltip(r, r.item.link, key, true) end
                    if self:AddEnchantLines(r, r.item) then GameTooltip:Show() end
                    if A.Get("buy.doubleClick", true) then
                        if not (r.item.link or key) then GameTooltip:SetOwner(r, "ANCHOR_RIGHT") end
                        Kit.TipLine(r.item.commodity and "Double-click: buy the quantity in the box, cheapest first."
                            or "Click to pick it, double-click to buy it.", "tipHint", true)
                        GameTooltip:Show()
                    end
                else
                    Kit.ItemTooltip(r, nil, r.item.key)
                    if self:AddAltLines(r.item) then GameTooltip:Show() end
                    if self:AddEnchantLines(r, r.item) then GameTooltip:Show() end
                    -- Random-suffix gear whose listings haven't been seen
                    -- yet: the game's group tooltip has no stats - say how
                    -- to see them.
                    local k = r.item.key
                    if k and (k.itemSuffix or 0) ~= 0 and not (A.ListingLink and A.ListingLink(k)) then
                        Kit.TipLine("Click it to see each listing with its stats.", "tipHint", true)
                        GameTooltip:Show()
                        -- Point at it a moment and its listings are fetched
                        -- quietly: the stats then show right in this tooltip
                        -- (Abe 11-13). Not while the sniper runs - it needs
                        -- the server's every answer.
                        local hoverKey = k
                        C_Timer.After(0.4, function()
                            if not (r:IsVisible() and r.item and r.item.key == hoverKey and GameTooltip:IsOwned(r)) then return end
                            if A.Sniper and A.Sniper.running then return end
                            self.tipFetch = { key = hoverKey, row = r }
                            A.Search:Request(hoverKey, "buy", true)
                        end)
                    end
                end
            end)
            row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end,
        update = function(row, item) self:UpdateRow(row, item) end,
        onNearEnd = function()
            if A.Browse.owner == "browse" then A.Browse:More() end
            if self.selected then self:MoreListings() end
        end,
    })
    list:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    list:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, BAR_H + 6)
    self.resultList = list

    local empty = M:Label(list, "Pick a category or type a search, then press Enter.", "body", 13, M.color.textFaint)
    empty:SetPoint("CENTER")
    self.empty = empty
    local hint = M:Label(list, "Right-click the column headings to pick columns, the font and its size.",
        "body", 11, M.color.textFaint)
    hint:SetPoint("TOP", empty, "BOTTOM", 0, -8)
    self.emptyHint = hint

    self:LayoutColumns()
    self:BuildBuyBar()
end

local ARROW_RIGHT = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"
local ARROW_DOWN = "Interface\\Buttons\\Arrow-Down-Up"

--- The DE / PROFIT / PROFIT % cells of a result row (blank for listings
--- and for what can't be disenchanted).
function View:UpdateDe(row, item)
    local deShown, profitShown, pctShown = self.colOn.de, self.colOn.profit, self.colOn.profitpct
    local s = (deShown or profitShown or pctShown) and not item.listing and spreadFor(self, item) or nil
    row.spread = s
    row.deWho = nil
    row.de:SetShown(deShown and not item.listing)
    row.deHover:SetShown(deShown and not item.listing)
    row.profit:SetShown(profitShown and not item.listing)
    row.profitHover:SetShown(profitShown and not item.listing)
    row.profitPct:SetShown(pctShown and not item.listing)
    row.profitPctHover:SetShown(pctShown and not item.listing)
    row.deMode:SetShown(deShown and s ~= nil)
    if not s then
        row.de:SetText("")
        row.profit:SetText("")
        row.profitPct:SetText("")
        return
    end
    local mode = deMode()
    local v = s[mode]
    row.deMode.text:SetText(DE_LETTER[mode])
    if not v then
        row.de:SetText(A.ccRole("textDim") .. "-|r")
        row.profit:SetText("")
        row.profitPct:SetText("")
        return
    end
    -- Nobody of yours can disenchant it: dimmed, with a lock (AH-14).
    local who = self:DeWho(item)
    row.deWho = who
    if who and who.nobody then
        row.de:SetText(LOCK .. A.ccRole("textFaint") .. A.MoneyPlain(v) .. "|r")
    else
        row.de:SetText(A.Money(v) .. (#s.missing > 0 and (A.ccRole("textDim") .. "*|r") or ""))
    end
    local price = item.minPrice
    if price then
        local p = v - price
        row.profit:SetText((p < 0 and "-" or "") .. A.MoneyPlain(math.abs(p)))
        row.profit:SetTextColor(unpackColor(profitColor(p)))
    else
        row.profit:SetText("")
    end
    -- PROFIT %: the same profit over the price (blank without a buyout).
    local pct = profitPct(v, price)
    row.profitPct:SetText(pctText(pct))
    if pct then row.profitPct:SetTextColor(unpackColor(profitColor(v - price))) end
end

--- The enchant marker after a name (2.8.13): the Enchanting icon, and the
--- enchant in green when the ENCHANT column isn't showing it.
function View:EnchantMark(label)
    if not label then return "" end
    local text = not (self.colOn and self.colOn.enchant)
    return "  " .. Ench.GLYPH .. (text and (" " .. A.ccRole("green") .. label .. "|r") or "")
end

function View:UpdateRow(row, item)
    self:LayoutRow(row)
    self:UpdateDe(row, item)
    if row.ench then row.ench:SetText("") end
    if item.listing then
        -- A listing under its item: indented, no icon.
        row.icon:Hide()
        row.arrow:Hide()
        row.name:SetPoint("LEFT", row, "LEFT", LISTING_X, 0)
        row.ilvl:SetText("")
        if item.loading then
            row.name:SetText(A.ccRole("textDim") .. "loading listings...|r")
            row.qty:SetText(""); row.price:SetText(""); row.up:SetText("")
            row.sel:Hide()
            return
        end
        if item.none then
            row.name:SetText(A.ccRole("textDim") .. "no listings left|r")
            row.qty:SetText(""); row.price:SetText(""); row.up:SetText("")
            row.sel:Hide()
            return
        end
        if item.commodity then
            -- What buying every tier up to this one costs - short, so it fits the
            -- name column ("price tier through here: ..." was cut off, SkullCandyEdit 10-03).
            row.name:SetText((item.mine and (A.cc("9FBECB") .. "yours|r  ") or "") .. A.ccRole("textDim") .. "to here:|r "
                .. A.cc("9FBECB") .. A.MoneyPlain(item.cumulativeTotal or 0) .. "|r")
            row.sel:SetShown(item.included)
        else
            local e = Ench and item.link and Ench.Of(item.link)
            row.name:SetText(A.cc("9FBECB") .. (item.mine and "your listing  " or "") .. timeLeftText(item.timeLeft) .. "|r"
                .. (e and self:EnchantMark(e.label) or ""))
            if e and row.ench then row.ench:SetText(A.ccRole("green") .. e.label .. "|r") end
            row.sel:SetShown(self.selectedListing == item)
        end
        row.name:SetTextColor(unpackColor(M.color.text))
        row.qty:SetText(item.mine and (A.ccRole("accent") .. "yours|r") or ("x" .. item.qty))
        row.price:SetText(item.price and (A.Money(item.price) .. (item.commodity and (A.ccRole("textDim") .. " ea|r") or ""))
            or (A.ccRole("textDim") .. "bid only|r"))
        if self.target then
            row.up:SetText(item.link and A.Upgrade.FormatAlt(self:AltLinkCell(item.link)) or "")
        else
            row.up:SetText(item.link and A.Upgrade.Format(A.Upgrade:Compare(item.link)) or "")
        end
        return
    end

    local info = A.KeyInfo(item.key)
    row.icon:Show()
    row.icon:SetItem(info and info.icon, info and info.quality)
    row.name:SetPoint("LEFT", row, "LEFT", NAME_X, 0)
    row.name:SetText(info and info.name or "...")
    row.name:SetTextColor(unpackColor(M.quality[info and info.quality or 1] or M.color.text))
    row.ilvl:SetText((item.key.itemLevel or 0) > 0 and tostring(item.key.itemLevel) or "")
    row.qty:SetText(tostring(item.totalQuantity or 0))
    row.price:SetText(A.Money(item.minPrice))
    -- Random-suffix gear: the line is a group of rolls, so no numbers on
    -- it - neither the base item's (an "of Agility" robe showed 0 Agi) nor
    -- the first listing's (a bad roll there made the rest look bad too).
    -- Open it: each listing shows its own (Walord, 10-05).
    local tag = (info and not info.isEquipment) and self:RecipeTag(item) or nil
    if self:Varies(item) then
        -- The real rolls when we've seen them: this line's listings once
        -- it's been opened (or hovered - 2.4.3), as a range when they
        -- differ (SkullCandyEdit 11-08).
        row.up:SetText(self:VariesText(item) or (A.ccRole("textDim") .. "varies - open|r"))
    elseif tag and self.colOn and self.colOn.upgrade then
        row.up:SetText(tag)
    elseif self.target then
        row.up:SetText(A.Upgrade.FormatAlt(self:AltCell(item, info)))
    else
        row.up:SetText(self:LineUpText(item, info))
    end
    -- Dots for the alts it upgrades (AH-05); a recipe's tag after the
    -- name when the UPGRADE column is hidden.
    local extra = self:BadgeText(item, info)
    if tag and not (self.colOn and self.colOn.upgrade) then extra = (extra or "") .. "  " .. tag end
    -- Enchanted listings seen under it (2.8.13).
    local ench = Ench and Ench.GroupLabel(item.key)
    if ench then
        extra = (extra or "") .. self:EnchantMark(ench)
        if row.ench then row.ench:SetText(A.ccRole("green") .. ench .. "|r") end
    elseif row.ench and Ench and Ench.Group(item.key) then
        -- Its listings were seen: none enchanted.
        row.ench:SetText(A.ccRole("textFaint") .. "-|r")
    end
    if extra then row.name:SetText((info and info.name or "...") .. extra) end
    local open = self.selected and A.KeyId(self.selected.key) == A.KeyId(item.key)
    row.arrow:SetTexture(open and ARROW_DOWN or ARROW_RIGHT)
    row.arrow:SetDesaturated(not open)
    row.arrow:Show()
    row.sel:SetShown(open)
end

function View:Deltas(item, info)
    if not info or not info.isEquipment then return nil end
    local id = A.KeyId(item.key)
    local real = A.ListingLink(item.key)
    -- A real listing's link, once known, is exact: work it out again then.
    local hit = self.upgradeCache[id]
    if hit ~= nil and (not real or self.upgradeReal and self.upgradeReal[id]) then return hit or nil end
    local link = real or A.LinkFromKey(item.key)
    if real then
        self.upgradeReal = self.upgradeReal or {}
        self.upgradeReal[id] = true
    end
    -- (A line stands for all its listings: compared without any one's
    -- enchant - each listing shows its own once opened. 2.8.13)
    local d, pending = A.Upgrade:Compare(link, nil, true)
    -- Remember a miss only when the item info had loaded (and, for a stat
    -- read from the item's text, its tooltip); otherwise try again.
    if d or (not pending and F.API.GetItemInfo(link)) then self.upgradeCache[id] = d or false end
    return d
end

------------------------------------------- Enchants, upgrades for me
-- Auction 2.8.13 (SkullCandyEdit, Discord #suggestions 11-22).

--- Under a line's tooltip: the enchant a listing carries, or the
--- enchanted listings seen under a result line. True when it added any.
function View:AddEnchantLines(owner, item)
    if not (Ench and item) then return false end
    if item.listing then
        local e = item.link and Ench.Of(item.link)
        if not e then return false end
        if not GameTooltip:IsOwned(owner) then GameTooltip:SetOwner(owner, "ANCHOR_RIGHT") end
        GameTooltip:AddLine(" ")
        Kit.TipLine(Ench.GLYPH .. " " .. A.ccRole("green") .. "Enchanted: " .. e.label .. "|r", "tipTitle")
        Kit.TipLine("A permanent enchant (or armor kit, spikes) already on this one - it comes with the item."
            .. (e.stats and e.stats.any and " Counted in the UPGRADE column." or ""), "tipNote", true)
        return true
    end
    local g = Ench.Group(item.key)
    if not g or g.n == 0 then return false end
    if not GameTooltip:IsOwned(owner) then GameTooltip:SetOwner(owner, "ANCHOR_RIGHT") end
    GameTooltip:AddLine(" ")
    Kit.TipLine(Ench.GLYPH .. " " .. (g.n == 1 and "1 enchanted listing" or (g.n .. " enchanted listings")), "tipTitle")
    local r, gg, b = Kit.TipRGB("tipBody")
    for i, l in ipairs(g.list) do
        if i > 5 then
            Kit.TipLine("  +" .. (g.n - 5) .. " more", "tipNote")
            break
        end
        local e = Ench.Of(l.link)
        GameTooltip:AddDoubleLine(A.ccRole("green") .. (e and e.label or "Enchanted") .. "|r",
            l.price and A.Money(l.price) or (A.ccRole("textDim") .. "bid only|r"), r, gg, b, r, gg, b)
    end
    Kit.TipLine("Open the line to see which listing has which.", "tipHint", true)
    return true
end

--- The best (highest) change on one stat over a set of deltas, or nil
--- (the UPGRADE sort of a line with several rolls - 2.8.15).
local function bestOn(list, i)
    local best
    for _, d in ipairs(list or {}) do
        local x = type(d) == "table" and d[i]
        local v = x and tonumber(x.delta)
        if v and (best == nil or v > best) then best = v end
    end
    return best
end
View.BestOn = bestOn   -- (tests)

--- Is a set of deltas better (core's rule: the first stat that differs
--- decides)?
local function better(d)
    if type(d) ~= "table" then return false end
    for _, x in ipairs(d) do
        if x.delta > 0.001 then return true end
        if x.delta < -0.001 then return false end
    end
    return false
end

--- "Upgrades for me": is this line an upgrade for the character you're
--- playing (whoever you shop for)? Your three stats, enchants counted -
--- the line as it comes, or any enchanted listing seen under it - and you
--- can wear it now. true / false, or nil while it can't be told yet (it
--- stays until it can). Worked out with the upgrade columns off too.
function View:MeUpgrade(item, info)
    info = info or A.KeyInfo(item.key)
    if not info then return nil end
    if not info.isEquipment then return false end
    if self.meUpOf ~= self.upgradeCache then self.meUp, self.meUpOf = {}, self.upgradeCache end
    local id = A.KeyId(item.key)
    local hit = self.meUp[id]
    if hit ~= nil then return hit end
    local links = {}
    local suffix = (item.key.itemSuffix or 0) ~= 0
    if suffix then
        -- Random-suffix gear: only its rolls can say (open, hovered or
        -- looked up); none seen yet - it stays.
        local all = A.RangeLinks and A.RangeLinks(item.key)
        for _, l in ipairs(all or {}) do links[#links + 1] = { l, false } end
        local real = A.ListingLink(item.key)
        if real then links[#links + 1] = { real, false } end
        if #links == 0 then return nil end
    else
        links[1] = { A.ListingLink(item.key) or A.LinkFromKey(item.key), true }
    end
    local g = Ench and Ench.Group(item.key)
    for _, l in ipairs(g and g.list or {}) do links[#links + 1] = { l.link, false } end
    -- Shopping for an alt: that character - its level, class, skills,
    -- what it wears and its three stats (SkullCandyEdit 11-24: with a
    -- level 1 mage shopping for a level 23 druid, nothing showed - the
    -- mage's level and gear were used). Its gear never saved: can't tell,
    -- the line stays (the status line says why).
    if self.target then
        local profile = self.targetProfile
        if not profile then return nil end
        local waiting = false
        for _, l in ipairs(links) do
            local res = l[1] and A.Upgrade:CompareAlt(l[1], profile, true, l[2])
            if res then
                if res.pending or res.unknown then
                    waiting = true
                elseif res.up or (res.wear == nil and res.better) then
                    -- (Skills not read yet: judged on the stats, as the
                    -- alt's own Upgrades filter does.)
                    self.meUp[id] = true
                    return true
                end
            end
        end
        if waiting then return nil end
        self.meUp[id] = false
        return false
    end
    local CU = F.Upgrade
    local me = CU and CU.Me and CU.Me()
    local waiting = false
    for _, l in ipairs(links) do
        local link = l[1]
        if link then
            local d, pending = A.Upgrade:Compare(link, true, l[2])
            if pending then
                waiting = true
            elseif better(d) then
                local wear, wearPending = true, false
                if CU and CU.CanWearFor and me then
                    local ok, w, _, p = pcall(CU.CanWearFor, link, me)
                    if ok then wear, wearPending = w, p end
                end
                if wearPending then
                    waiting = true
                elseif wear ~= false then
                    self.meUp[id] = true
                    return true
                end
            end
        end
    end
    if waiting then return nil end
    self.meUp[id] = false
    return false
end

--- The ENCHANT sort value: enchanted first (more of them higher), then
--- lines seen without one, then lines not looked at yet.
function View:EnchantSortValue(item)
    local g = Ench and Ench.Group(item.key)
    if not g then return 0 end
    if g.n == 0 then return 1 end
    return 2 + math.min(g.n, 99) / 100
end

--- Is "Enchanted only" ticked, or the ENCHANT column shown? Then the
--- gear lines' listings are looked up quietly (View:LookUpEnchants).
function View:WantEnchants()
    return (state().enchOnly or not colHidden("enchant")) and true or false
end

-- At most ENCH_MAX gear lines a search, ENCH_BATCH waiting at a time;
-- a line seen in the last ENCH_LIFE seconds isn't asked again. A line
-- whose search got no answer it could use is asked again after
-- ENCH_RETRY seconds, ENCH_TRIES times in all (2.8.15).
local ENCH_MAX, ENCH_BATCH, ENCH_LIFE = 60, 20, 600
local ENCH_TRIES, ENCH_RETRY = 3, 5
View.ENCH_MAX, View.ENCH_TRIES = ENCH_MAX, ENCH_TRIES

--- Is this result line gear whose listings Enchanted only looks at?
local function enchGear(key)
    local info = key and A.KeyInfo(key)
    return (info and info.isEquipment and not info.isCommodity) and true or false
end

--- After a search (and as answers come in), with enchants wanted: the
--- gear lines' listings fetched quietly as "range" searches (they wait
--- while the sniper runs, like the stat ranges). self.enchAsked[id] is
--- { key, at, tries, done }; an answer for the item under any key fills
--- it (View:NoteLookUp, 2.8.15 - SkullCandyEdit 11-24: Enchanted only
--- found nothing in Armor > Mail because the server answered most lines'
--- searches under the plain item, so they stayed "not checked" for good).
--- Returns how many went in the queue now.
function View:LookUpEnchants(results)
    if not (Ench and self:WantEnchants()) or type(results) ~= "table" then return 0 end
    self.enchAsked = self.enchAsked or {}
    self.enchAskedN = self.enchAskedN or 0
    local batch = ENCH_BATCH - A.Search:Pending("range")
    local n, now = 0, GetTime()
    for _, r in ipairs(results) do
        if n >= batch then break end
        local key = r and (r.itemKey or r.key)
        if enchGear(key) then
            local id = A.KeyId(key)
            local g = Ench.Group(key)
            local st = self.enchAsked[id]
            if g and now - (g.at or 0) < ENCH_LIFE then
                if st then st.done = true end
            elseif not st then
                if self.enchAskedN < ENCH_MAX then
                    self.enchAsked[id] = { key = key, at = now, tries = 1 }
                    self.enchAskedN = self.enchAskedN + 1
                    A.Search:Request(key, "range")
                    n = n + 1
                end
            elseif (st.done or st.tries < ENCH_TRIES) and now - st.at >= ENCH_RETRY
                and not A.Search:Has("range", key) then
                -- Not answered (or seen too long ago): once more.
                if st.done then st.done, st.tries = nil, 0 end
                st.at, st.tries = now, st.tries + 1
                A.Search:Request(key, "range")
                n = n + 1
            end
        end
    end
    return n
end

--- Enchanted only's progress on these results: gear lines, how many are
--- checked, and how many are still being checked (asked and not given up,
--- or still to be asked under the cap). Shown instead of "Nothing
--- matches." while the look-ups work (SkullCandyEdit 11-24).
function View:EnchantProgress(results)
    local gear, checked, checking = 0, 0, 0
    if not Ench then return 0, 0, 0 end
    local room = ENCH_MAX - (self.enchAskedN or 0)
    for _, r in ipairs(results or {}) do
        local key = r and (r.itemKey or r.key)
        if enchGear(key) then
            gear = gear + 1
            if Ench.Group(key) then
                checked = checked + 1
            else
                local st = self.enchAsked and self.enchAsked[A.KeyId(key)]
                if st then
                    if st.tries < ENCH_TRIES or A.Search:Has("range", key) then checking = checking + 1 end
                elseif room > 0 then
                    room = room - 1
                    checking = checking + 1
                end
            end
        end
    end
    return gear, checked, checking
end

--- An item's listings came in (any search: opened, hovered, looked up,
--- the sniper's): note its enchanted ones.
function View:NoteEnchants(key)
    if not (Ench and key) then return end
    local rows = {}
    for i = 1, AH.GetNumItemSearchResults(key) do
        local r = AH.GetItemSearchResultInfo(key, i)
        if r and r.itemLink then
            rows[#rows + 1] = { link = r.itemLink, price = r.buyoutAmount, mine = r.containsOwnerItem }
        end
    end
    Ench.Note(key, rows)
    if self.meUp then self.meUp[A.KeyId(key)] = nil end
end

---------------------------------------------------------- Shopping for

--- Who the list compares for: an alt's key, or nil for You. Read from the
--- window's picker (cheap: it keeps core's list), so a pick that went
--- away (Include unticked) falls back to You here too. A different
--- answer than last time forgets what was worked out for the old one.
function View:SyncTarget()
    local Shop = A.ShopFor
    local key = Shop and Shop:Target() or nil
    local changed = key ~= self.target
    if changed then
        self.target = key
        self.targetProfile = nil
        self:ForgetAlt()
    end
    if key and not self.targetProfile then
        self.targetProfile = A.Upgrade.ProfileFor and A.Upgrade.ProfileFor(key) or nil
    end
    if changed then self:UpHeading() end
    return key
end

--- Forget every answer worked out for the alt (a new search, new data).
--- The "any of my characters" answers per character stay (they don't
--- depend on the search): View:ForgetAnyAlt.
function View:ForgetAlt()
    self.altCells, self.altLinkCells, self.altUse, self.altReal = {}, {}, {}, nil
    -- ("Upgrades for me" answers are for whoever you shop for.)
    self.meUp = {}
    self.altForced, self.altForcedReal = {}, nil
    self.anyUp, self.recipeTags, self.deWho = {}, {}, {}
end

--- Must the search go out again for who you shop for now? Only with
--- Usable / Upgrades ticked, and only between You (the server filtered
--- for you) and an alt (it didn't): alt to alt is all checked here.
function View:FlagsStale()
    local st = state()
    if not (st.options[F_USABLE] or st.options[F_UPGRADES]) then return false end
    if self.searchFor == nil then return false end
    return (self.searchFor ~= false) ~= (self.target ~= nil)
end

--- How a result line compares for the alt (A.Upgrade:CompareAlt), worked
--- out once per line and kept for the search, like View:Deltas. nil for
--- what isn't gear. `force`: compare even with the upgrade columns off
--- (the Upgrades filter), kept apart so the hidden column stays empty.
function View:AltCell(item, info, force)
    if not self.target or not info or not info.isEquipment then return nil end
    if force and A.Get("upgrade.enabled", true) then force = nil end
    local profile = self.targetProfile
    local id = A.KeyId(item.key)
    local real = A.ListingLink(item.key)
    local cells = force and self.altForced or self.altCells
    local realKey = force and "altForcedReal" or "altReal"
    local hit = cells[id]
    if hit ~= nil and (not real or self[realKey] and self[realKey][id]) then return hit or nil end
    local link = real or A.LinkFromKey(item.key)
    if real then
        self[realKey] = self[realKey] or {}
        self[realKey][id] = true
    end
    if not profile then
        local res = { unknown = true }
        cells[id] = res
        return res
    end
    local res = A.Upgrade:CompareAlt(link, profile, force, true)
    -- Still loading: asked again on the next redraw, never remembered.
    if not (res and res.pending) then cells[id] = res or false end
    return res
end

--- The same for one listing's own link (an opened line).
function View:AltLinkCell(link)
    if not self.target or not link then return nil end
    local hit = self.altLinkCells[link]
    if hit ~= nil then return hit or nil end
    local profile = self.targetProfile
    local res = profile and A.Upgrade:CompareAlt(link, profile) or { unknown = true }
    if not (res and res.pending) then self.altLinkCells[link] = res or false end
    return res
end

--- Can the alt use this line at all? true, false or nil (can't tell).
--- Kept per line like the rest.
function View:AltUsable(item, info)
    if not self.target or not info then return nil end
    local id = A.KeyId(item.key)
    local hit = self.altUse[id]
    if hit ~= nil then
        if hit == "?" then return nil end
        return hit
    end
    local profile = self.targetProfile
    if not profile then return nil end
    local link = A.ListingLink(item.key) or A.LinkFromKey(item.key)
    local u, why = A.Upgrade:UsableFor(link, profile, info.isEquipment)
    if why == "pending" then return nil end
    if u == nil then self.altUse[id] = "?" else self.altUse[id] = u end
    return u
end

--- Keep a result line under the alt's Usable / Upgrades filters? Lines
--- whose info hasn't loaded stay until it has; "can't tell" stays too
--- (better one line too many than a missing one).
function View:KeepForAlt(item, usable, upgrades)
    local info = A.KeyInfo(item.key)
    if not info then return true end
    if usable and self:AltUsable(item, info) == false then return false end
    if upgrades then
        if not info.isEquipment then return false end
        -- Random-suffix lines stay: only their listings can say.
        if self:Varies(item) then return true end
        local res = self:AltCell(item, info, true)
        if not res then return false end
        if res.pending or res.unknown then return true end
        -- Can't tell if it's wearable (skills not read yet): judged on the
        -- stats alone, so a better-looking line stays.
        if res.wear == nil then return res.better == true end
        return res.up == true
    end
    return true
end

--- The sort value of the UPGRADE column for the alt: the stat sorted by
--- when it can wear it; "?" and "can't use" after every number.
function View:AltSortValue(item)
    -- (A line whose rolls vary: its best roll the alt can wear - 2.8.15.)
    if self:Varies(item) then return bestOn(self:RollDeltas(item), self.upStat or 1) or -1e9 end
    local res = self:AltCell(item, A.KeyInfo(item.key))
    if not res or res.pending then return -math.huge end
    if res.unknown or res.wear == false then return -1e10 end
    local x = res.deltas and res.deltas[self.upStat or 1]
    return x and x.delta or -math.huge
end

--- The UPGRADE heading's tooltip while shopping for an alt.
function View:AltHeaderTip()
    local Shop = A.ShopFor
    local key = self.target
    local name = Shop and Shop:Name(key) or "your alt"
    local short = Shop and Shop:ShortName(key) or name
    Kit.TipLine("Upgrade for " .. name, "tipTitle")
    local stats = {}
    for _, c in ipairs(A.Upgrade:ChoicesFor(self.targetProfile)) do stats[#stats + 1] = c.short end
    local age = Shop and Shop:GearAge(key)
    Kit.TipLine("How each item compares with what " .. name .. " wears"
        .. (age and (" (" .. age .. ")") or "") .. ", on " .. short .. "'s three stats"
        .. (#stats > 0 and (": " .. table.concat(stats, ", ")) or "") .. ". Click to sort by the first stat; click again for the next one.", "tipBody", true)
    Kit.TipLine("\"at 24\": " .. short .. " can wear it from level 24 (counted while it's within " .. short
        .. "'s level window). \"can't use\": not for that class, armor or weapon. \"?\": " .. short
        .. "'s gear or skills haven't been read yet - log in on " .. short .. " once.", "tipNote", true)
    Kit.TipLine("Pick who you shop for with the button at the top of the window.", "tipNote", true)
    GameTooltip:Show()
end

------------------------------------------------------ Your alts on rows

--- Is "Upgrades for any of my characters" offered (AH-06)?
function View.AnyAltOn()
    return A.AltOn("anyUpgrades") and F.Alts.Upgrade ~= nil and F.Alts.List ~= nil
end

-- "Any of my characters" answers outlive a search: per character key, per
-- item link -> { key, result, isMe } (an upgrade for it) or false (not
-- one). One character's go when its gear, level, professions or stats
-- change; all of them when the roster or a setting does
-- (View:ForgetAnyAlt). An answer still loading is kept only as "still
-- loading" (infoGen, below), so a redraw asks just the characters whose
-- worn item hadn't arrived, and only once another item has. At most
-- ANY_MAX are kept (a long session of searches), then they start over.
local ANY_MAX = 20000
-- Counts the items that arrived (GET_ITEM_INFO_RECEIVED, ITEM_INFO): an
-- answer still loading is kept as the count it was asked at, and asked
-- again only once the count has moved on.
local infoGen = 0

--- Who "any of my characters" asks, in core's order: { { key, isMe } }
--- - you and every included alt of your faction, less those nothing can
--- be mailed to at all (hardcore, self-found...). Kept until the roster
--- or a setting changes.
function View:AnyRoster()
    if self.upRoster then return self.upRoster end
    local X = F.Alts
    local okL, rows = pcall(X.List, X, { includeMe = true })
    if not okL or type(rows) ~= "table" then return nil end
    local me = F.PlayerKey()
    local out = {}
    for _, r in ipairs(rows) do
        local isMe = r.isMe or r.key == me
        local reach = isMe
        if not reach and X.CanReach then
            -- The character's half of CanReach (no item): faction, realm,
            -- rules. The item's half is asked per link (anyItemReach).
            local okR, yes = pcall(X.CanReach, X, me, r.key)
            reach = okR and yes == true
        end
        if reach then out[#out + 1] = { key = r.key, isMe = isMe or nil } end
    end
    self.upRoster = out
    return out
end

-- Can this item be mailed at all (bind on pickup, quest item)? The same
-- for every alt, so it's asked of the first one only: true, false, or
-- nil while its info loads. `skip`: alts whose own answer was no.
local ITEM_REASONS = { soulbound = true, quest = true }
local function anyItemReach(v, X, me, rows, link, skip)
    local hit = v.upReach[link]
    if hit ~= nil then return hit end
    if not X.CanReach then return true end
    for _, r in ipairs(rows) do
        if not r.isMe then
            local okR, yes, why = pcall(X.CanReach, X, me, r.key, link)
            if okR and yes == true then
                v.upReach[link] = true
                return true
            end
            if okR and yes == nil then return nil end
            if okR and ITEM_REASONS[why] then
                v.upReach[link] = false
                return false
            end
            -- That alt alone (its roster answer is out of date): skipped.
            skip[r.key] = true
        end
    end
    return true
end

--- Forget the "any of my characters" answers: one character's (`key`),
--- or every answer and the roster (nil).
function View:ForgetAnyAlt(key)
    if key ~= nil then
        if self.upFor and self.upFor[key] then self.upFor[key] = nil end
    else
        self.upFor, self.upRoster, self.upReach, self.upN = {}, nil, {}, 0
    end
    self.anyUp = {}
end

--- Who this line's gear is an upgrade for: { { key, result, isMe }, ...
--- } best first - you (with `withMe`) and every included alt of your
--- faction it can be mailed to - or nil when it can't be told yet (its
--- info or someone's worn item still loading). The list is kept per line
--- for the search, each character's answer across searches (above);
--- never for random-suffix lines (only their listings can say).
function View:AltUpgrades(item, info, withMe)
    info = info or A.KeyInfo(item.key)
    if not info or not info.isEquipment or self:Varies(item) then return nil end
    local X = F.Alts
    if not (X and X.Upgrade and X.List) then return nil end
    self.anyUp = self.anyUp or {}
    local id = A.KeyId(item.key)
    local hit = self.anyUp[id]
    if hit == nil then
        local link = A.ListingLink(item.key) or A.LinkFromKey(item.key)
        if not link then return nil end
        if not self.upFor then self:ForgetAnyAlt(nil) end
        local rows = self:AnyRoster()
        if not rows then return nil end
        local me = F.PlayerKey()
        local skip = {}
        local reach = anyItemReach(self, X, me, rows, link, skip)
        local list, pending = {}, reach == nil
        if self.upN > ANY_MAX then self.upFor, self.upN = {}, 0 end
        for _, r in ipairs(rows) do
            if r.isMe or (reach == true and not skip[r.key]) then
                local per = self.upFor[r.key]
                if not per then
                    per = {}
                    self.upFor[r.key] = per
                end
                local e = per[link]
                if e == infoGen then
                    -- Still loading when last asked, and no item has
                    -- arrived since: not asked again yet.
                    pending = true
                    e = nil
                elseif e == nil or type(e) == "number" then
                    e = nil
                    local okU, res = pcall(X.Upgrade, X, r.key, link)
                    if okU and type(res) == "table" and res.pending then
                        -- Its worn item is still loading: asked again once
                        -- an item arrives (GET_ITEM_INFO_RECEIVED); the
                        -- others are kept.
                        pending = true
                        per[link] = infoGen
                    else
                        e = false
                        if okU and type(res) == "table" and res.verdict == "up"
                            and (tonumber(res.later) or 0) <= (tonumber(res.window) or 0) then
                            e = { key = r.key, result = res, isMe = r.isMe }
                        end
                        per[link] = e
                        self.upN = self.upN + 1
                    end
                end
                if e then list[#list + 1] = e end
            end
        end
        if pending then return nil end
        self.anyUp[id] = list
        hit = list
    end
    if withMe then return hit end
    local out = {}
    for _, e in ipairs(hit) do if not e.isMe then out[#out + 1] = e end end
    return out
end

local DOT = "\226\128\162"

--- "  ●●● +2" in each alt's class color, or nil (AH-05).
function View:BadgeText(item, info)
    if not A.AltOn("badges") then return nil end
    local list = self:AltUpgrades(item, info)
    if not list or #list == 0 then return nil end
    local parts = {}
    for i, e in ipairs(list) do
        if i > 3 then
            parts[#parts + 1] = A.ccRole("textDim") .. "+" .. (#list - 3) .. "|r"
            break
        end
        local v = F.Alts.Get and F.Alts:Get(e.key)
        local c = v and v.class and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[v.class]
        local hex = (type(c) == "table" and c.r) and string.format("|cff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
            or A.ccRole("accent")
        parts[#parts + 1] = hex .. DOT .. "|r"
    end
    return "  " .. table.concat(parts, "")
end

-- The recipe tag's colors: can learn, short of skill, can't tell.
local LEARN_ROLE = { can = "green", low = "amber", skill = "textDim", knows = "textDim" }
-- Which one the tag names: best state first (core puts you first).
local LEARN_RANK = { can = 1, skill = 2, low = 3, knows = 4 }

--- A recipe line's tag (AH-13), best first: "Brandy can learn" (green),
--- "Brandy at 100 (has 92)" (amber), "Brandy: open Tailoring once" (its
--- recipes were never read, so whether it knows it can't be told),
--- "Brandy knows" (gray, already learned), then "+2". nil when nobody of yours could use it or it isn't a recipe.
function View:RecipeTag(item)
    if not A.AltOn("recipeTag") then return nil end
    local X = F.Alts
    if not X.LearnersFor then return nil end
    self.recipeTags = self.recipeTags or {}
    local id = A.KeyId(item.key)
    local hit = self.recipeTags[id]
    if hit ~= nil then return hit or nil end
    local itemID = item.key and item.key.itemID
    local ok, list, why = pcall(X.LearnersFor, X, itemID, { all = true, includeMe = true, knows = true })
    if not ok then return nil end
    if type(list) ~= "table" or #list == 0 then
        -- Still loading: asked again on the next redraw.
        if why ~= "unknown" then self.recipeTags[id] = false end
        return nil
    end
    -- Best state first, you on a tie (the list keeps you first).
    local first
    for _, l in ipairs(list) do
        if not first or (LEARN_RANK[l.state] or 9) < (LEARN_RANK[first.state] or 9) then first = l end
    end
    local name = (first.isMe and "You") or (X.Name and X:Name(first.key, { plain = true, noBank = true })) or first.key
    name = name:match("^(%S+)") or name
    local text
    if first.state == "can" then
        text = name .. " can learn"
    elseif first.state == "low" then
        text = name .. " at " .. tostring(first.need or "?") .. " (has " .. tostring(first.skill or "?") .. ")"
    elseif first.state == "knows" then
        -- Already known (core lists these last): only shown when nobody
        -- else could learn it.
        text = name .. " knows"
    else
        text = name .. ": open " .. tostring(first.profession or "the profession") .. " once"
    end
    text = A.ccRole(LEARN_ROLE[first.state] or "textDim") .. text .. "|r"
    if #list > 1 then text = text .. A.ccRole("textDim") .. " +" .. (#list - 1) .. "|r" end
    self.recipeTags[id] = text
    self.recipeList = self.recipeList or {}
    self.recipeList[id] = list
    return text
end

--- Who of yours can disenchant this line (AH-09/14): { text, nobody,
--- list, assumed } or nil (not disenchantable, still loading, or off).
--- "Can disenchant: you / Brandy Mae (Enchanting 120, read 2d ago) /
--- nobody yet (needs 150)".
function View:DeWho(item)
    if not (A.AltOn("deWho") and F.Alts.Disenchanters) then return nil end
    self.deWho = self.deWho or {}
    local id = A.KeyId(item.key)
    local hit = self.deWho[id]
    if hit ~= nil then return hit or nil end
    local X = F.Alts
    local link = A.ListingLink(item.key) or A.LinkFromKey(item.key)
    local need, assumed = nil, nil
    if X.DisenchantSkill then
        local okS, n, a = pcall(X.DisenchantSkill, X, link)
        if okS then need, assumed = n, a end
    end
    if not need then
        if assumed ~= "pending" then self.deWho[id] = false end
        return nil
    end
    local ok, list = pcall(X.Disenchanters, X, link, { includeMe = true })
    if not ok or type(list) ~= "table" then return nil end
    -- No skill gate on Forever (Market.DE_NO_GATE, Parzival and sageris
    -- 11-19): any Enchanting can. Otherwise, until the probe confirms the
    -- skill table, an alt counts only with the spare skill the tooltip
    -- asks for (Market.ALT_DE_SPARE).
    local Mk = A.Market
    local noGate = Mk and Mk.DE_NO_GATE
    if noGate then assumed = false end
    local about = assumed and "about " or ""
    local spare = assumed and ((Mk and Mk.ALT_DE_SPARE) or 25) or 0
    local can = {}
    for _, d in ipairs(list) do
        local ok = noGate and (tonumber(d.skill) or 0) > 0
            or (d.can and (d.isMe or (tonumber(d.skill) or 0) >= (tonumber(d.need) or need) + spare))
        if ok then
            if d.isMe then
                can[#can + 1] = "you"
            else
                local age = (X.Ago and d.at) and (", read " .. X:Ago(d.at, true) .. " ago") or ""
                can[#can + 1] = ((X.Name and X:Name(d.key)) or d.key) .. " (Enchanting " .. tostring(d.skill) .. age .. ")"
            end
            if #can >= 3 then break end
        end
    end
    local out = { list = list, assumed = assumed }
    if #can > 0 then
        out.text = (assumed and "Can likely disenchant: " or "Can disenchant: ") .. table.concat(can, ", ")
    else
        out.nobody = true
        out.text = noGate and "Can disenchant: nobody yet (needs Enchanting)"
            or ("Can disenchant: nobody yet (needs " .. about .. "Enchanting " .. tostring(need) .. ")")
    end
    self.deWho[id] = out
    return out
end

--- Under a result line's tooltip: who it's an upgrade for (with each
--- gain and gear age), and who could learn a recipe. True when it added
--- anything.
function View:AddAltLines(item)
    if not item or item.listing then return false end
    local X = F.Alts
    if not X then return false end
    local info = A.KeyInfo(item.key)
    local added = false
    local list = A.AltOn("badges") and self:AltUpgrades(item, info) or nil
    if list and #list > 0 then
        GameTooltip:AddLine(" ")
        Kit.TipLine("Upgrade for your alts", "tipTitle")
        for i, e in ipairs(list) do
            if i > 6 then
                Kit.TipLine("  +" .. (#list - 6) .. " more", "tipNote")
                break
            end
            local cl = X.ClassLevel and X:ClassLevel(e.key)
            local gain = A.Upgrade.GainText and A.Upgrade.GainText(e.result and e.result.deltas, 3)
            local age = X.AgeText and X:AgeText(e.key, "equip", { color = true }) or ""
            Kit.TipLine((X.Name and X:Name(e.key) or e.key) .. ((cl and cl ~= "") and (" (" .. cl .. ")") or "") .. ": "
                .. (gain or "better") .. ((age ~= "") and (", gear read " .. age .. (age:find("ago") and "" or " ago")) or ""),
                "tipBody", true)
        end
        added = true
    end
    local id = A.KeyId(item.key)
    local learners = self.recipeTags and self.recipeTags[id] and self.recipeList and self.recipeList[id]
    if learners then
        GameTooltip:AddLine(" ")
        Kit.TipLine("Your characters and this recipe", "tipTitle")
        for i, l in ipairs(learners) do
            if i > 6 then break end
            local who = l.isMe and "You" or ((X.Name and X:Name(l.key)) or l.key)
            local what = (l.state == "can" and "can learn it")
                or (l.state == "low" and ("needs " .. tostring(l.need) .. ", has " .. tostring(l.skill)))
                or ("has the skill - open " .. tostring(l.profession or "the profession") .. " once to tell if it's known")
            local age = (not l.isMe and X.Ago and l.at) and (" (" .. X:Ago(l.at, true) .. ")") or ""
            Kit.TipLine(who .. ": " .. what .. age, "tipBody", true)
        end
        added = true
    end
    return added
end

--------------------------------------------- ALTS on the opened item

--- The ALTS button's hover (AH-20): up to 8 of your characters, best fit
--- first (core's "Which alt?" verdicts), each with its age.
function View:AltsPanel(owner)
    local link = self.detailLink or (self.selected and (A.ListingLink(self.selected.key) or A.LinkFromKey(self.selected.key)))
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    Kit.TipLine("Your characters and this item", "tipTitle")
    local AF = F.AltsFind
    local res
    if link and AF and AF.Verdicts then
        local ok, r = pcall(AF.Verdicts, AF, link)
        if ok and type(r) == "table" then res = r end
    end
    local rows = res and res.alts or {}
    if res and res.you then
        local y = res.you
        Kit.TipLine("You: " .. (y.upText or y.useText or "?") .. ((y.has or 0) > 0 and (" \194\183 have " .. y.has) or ""), "tipBody", true)
    end
    if #rows == 0 then
        Kit.TipLine(res and res.pending and "Still loading - hover again in a moment." or "None of your other characters to show.", "tipNote", true)
    end
    for i, r in ipairs(rows) do
        if i > 8 then
            Kit.TipLine("+" .. (#rows - 8) .. " more - click for all", "tipNote")
            break
        end
        local text = (r.name or r.key) .. ": " .. (r.upText or r.useText or "?")
        if (r.has or 0) > 0 then text = text .. " \194\183 has " .. r.has end
        if r.age and r.age ~= "" then text = text .. A.ccRole("textDim") .. " \194\183 " .. r.age .. "|r" end
        Kit.TipLine(text, "tipBody", true)
    end
    if res and res.bop then Kit.TipLine("Binds when picked up: only the one who buys it can use it.", "tipNote", true) end
    GameTooltip:AddLine(" ")
    Kit.TipLine("Click to open \"Which alt?\" for it.", "tipHint", true)
    GameTooltip:Show()
end

--- Show ALTS when there's an opened item and somebody to show.
function View:UpdateAltsButton()
    local b = self.altsBtn
    if not b then return end
    local on = self.barMode ~= nil and A.AltOn("altsButton") and F.Alts.ShowItem ~= nil
    b:SetShown(on and true or false)
    -- WATCH sits left of ALTS (or HISTORY).
    local wb = self.watchBtn
    if wb then
        wb:ClearAllPoints()
        wb:SetPoint("RIGHT", (b:IsShown() and b) or self.histBtn or self.buyButton, "LEFT", -8, 0)
        wb:SetShown(self.barMode ~= nil and A.Sniper ~= nil and A.Sniper.Watch ~= nil)
        self:UpdateWatchButton()
    end
    local fb = self.favBtn
    if fb then
        local left = (wb and wb:IsShown() and wb) or (b:IsShown() and b) or self.histBtn or self.buyButton
        fb:ClearAllPoints()
        fb:SetPoint("RIGHT", left, "LEFT", -8, 0)
        fb:SetShown(self.barMode ~= nil and A.IsFavorite(self.selected and self.selected.key) ~= nil)
        self:UpdateFavButton()
    end
    self:PlaceCommodity()
end

--- The selected item's key, its name and suffix (WATCH).
function View:SelectedWatchItem()
    local key = self.selected and self.selected.key
    if not (key and key.itemID) then return nil end
    local info = A.KeyInfo(key)
    local suffix = (key.itemSuffix or 0) ~= 0 and key.itemSuffix or nil
    return key.itemID, info and info.name or nil, suffix
end

--- WATCH or UNWATCH, for the selected item.
function View:UpdateWatchButton()
    local wb = self.watchBtn
    local S = A.Sniper
    if not (wb and S and S.IsWatched) then return end
    local id, _, suffix = self:SelectedWatchItem()
    wb:SetText((id and S.IsWatched(id, suffix)) and "UNWATCH" or "WATCH")
end

--- The star: gold when the selected item is a favorite, grey when not.
function View:UpdateFavButton()
    local fb = self.favBtn
    if not fb then return end
    local on = A.IsFavorite(self.selected and self.selected.key) and true or false
    local okA = pcall(fb.icon.SetAtlas, fb.icon, on and "auctionhouse-icon-favorite" or "auctionhouse-icon-favorite-off")
    if not okA or not fb.icon:GetAtlas() then
        fb.icon:SetTexture("Interface\\Common\\ReputationStar")
        fb.icon:SetTexCoord(on and 0 or 0.5, on and 0.5 or 1, 0, 0.5)
    end
    fb.icon:SetDesaturated(false)
end

--- Star clicked: add or remove the selected item.
function View:ToggleFavorite()
    local key = self.selected and self.selected.key
    if not key then return end
    local on = not A.IsFavorite(key)
    if A.SetFavorite(key, on) then
        local info = A.KeyInfo(key)
        local name = info and info.name or "That item"
        A.Say(on and (name .. " is in your favorites - FAVORITES above the categories shows them all.") or (name .. " is out of your favorites."))
    end
    self:UpdateFavButton()
end

--- FAVORITES clicked: every starred item, like a search.
function View:SearchFavorites()
    if not A.IsOpen() then return end
    self.pendingOpen = nil
    self.searched = true
    self.searchFor = false
    self.upgradeCache = {}
    self.deCache = {}
    self:ForgetLookUps()
    self:ForgetAlt()
    self:Collapse()
    local ok, why = A.Browse:SendFavorites("browse")
    if not ok then
        if why == "none" then
            A.Say("No favorites yet: open an item and click the star on the bar at the bottom.")
        elseif why ~= "closed" then
            A.Say("The game didn't take the favorites search - try again in a moment.")
        end
        return
    end
    self.raw = {}
    self:ApplyFilter()
end

--- WATCH clicked: the selected item on (or off) the sniper's live board.
function View:WatchSelected()
    local S = A.Sniper
    local id, name, suffix = self:SelectedWatchItem()
    if not (id and S and S.Watch) then return end
    if S.IsWatched(id, suffix) then
        S.Unwatch(id, suffix)
        A.Say((name or "That item") .. " is off your live board.")
    else
        local ok, why = S.Watch(id, name, suffix)
        A.Say(ok and ((name or "That item") .. " is on the Sniper's live board - never bought, looked at while GO is on.") or why)
    end
    self:UpdateWatchButton()
end

--- The stackable's QTY box and total sit just left of the leftmost button
--- (ALTS, else HISTORY, else BUY), never under them (J0k3R 11-13: the
--- total was hidden behind ALTS and HISTORY); the name shortens instead.
function View:PlaceCommodity()
    local lbl, qty, total, unit = self.cQtyLabel, self.cQty, self.cTotal, self.cUnit
    if not (lbl and qty and total and unit) then return end
    local edge = (self.favBtn and self.favBtn:IsShown() and self.favBtn)
        or (self.watchBtn and self.watchBtn:IsShown() and self.watchBtn)
        or (self.altsBtn and self.altsBtn:IsShown() and self.altsBtn)
        or (self.histBtn and self.histBtn:IsShown() and self.histBtn) or self.buyButton
    total:ClearAllPoints()
    total:SetWidth(118)
    total:SetJustifyH("LEFT")
    total:SetPoint("RIGHT", edge, "LEFT", -10, 6)
    unit:ClearAllPoints()
    unit:SetWidth(118)
    unit:SetJustifyH("LEFT")
    unit:SetPoint("TOPLEFT", total, "BOTTOMLEFT", 0, -2)
    qty:ClearAllPoints()
    qty:SetPoint("RIGHT", total, "LEFT", -10, -6)
    lbl:ClearAllPoints()
    lbl:SetPoint("RIGHT", qty, "LEFT", -6, 0)
    if self.dName and self.barMode == "commodity" then
        self.dName:SetPoint("RIGHT", lbl, "LEFT", -10, 0)
        if self.dName.SetWordWrap then self.dName:SetWordWrap(false) end
    end
end

function View:SortBy(key)
    if key == "upgrade" then
        -- The upgrade column has up to three stats: each click sorts by
        -- the next one, best gain first (Dieiwin - Carl, 10-05: primary,
        -- then secondary, then tertiary, instead of scrolling for them).
        local choices = self.target and A.Upgrade:ChoicesFor(self.targetProfile) or A.Upgrade:Choices()
        local n = math.max(1, #choices)
        if self.sortKey == "upgrade" then
            self.upStat = ((self.upStat or 1) % n) + 1
        else
            self.upStat = 1
        end
        self.sortKey, self.sortAsc = "upgrade", false
        self:UpHeading()
        self:ApplyFilter()
        return
    end
    if self.sortKey == key then
        self.sortAsc = not self.sortAsc
    else
        self.sortKey, self.sortAsc = key, key ~= "upgrade" and key ~= "qty" and key ~= "ilvl"
            and key ~= "de" and key ~= "profit" and key ~= "profitpct" and key ~= "enchant"
    end
    self:UpHeading()
    self:ApplyFilter()
end

--- The upgrade heading: the stats, with the one the list is sorted by lit.
function View:UpHeading()
    if not self.upHeader then return end
    local active = self.sortKey == "upgrade" and (self.upStat or 1) or nil
    if self.target then
        -- "UPGRADE (Brandy)", or the stat sorted by with the name.
        local short = A.ShopFor and A.ShopFor:ShortName(self.target)
        self.upHeader.text:SetText(A.Upgrade:HeadingFor(self.targetProfile, active, short))
        return
    end
    local text = A.Upgrade:Heading(active)
    self.upHeader.text:SetText(text ~= "" and text or "UPGRADE")
end

-- Rows sort on a value worked out once per row (item.sv) before sorting.
-- Working it out inside the comparison was slow on long lists (names,
-- upgrades and disenchant values are looked up), and a name or stats
-- arriving mid-sort changed a row's value, which can make the sort fail
-- with "invalid order function". Same value: cheapest first.
local function byValueAsc(a, b)
    if a.sv == b.sv then return (a.minPrice or 0) < (b.minPrice or 0) end
    return a.sv < b.sv
end

local function byValueDesc(a, b)
    if a.sv == b.sv then return (a.minPrice or 0) < (b.minPrice or 0) end
    return a.sv > b.sv
end

--- Can this line carry a random suffix? Weapons and armor only (or a key
--- that already names a suffix) - never scrolls, potions or other items
--- whose names happen to end in "of Intellect".
function View.IsSuffixGear(key)
    if type(key) ~= "table" then return true end
    if (tonumber(key.itemSuffix) or 0) > 0 then return true end
    local id = key.itemID
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not (id and get) then return true end
    local ok, _, _, _, _, _, classID = pcall(get, id)
    if not ok or classID == nil then return true end
    return classID == 2 or classID == 4
end

--- Rebuild the visible list from the raw results: suffix filter, sort, then
--- the open item's listings slotted in under it.
function View:ApplyFilter()
    local wanted = {}
    for name, on in pairs(suffixState().picks) do if on then wanted[#wanted + 1] = string.lower(name) end end
    local hideSuffixes = suffixState().mode == "hide"
    local target = self:SyncTarget()
    local upgradesOnly = not target and state().options[F_UPGRADES] and A.Get("upgrade.enabled", true)
    -- Shopping for an alt: the server's Usable / Upgrades flags would be
    -- about you, so they weren't sent; they're checked here for the alt.
    local altUsable = target and state().options[F_USABLE] and true or false
    -- (Checked with the upgrade columns off too: the server isn't asked.)
    local altUpgrades = target and state().options[F_UPGRADES] and true or false
    -- Upgrades for any of my characters (you or an included alt).
    local anyAlt = state().anyAlt and View.AnyAltOn() and true or false
    -- Upgrades for me, Enchanted only (2.8.13): checked here.
    local meUp = state().meUp and true or false
    local enchOnly = (state().enchOnly and Ench) and true or false
    -- Enchants wanted: the gear lines' listings are looked up quietly.
    self:LookUpEnchants(self.raw)

    local out = {}
    local shownRaw = {}
    for _, r in ipairs(self.raw or {}) do
        local keep = true
        if #wanted > 0 then
            local info = A.KeyInfo(r.itemKey)
            local name = info and string.lower(info.name) or nil
            local match = false
            -- Only gear has random suffixes (SkullCandyEdit 11-22: hiding
            -- "of Intellect" also hid Scroll of Intellect).
            if name and View.IsSuffixGear(r.itemKey) then
                for _, s in ipairs(wanted) do
                    if name:find(s, 1, true) then match = true break end
                end
            end
            -- Show only these, or hide these (a name not loaded yet stays).
            if hideSuffixes then keep = not match else keep = match end
        end
        -- "Upgrades only" is decided by the server by its own rule (it let
        -- through robes that lose armor and stamina). With it ticked, also
        -- drop anything that improves none of your three ranked stats.
        -- Items whose stats haven't loaded yet stay until they have.
        -- (Random-suffix lines stay: only their listings can say.)
        if keep and upgradesOnly and not self:Varies({ key = r.itemKey }) then
            local d = self:Deltas({ key = r.itemKey }, A.KeyInfo(r.itemKey))
            if d then
                local better = false
                for _, x in ipairs(d) do if x.delta > 0 then better = true break end end
                keep = better
            end
        end
        if keep and (altUsable or altUpgrades) then
            keep = self:KeepForAlt({ key = r.itemKey }, altUsable, altUpgrades)
        end
        if keep and anyAlt then
            local item = { key = r.itemKey }
            local info = A.KeyInfo(r.itemKey)
            if info and not info.isEquipment then
                keep = false
            elseif info and not self:Varies(item) then
                -- Can't tell yet (loading, or a gear read missing): it stays.
                local list = self:AltUpgrades(item, info, true)
                if list and #list == 0 then keep = false end
            end
        end
        -- Upgrades for me: can't tell yet (loading, rolls not seen) - it stays.
        if keep and meUp and self:MeUpgrade({ key = r.itemKey }) == false then keep = false end
        -- Enchanted only: lines with an enchanted listing seen. Gear whose
        -- listings haven't been looked at yet waits - unknown, not "none":
        -- the status says how far the checking is (View:EnchantProgress),
        -- and each line shows up the moment one is found.
        if keep and enchOnly then
            local g = Ench.Group(r.itemKey)
            keep = g ~= nil and g.n > 0
        end
        if keep then
            out[#out + 1] = { key = r.itemKey, minPrice = r.minPrice, totalQuantity = r.totalQuantity,
                mine = r.containsOwnerItem }
            shownRaw[r] = true
        end
    end
    self.shownRaw = shownRaw

    local key, asc = self.sortKey, self.sortAsc
    if key then
        local function val(item)
            if key == "price" then return item.minPrice or 0 end
            if key == "qty" then return item.totalQuantity or 0 end
            if key == "ilvl" then return item.key.itemLevel or 0 end
            if key == "name" then
                local info = A.KeyInfo(item.key)
                return info and info.name or ""
            end
            if key == "enchant" then return self:EnchantSortValue(item) end
            if key == "upgrade" then
                if target then return self:AltSortValue(item) end
                -- A line whose rolls vary sorts by its best roll seen
                -- (SkullCandyEdit 11-24: "Superior Tunic of the Bear" +7
                -- Str sat under lines with 0, in price order); none seen
                -- yet: after every known number, before lines with
                -- nothing to compare. An enchanted listing counts too.
                local stat = self.upStat or 1
                if self:Varies(item) then return bestOn(self:RollDeltas(item), stat) or -1e9 end
                return bestOn(self:LineDeltas(item, A.KeyInfo(item.key)), stat) or -math.huge
            end
            if key == "de" or key == "profit" or key == "profitpct" then
                local sp = deOn() and spreadFor(self, item)
                local v = sp and sp[deMode()]
                if not v then return -math.huge end
                if key == "profitpct" then return profitPct(v, item.minPrice) or -math.huge end
                return key == "de" and v or (v - (item.minPrice or 0))
            end
            return 0
        end
        for _, item in ipairs(out) do item.sv = val(item) end
        table.sort(out, asc and byValueAsc or byValueDesc)
    end

    self.shownCount = #out
    self:OpenPending(out)
    -- Hide empty columns: worked out on the items, before their listings.
    self:CheckEmpty(out)
    local openId = self.selected and A.KeyId(self.selected.key)
    if openId then
        for i, item in ipairs(out) do
            if A.KeyId(item.key) == openId then
                local rows
                if not self.listings then
                    rows = { { listing = true, loading = true } }
                elseif #self.listings == 0 then
                    rows = { { listing = true, none = true } }
                else
                    rows = self.listings
                    -- Enchanted only: just those listings under it.
                    if enchOnly and not self.commodity then
                        rows = {}
                        for _, l in ipairs(self.listings) do
                            if l.link and Ench.IdOf(l.link) ~= 0 then rows[#rows + 1] = l end
                        end
                        if #rows == 0 then rows = { { listing = true, none = true } } end
                    end
                end
                for j, l in ipairs(rows) do table.insert(out, i + j, l) end
                break
            end
        end
    end

    self.resultList:SetItems(out, self.keepScroll)
    self.keepScroll = false
    self.empty:SetShown(#out == 0)
    self.emptyHint:SetShown(#out == 0)
    -- Enchanted only: how far the checking of the gear lines is.
    local gear, checked, checking = 0, 0, 0
    if enchOnly then gear, checked, checking = self:EnchantProgress(self.raw) end
    local sniperWait = A.Sniper and A.Sniper.running and " (waits while the sniper runs)" or ""
    if #out == 0 and self.searched then
        local text = A.Browse.pending and "Searching..." or "Nothing matches."
        if not A.Browse.pending and checking > 0 then
            text = string.format("Checking listings for enchants... %d of %d%s", checked, gear, sniperWait)
        elseif not A.Browse.pending and self:TargetNoGear() then
            local Shop = A.ShopFor
            local name = Shop and Shop:Name(self.target) or "your alt"
            text = "No gear saved for " .. name .. " - log in on " .. name .. " once to save their gear."
        end
        self.empty:SetText(text)
    end
    local shown = self.shownCount
    local total = #(self.raw or {})
    if target then
        A.Window:SetStatus(self:AltStatus(shown, total, altUsable or altUpgrades or meUp))
        return
    end
    local status = A.Browse.pending and "Searching..." or
        (shown == total and (total .. " results" .. (A.Browse.full and "" or " so far"))
        or (anyAlt and string.format("%d of %d shown \194\183 upgrades for any of your characters (checked on these results)", shown, total))
        or (meUp and string.format("%d of %d shown \194\183 upgrades for you (checked on these results)", shown, total))
        or (enchOnly and string.format("%d of %d shown \194\183 enchanted only", shown, total))
        or string.format("%d of %d results shown (suffix / your upgrade stats)", shown, total))
    -- Gear lines not looked at yet (Enchanted only): say so.
    if enchOnly and gear > checked and not A.Browse.pending then
        if checking > 0 then
            status = status .. string.format(" \194\183 checking listings for enchants... %d of %d gear lines%s",
                checked, gear, sniperWait)
        else
            local left = gear - checked
            status = status .. string.format(" \194\183 %d gear line%s not checked for enchants (up to %d a search)",
                left, left == 1 and "" or "s", ENCH_MAX)
        end
    end
    -- Stat ranges still being looked up (SkullCandyEdit 11-25: it sat there
    -- silently - and it waits while the sniper runs): say how far it is.
    local rDone, rAll = self:RangeProgress(self.raw)
    if rAll > 0 and rDone < rAll and not A.Browse.pending then
        status = status .. string.format(" \194\183 looking up stat ranges... %d of %d%s", rDone, rAll, sniperWait)
    end
    A.Window:SetStatus(status)
end

--- "Look up stat ranges for every gear line": how many of the lines it is
--- looking up have their ranges (done, all). 0, 0 when it's off.
function View:RangeProgress(results)
    if not A.Get("browse.lookUpRanges", false) or not self.rangeAsked then return 0, 0 end
    local done, all = 0, 0
    for _, r in ipairs(results or {}) do
        local key = r and (r.itemKey or r.key)
        if key and (key.itemSuffix or 0) ~= 0 then
            local st = self.rangeAsked[A.KeyId(key)]
            if st then
                all = all + 1
                local _, at = A.RangeLinks(key)
                if st.done or (at and GetTime() - at < (View.RANGE_LIFE or 600)) then done = done + 1
                elseif st.tries >= (View.RANGE_TRIES or 3) and not A.Search:Has("range", key) then
                    all = all - 1   -- (given up on: hover it to ask again)
                end
            end
        end
    end
    return done, all
end

--- The status line while shopping for an alt: "42 of 180 shown · for
--- Brandy Mae (gear 2d) · Usable / Upgrades checked on these results".
function View:AltStatus(shown, total, filtered)
    if A.Browse.pending then return "Searching..." end
    local Shop = A.ShopFor
    local name = Shop and Shop:Name(self.target) or "your alt"
    local age = Shop and Shop:GearAge(self.target)
    local text = shown == total and (total .. " results" .. (A.Browse.full and "" or " so far"))
        or string.format("%d of %d shown", shown, total)
    text = text .. " \194\183 for " .. name .. (age and (" (" .. age .. ")") or "")
    if filtered then text = text .. " \194\183 Usable / Upgrades checked on these results" end
    -- Its gear was never saved: nothing can be compared for it (the
    -- lines stay rather than all disappearing) - say how to fix that.
    if self:TargetNoGear() then
        text = text .. " \194\183 no gear saved for " .. name .. " - log in on " .. name .. " once to save their gear"
    end
    return text
end

--- Shopping for an alt whose gear was never saved (or no profile at all):
--- its upgrades can't be worked out.
function View:TargetNoGear()
    if not self.target then return false end
    local p = self.targetProfile
    return not (p and (p.live or type(p.equip) == "table"))
end

------------------------------------------------------------------ Search

function View:Search()
    if not A.IsOpen() then return end
    -- A search of your own: whatever SEARCH AH asked to open is dropped.
    self.pendingOpen = nil
    local st = state()
    -- Shopping for an alt: the server's Usable / Upgrades flags are about
    -- the character you're playing, so they stay out of the query (they
    -- are checked on the results, for the alt).
    local target = self:SyncTarget()
    -- Its gear may have been read again since: compare with the newest.
    if target and A.Upgrade.ProfileFor then self.targetProfile = A.Upgrade.ProfileFor(target) end
    local filters = {}
    local anyQuality = false
    for f, on in pairs(st.qualities) do if on then filters[#filters + 1] = f; anyQuality = true end end
    if not anyQuality then
        -- Nothing ticked means every rarity, which the server wants spelled out.
        for _, f in ipairs(rarityFilters()) do filters[#filters + 1] = f end
    end
    for f, on in pairs(st.options) do
        if on and type(f) == "number" and not (target and (f == F_USABLE or f == F_UPGRADES)) then
            filters[#filters + 1] = f
        end
    end

    local classFilters
    if self.category then
        classFilters = self.category.filters
        if self.category.implicitFilter then filters[#filters + 1] = self.category.implicitFilter end
    end

    local text = self.searchBox:GetText() or ""
    local minL, maxL = tonumber(self.minL:GetText()), tonumber(self.maxL:GetText())
    local wantAll = next(suffixState().picks) ~= nil

    self.searched = true
    -- Whom the server's Usable / Upgrades flags were left out for (false:
    -- You, so they were sent). See View:FlagsStale.
    self.searchFor = target or false
    self.upgradeCache = {}
    self.deCache = {}
    self:ForgetLookUps()
    self:ForgetAlt()
    self:Collapse()
    A.Browse:Send({
        searchString = text,
        minLevel = minL,
        maxLevel = maxL,
        filters = filters,
        itemClassFilters = classFilters or {},
    }, wantAll, "browse")
    self.raw = {}
    self:ApplyFilter()
end

---------------------------------------------------------------- Buy bar

function View:BuildBuyBar()
    local p = self.parent
    local bar = F.NewFrame("Frame", nil, p)
    bar:SetPoint("BOTTOMLEFT", self.resultList, "BOTTOMLEFT", 0, -(BAR_H + 6))
    bar:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
    bar:SetHeight(BAR_H)
    M:CreatePanel(bar, "panel")
    self.bar2 = bar

    local icon = Kit.Icon(bar, 28)
    icon:SetPoint("LEFT", bar, "LEFT", 8, 0)
    icon:SetScript("OnEnter", function(b)
        if self.selected then Kit.ItemTooltip(b, self.detailLink, self.selected.key) end
    end)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.dIcon = icon

    local name = M:Label(bar, "", "display", 13, M.color.text)
    name:SetPoint("LEFT", icon, "RIGHT", 10, 0)
    name:SetWidth(200)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    self.dName = name

    -- Under the name: who it's for, and how many your alts already have
    -- ("Your alts already have 60 (Brandy Mae 40)"). Hover: each one.
    local alts = M:Label(bar, "", "body", 11, M.color.textDim)
    alts:SetJustifyH("LEFT")
    alts:SetWordWrap(false)
    alts:Hide()
    self.dAlts = alts
    local altsHover = F.NewFrame("Frame", nil, bar)
    altsHover:SetAllPoints(alts)
    altsHover:EnableMouse(true)
    altsHover:SetScript("OnEnter", function(f) self:AltsTooltip(f) end)
    altsHover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    altsHover:Hide()
    self.dAltsHover = altsHover

    local hint = M:Label(bar, "Click an item to open its listings under it.", "body", 13, M.color.textFaint)
    hint:SetPoint("LEFT", bar, "LEFT", 14, 0)
    self.dHint = hint

    -- Sized to its label, so it leaves room for the stackable total.
    local buy = W:Button(bar, "BUY", "primary", 236, 32)
    buy:SetPoint("RIGHT", bar, "RIGHT", -8, 0)
    buy:SetScript("OnClick", function() self:BuyButton() end)
    self.buyButton = buy

    -- ALTS (AH-20): hover for your characters and this item; a click opens
    -- core's "Which alt?" on it (SRCH-05). Never buys anything.
    -- HISTORY (Gigglestomp 11-11): two weeks of prices and, for
    -- stackables, the price by time of day (UI/History.lua).
    local histBtn = W:Button(bar, "HISTORY", "ghost", 76, 24)
    histBtn:SetPoint("RIGHT", buy, "LEFT", -8, 0)
    histBtn:SetScript("OnClick", function()
        if self.selected and A.History then
            local info = A.KeyInfo(self.selected.key)
            A.History:Show(self.selected.key, info and info.itemName)
        end
    end)
    W.AttachTooltip(histBtn, "Price history",
        "This item's prices over the last two weeks - each day's low, high and average, how many were listed, the vendor price and your own sales - and for cloth, ore and other stackables, its typical price by time of day: when to buy and when to sell. Fills in as you scan.")
    histBtn:Hide()
    self.histBtn = histBtn

    local altsBtn = W:Button(bar, "ALTS", "ghost", 52, 24)
    altsBtn:SetPoint("RIGHT", histBtn, "LEFT", -8, 0)
    altsBtn:SetScript("OnEnter", function(b) self:AltsPanel(b) end)
    altsBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    altsBtn:SetScript("OnClick", function()
        local link = self.detailLink or (self.selected and (A.ListingLink(self.selected.key) or A.LinkFromKey(self.selected.key)))
        if link and F.Alts and F.Alts.ShowItem then
            GameTooltip:Hide()
            F.Alts:ShowItem(link)
        end
    end)
    altsBtn:Hide()
    self.altsBtn = altsBtn

    -- The favorite star (CurseForge 11-15): the game's own favorites, the
    -- same list Blizzard's auction window stars. FAVORITES searches them.
    local fav = F.NewFrame("Button", nil, bar)
    fav:SetSize(24, 24)
    fav.icon = fav:CreateTexture(nil, "ARTWORK")
    fav.icon:SetAllPoints(fav)
    fav:SetScript("OnClick", function() self:ToggleFavorite() end)
    fav:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        local on = A.IsFavorite(self.selected and self.selected.key)
        GameTooltip:AddLine(on and "Favorite (click to remove)" or "Add to favorites", 1, 1, 1)
        GameTooltip:AddLine("FAVORITES above the categories searches every item you starred.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    fav:SetScript("OnLeave", function() GameTooltip:Hide() end)
    fav:Hide()
    self.favBtn = fav
    local favEvents = CreateFrame("Frame")
    pcall(favEvents.RegisterEvent, favEvents, "AUCTION_HOUSE_FAVORITES_UPDATED")
    favEvents:SetScript("OnEvent", function() self:UpdateFavButton() end)

    -- WATCH (Parzival 11-14 / Walord): this item on the sniper's LIVE BOARD
    -- - never bought, just watched while GO is on. Click again to stop.
    local watchBtn = W:Button(bar, "WATCH", "ghost", 76, 24)
    watchBtn:SetScript("OnClick", function() self:WatchSelected() end)
    W.AttachTooltip(watchBtn, "Watch on the sniper's live board",
        "Puts this item on the Sniper's live board: its lowest price, how many are listed and how that moves, every look while GO is on. Never bought. Click again to stop watching.")
    watchBtn:Hide()
    self.watchBtn = watchBtn

    -- Stackables: how many, and what that costs.
    local qtyLabel = Kit.Caption(bar, "QTY", 9)
    -- Beside the name, but held to the icon: the name moves up a little
    -- when the alts line shows under it, the quantity stays put.
    qtyLabel:SetPoint("LEFT", icon, "RIGHT", 10 + 200 + 10, 0)
    local qty = Kit.Input(bar, { width = 70, numeric = true, maxLetters = 6, justify = "RIGHT",
        onChange = function() self:UpdateCommodityTotal() end,
        onEnter = function() self:UpdateCommodityTotal() end })
    qty:SetPoint("LEFT", qtyLabel, "RIGHT", 6, 0)
    local total = M:Label(bar, "", "mono", 12, M.color.text)
    total:SetPoint("LEFT", qty, "RIGHT", 10, 6)
    local unit = M:Label(bar, "", "mono", 10, M.color.textDim)
    unit:SetPoint("TOPLEFT", total, "BOTTOMLEFT", 0, -2)
    self.cQtyLabel, self.cQty, self.cTotal, self.cUnit = qtyLabel, qty, total, unit
    self.cIcon = icon

    self:ShowBarMode(nil)
end

--- BUY's label. QTY filled by clicking a price row (2.8.12, a CurseForge
--- comment 11-21: "the cheapest was 8, clicked buy, spent 70g"): what a
--- click buys, "BUY 9 FOR 72g" ("- NO POPUP" when it won't ask first).
function View:BuyLabel()
    local quick = A.Get("buy.noConfirm", true)
    local n, total = self:AutoFilled()
    if n then
        return string.format("BUY %d FOR %s%s", n, A.MoneyShort(total), quick and " - NO POPUP" or "")
    end
    return quick and "BUY (NO VERIFY PURCHASE POPUP)" or "BUY"
end

--- QTY filled by clicking a price row and not changed since: how many and
--- what they cost (the Total line's), else nil.
function View:AutoFilled()
    local a = self.autoFill
    if not (a and self.commodity and self.selected and self.cQty) then return nil end
    if tonumber(self.cQty:GetText()) ~= a.n or A.KeyId(self.selected.key) ~= a.key then
        self.autoFill = nil
        return nil
    end
    local n = self.commodityQty or 0
    if n < 1 then return nil end
    return n, self.commodityTotal or 0
end

--- BUY's label from now (QTY or the total moved); sized so it all shows.
function View:UpdateBuyLabel()
    local b = self.buyButton
    if not b then return end
    b:SetText(self:BuyLabel())
    local fs = b.label or (b.GetFontString and b:GetFontString())
    local w = fs and fs.GetStringWidth and fs:GetStringWidth() or 0
    b:SetWidth(math.max(236, math.floor(w + 24)))
end

function View:ShowBarMode(mode)
    local commodity = mode == "commodity"
    for _, w in ipairs({ self.cQtyLabel, self.cQty, self.cTotal, self.cUnit }) do w:SetShown(commodity) end
    self.buyButton:SetShown(mode ~= nil)
    if self.histBtn then self.histBtn:SetShown(mode ~= nil) end
    self.dIcon:SetShown(mode ~= nil)
    self.dName:SetShown(mode ~= nil)
    self.dHint:SetShown(mode == nil)
    self:UpdateBuyLabel()
    self.barMode = mode
    self:UpdateAltsButton()
    self:UpdateAltsLine()
end

------------------------------------------------- Your alts already have

--- What your alts hold of an item (core's F.Alts:Who: included, this
--- faction): { n, top = { display, total }, alts = Who's rows }, or nil.
--- Kept per item until core says an alt's data changed.
function View:AltsHave(itemID)
    if not itemID then return nil end
    local hit = self.haveCache[itemID]
    if hit ~= nil then return hit or nil end
    local Alts = F.Alts
    if not (Alts and Alts.Who) or (Alts.Enabled and not Alts:Enabled()) then return nil end
    local ok, w = pcall(Alts.Who, Alts, itemID)
    if not ok or type(w) ~= "table" or (w.altTotal or 0) <= 0 then
        self.haveCache[itemID] = false
        return nil
    end
    local out = { n = w.altTotal, alts = w.alts or {}, oldest = w.oldest }
    local top = out.alts[1]
    if top then out.top = { key = top.key, display = top.display or top.name, total = top.total } end
    self.haveCache[itemID] = out
    return out
end

--- How many are being bought now (the stackable box, else one).
function View:BuyingQty()
    if self.commodity then return math.max(1, tonumber(self.cQty and self.cQty:GetText()) or 1) end
    return 1
end

--- "Your alts already have 60 (Brandy Mae 40)", or nil when they have none.
function View:AltsHaveText(itemID)
    local have = self:AltsHave(itemID)
    if not have then return nil end
    local text = "Your alts already have " .. have.n
    if have.top then
        text = text .. " (" .. have.top.display .. ((#have.alts > 1) and (" " .. have.top.total) or "") .. ")"
    end
    return text, have
end

--- The line under the item's name in the buy bar: who it's for, and the
--- alts' count - amber once they hold at least as many as you're buying.
function View:UpdateAltsLine()
    local line, hover = self.dAlts, self.dAltsHover
    if not line then return end
    local itemID = self.selected and self.selected.key and self.selected.key.itemID
    local parts = {}
    if itemID and self.barMode then
        if self.target and A.ShopFor then
            parts[#parts + 1] = A.ccRole("accent") .. "For " .. A.ShopFor:ShortName(self.target) .. "|r"
        end
        local text, have = self:AltsHaveText(itemID)
        if text then
            local role = have.n >= self:BuyingQty() and "amber" or "textDim"
            parts[#parts + 1] = A.ccRole(role) .. text .. "|r"
        end
    end
    local show = #parts > 0
    line:SetText(table.concat(parts, A.ccRole("textDim") .. " \194\183 |r"))
    line:SetShown(show)
    hover:SetShown(show)
    -- The name moves up a little to make room.
    self.dName:ClearAllPoints()
    self.dName:SetPoint("LEFT", self.dIcon, "RIGHT", 10, show and 7 or 0)
    -- A stackable: the name stops short of the QTY box (PlaceCommodity).
    if self.barMode == "commodity" and self.cQtyLabel then
        self.dName:SetPoint("RIGHT", self.cQtyLabel, "LEFT", -10, 0)
    end
    if show then
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", self.dName, "BOTTOMLEFT", 0, -2)
        -- Stackables have the quantity beside the name: the line keeps to
        -- the name's width. Anything else has room up to BUY.
        if self.barMode == "commodity" then
            line:SetWidth(self.dName:GetWidth() or 200)
        else
            local right = (self.watchBtn and self.watchBtn:IsShown() and self.watchBtn)
                or ((self.altsBtn and self.altsBtn:IsShown()) and self.altsBtn) or self.buyButton
            line:SetPoint("RIGHT", right, "LEFT", -12, 0)
        end
    end
end

--- Hover on that line: each alt that has it, where, and how old it is.
function View:AltsTooltip(owner)
    local itemID = self.selected and self.selected.key and self.selected.key.itemID
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    local Shop, Alts = A.ShopFor, F.Alts
    if self.target and Shop then
        Kit.TipLine("Buying for " .. Shop:Name(self.target), "tipTitle")
        Kit.TipLine(Shop.BoughtText and Shop.BoughtText("them")
            or "What you buy here is set aside for them in your bags, ready to mail.", "tipBody", true)
    end
    local have = itemID and self:AltsHave(itemID)
    if have then
        if self.target then GameTooltip:AddLine(" ") end
        Kit.TipLine("Your alts already have " .. have.n, "tipTitle")
        local shown = 0
        for _, e in ipairs(have.alts) do
            shown = shown + 1
            if shown > 8 then
                Kit.TipLine("and " .. (#have.alts - 8) .. " more", "tipMuted")
                break
            end
            local where = {}
            if (e.bags or 0) + (e.keys or 0) > 0 then where[#where + 1] = "bags " .. (e.bags + (e.keys or 0)) end
            if (e.bank or 0) > 0 then where[#where + 1] = "bank " .. e.bank end
            if (e.equip or 0) > 0 then where[#where + 1] = "worn " .. e.equip end
            local age
            if Alts and Alts.AgeText then
                local ok, t = pcall(Alts.AgeText, Alts, e.key, (e.bank or 0) > 0 and (e.bags or 0) == 0 and "bank" or "bags", { color = true })
                if ok and t and t ~= "" then age = t end
            end
            local r, g, b = Kit.TipRGB("tipBody")
            GameTooltip:AddDoubleLine(e.display or e.name or e.key,
                e.total .. "  " .. A.ccRole("textDim") .. table.concat(where, ", ") .. (age and ("  " .. age) or "") .. "|r",
                r, g, b, r, g, b)
        end
    end
    GameTooltip:Show()
end

--- The lines added to the buy confirm box: who it's for, and the alts'
--- count (amber when they already have as many as you're buying).
function View:BuyNote(qty)
    local lines = {}
    if self.target and A.ShopFor then
        lines[#lines + 1] = A.ccRole("accent") .. "For " .. A.ShopFor:Name(self.target)
            .. (A.SetsAside("auction") and ":|r set aside in your bags for them." or ":|r mail it to them.")
    end
    local itemID = self.selected and self.selected.key and self.selected.key.itemID
    local text, have = self:AltsHaveText(itemID)
    if text then
        lines[#lines + 1] = A.ccRole(have.n >= (qty or 1) and "amber" or "textDim") .. text .. "|r"
    end
    return #lines > 0 and table.concat(lines, "\n") or nil
end

function View:Collapse()
    self.selected, self.listings, self.selectedListing, self.detailLink = nil, nil, nil, nil
    self:ShowBarMode(nil)
end

--- Click on an item: open its listings under it, or close them.
function View:Toggle(item)
    if self.selected and A.KeyId(self.selected.key) == A.KeyId(item.key) then
        self:Collapse()
        self.keepScroll = true
        self:ApplyFilter()
        return
    end
    self:Select(item)
end

function View:Select(item)
    if not item then return end
    self.autoFill = nil   -- (QTY starts again: BUY's plain label - View:AutoFilled)
    self.selected = item
    self.selectedListing = nil
    self.detailLink = nil
    self.listings = nil
    local info = A.KeyInfo(item.key)
    self.commodity = info and info.isCommodity
    self.dIcon:SetItem(info and info.icon, info and info.quality)
    self.dName:SetText(info and info.name or "...")
    self.dName:SetTextColor(unpackColor(M.quality[info and info.quality or 1] or M.color.text))
    self:ShowBarMode(self.commodity and "commodity" or "item")
    -- Always start at 1: a bigger number is something you type on purpose.
    if self.commodity then self.cQty:SetText("1") end
    self:UpdateBuyLabel()
    A.Search:Request(item.key, "buy", true)
    self.keepScroll = true
    self:ApplyFilter()
end

function View:LoadListings()
    local item = self.selected
    if not item then return end
    local key = item.key
    local out = {}
    if self.commodity then
        local itemID = key.itemID
        for i = 1, AH.GetNumCommoditySearchResults(itemID) do
            local r = AH.GetCommoditySearchResultInfo(itemID, i)
            if r then
                out[#out + 1] = { listing = true, commodity = true, price = r.unitPrice, qty = r.quantity,
                    mine = r.containsOwnerItem and (r.numOwnerItems or 0) >= r.quantity,
                    ownQty = r.numOwnerItems or 0 }
            end
        end
    else
        for i = 1, AH.GetNumItemSearchResults(key) do
            local r = AH.GetItemSearchResultInfo(key, i)
            -- One you've just bought: the game's copy of the results can
            -- still list it (buying it again only got "Internal auction
            -- error." - Equinox 11-19).
            if r and not (A.Buy and A.Buy.Won and A.Buy.Won(r.auctionID)) then
                out[#out + 1] = { listing = true, auctionID = r.auctionID, price = r.buyoutAmount,
                    qty = A.ItemResultAvail(r, key.itemID), timeLeft = r.timeLeft, link = r.itemLink, mine = r.containsOwnerItem }
                if not self.detailLink and r.itemLink then self.detailLink = r.itemLink end
                A.RememberLink(key, r.itemLink)
            end
        end
    end
    self.listings = out
    -- Which of them carry an enchant (2.8.13).
    if Ench and not self.commodity then Ench.Note(key, out) end
    if self.meUp then self.meUp[A.KeyId(key)] = nil end
    if self.commodity then
        self:UpdateCommodityTotal(true)
    elseif #out > 0 then
        -- The open item's AVAILABLE: every listing counted, as Blizzard's
        -- window shows it (the search's own total counts price groups).
        local total = 0
        for _, l in ipairs(out) do total = total + (l.qty or 1) end
        for _, r in ipairs(self.raw or {}) do
            if A.KeyId(r.itemKey) == A.KeyId(key) then r.totalQuantity = total end
        end
        item.totalQuantity = total
    end
    self.keepScroll = true
    self:ApplyFilter()
end

function View:MoreListings()
    local item = self.selected
    if not item then return end
    -- Only for the list you're looking at (Tibero 11-18: with an item still
    -- picked in Browse but the Sniper tab open, every LOOP answer redrew the
    -- hidden list, and each redraw asked for MORE of it - one wasted
    -- auction house message after every loop search).
    if not (self.resultList and self.resultList:IsVisible()) then return end
    local was = A.From("Browse")
    if self.commodity then
        if not AH.HasFullCommoditySearchResults(item.key.itemID) then
            AH.RequestMoreCommoditySearchResults(item.key.itemID)
        end
    elseif not AH.HasFullItemSearchResults(item.key) then
        AH.RequestMoreItemSearchResults(item.key)
    end
    A.From(was)
end

--- Cheapest-first total for the typed quantity, highlighting the tiers it
--- takes, the way Blizzard's window does.
function View:UpdateCommodityTotal(noRedraw)
    local want = tonumber(self.cQty:GetText()) or 0
    local left, total, running = want, 0, 0
    for _, row in ipairs(self.listings or {}) do
        local buyable = row.qty - (row.ownQty or 0)
        running = running + buyable * row.price
        row.cumulativeTotal = running
        row.included = false
        if left > 0 and buyable > 0 then
            local take = math.min(left, buyable)
            total = total + take * row.price
            left = left - take
            row.included = true
        end
    end
    self.commodityTotal = total
    self.commodityQty = want - left
    -- Filled by clicking a price row (2.8.12): the Total line says how many
    -- it is for, in amber, and the line under it where the number came from.
    local filled = self:AutoFilled()
    if filled then
        self.cTotal:SetText(A.ccRole("amber") .. "Total  " .. A.Money(total) .. "  for " .. filled .. "|r")
    else
        self.cTotal:SetText(want > 0 and ("Total  " .. A.Money(total)) or "")
    end
    if want > 0 and left > 0 and self.listings then
        self.cUnit:SetText(string.format(A.ccRole("danger") .. "Only %d for sale|r", want - left))
    elseif filled then
        self.cUnit:SetText("Each  " .. A.MoneyPlain(math.ceil(total / want)) .. "  " .. A.ccRole("textDim")
            .. "(QTY filled to the price you clicked)|r")
    elseif want > 0 then
        self.cUnit:SetText("Each  " .. A.MoneyPlain(math.ceil(total / want)))
    else
        self.cUnit:SetText("")
    end
    self:UpdateBuyLabel()
    -- Amber once your alts hold as many as you're about to buy.
    self:UpdateAltsLine()
    if not noRedraw then self.resultList:Refresh() end
end

function View:ClickListing(row)
    if not row or row.loading or row.none then return end
    if row.commodity then
        -- Wrest (11-08): a click fills the amount with everything up to and
        -- including this price, as Blizzard's window does - ready for BUY,
        -- never bought by the click itself. (A double-click that raised the
        -- amount this way always asks first: View:DoubleClickListing.)
        self:FillUpTo(row)
        return
    else
        self.selectedListing = row
        self.resultList:Refresh()
    end
end

--- Everything for sale (not yours) from the cheapest up to and including
--- `row`'s price, in the amount box. Returns the amount before and after.
function View:FillUpTo(row)
    if not (self.cQty and self.listings) then return end
    local before = tonumber(self.cQty:GetText()) or 0
    local n = 0
    for _, r in ipairs(self.listings) do
        if r.commodity or r.qty then
            n = n + math.max(0, (r.qty or 0) - (r.ownQty or 0))
        end
        if r == row then break end
    end
    if n < 1 then return before, before end
    self.cQty:SetText(tostring(n))
    -- (BUY and the Total line say so until QTY changes - View:AutoFilled.)
    self.autoFill = { n = n, key = A.KeyId(self.selected and self.selected.key) }
    -- Both clicks of a double-click fill: keep the amount from before the
    -- first one, so the double-click knows it was raised.
    local f = self.filledAt
    if f and GetTime() - f.at < 1 then before = f.before end
    self.filledAt = { before = before, after = n, at = GetTime() }
    self:UpdateCommodityTotal()
    return before, n
end

function View:DoubleClickListing(row)
    if not row or row.loading or row.none or not A.Get("buy.doubleClick", true) then return end
    local confirm = not A.Get("buy.doubleClickNoConfirm", false)
    self:ClickListing(row)
    if row.commodity then
        -- The first click of this double-click filled the amount up to this
        -- price: if that raised it, ask - one double-click on a high price
        -- must never buy hundreds unasked.
        local f = self.filledAt
        if f and GetTime() - f.at < 1 and f.after > f.before then confirm = true end
        self:BuyCommodity(confirm)
    else
        self:BuyListing(row, confirm)
    end
end

function View:BuyListing(row, confirm)
    -- One purchase at a time: a second click while the server is still
    -- answering the first was a second, real purchase (red error text,
    -- then the coin sound - Walord, 10-05).
    if A.Buy:IsBusy() then A.Say("still buying - wait a moment.") return end
    if not row or row.mine then
        if row and row.mine then A.Say("that one is yours.") end
        return
    end
    if not row.price then A.Say("that listing is bid only.") return end
    local info = A.KeyInfo(self.selected.key)
    -- Shopping for an alt: noted for it once bought (Buy.lua). The
    -- confirm box (when on) says so, and what your alts already have.
    local target = self:SyncTarget()
    A.Buy:Item(row.auctionID, row.price, row.link or (info and info.name), confirm,
        { itemID = self.selected.key.itemID, forKey = target, note = confirm and self:BuyNote(1) or nil })
end

function View:BuyCommodity(confirm)
    local qty = self.commodityQty or 0
    if qty < 1 then A.Say("type how many you want first.") return end
    local info = A.KeyInfo(self.selected.key)
    local target = self:SyncTarget()
    A.Buy:Commodity(self.selected.key.itemID, qty, self.commodityTotal, info and info.name, confirm, nil,
        { forKey = target, note = confirm and self:BuyNote(qty) or nil })
end

function View:BuyButton()
    if not self.selected then return end
    local confirm = not A.Get("buy.noConfirm", true)
    if self.commodity then
        self:BuyCommodity(confirm)
        return
    end
    local row = self.selectedListing
    if not row then
        if self:RollsDiffer() then
            -- Random-suffix gear: the listings under one line can be
            -- different rolls ("may vary in stats", Blizzard's tooltip
            -- says). With none picked, buying "the cheapest" could buy a
            -- roll you never looked at - pick one, as Blizzard's window has
            -- you do.
            A.Say("these listings have different stats - click the one you want, then BUY.")
            return
        end
        -- Enchanted only: the cheapest of the listings shown (2.8.13).
        local enchOnly = state().enchOnly and Ench
        for _, r in ipairs(self.listings or {}) do
            if not r.mine and r.price and not (enchOnly and Ench.IdOf(r.link) == 0) then row = r break end
        end
    end
    if not row then A.Say("nothing to buy here.") return end
    self:BuyListing(row, confirm)
end

--- Do the open item's buyable listings differ in stats? Their suffix
--- (the roll) differs, or core reads different stats from their
--- tooltips. Unknown (a listing without a link, a tooltip still loading)
--- counts as different: better one extra click than the wrong item.
function View:RollsDiffer(lenient)
    local UP = F.Upgrade
    local suffixOf = UP and UP.SuffixOf
    local statsOf = UP and UP.FullStatsOf
    local first
    for _, r in ipairs(self.listings or {}) do
        -- `lenient` (showing, not buying): every listing, yours too, and
        -- one we can't read yet is left out instead of counting as different.
        local look = lenient and not r.loading and not r.none or (not lenient and not r.mine and r.price)
        if look and not r.link and not lenient then return true end
        if look and r.link then
            local sig = suffixOf and tostring(suffixOf(r.link)) or ""
            local skip = false
            if statsOf then
                local st, pending = statsOf(r.link)
                if pending then
                    if not lenient then return true end
                    skip = true
                end
                local parts = {}
                for k, v in pairs(st or {}) do parts[#parts + 1] = tostring(k) .. "=" .. tostring(v) end
                table.sort(parts)
                sig = sig .. "|" .. table.concat(parts, ",")
            end
            if not skip then
                if first == nil then first = sig elseif sig ~= first then return true end
            end
        end
    end
    return false
end

--- Is this line a group of different rolls? Random-suffix gear always is
--- (its key carries the suffix); any other item once its open listings
--- turn out to differ.
--- The stat changes of a line whose rolls vary, from the listings we've
--- seen: all of them when it's the open line, else the one remembered
--- for it. nil when none has been seen.
function View:VariesText(item)
    local list, alts = self:RollDeltas(item)
    -- Shopping for an alt: the alt's cell, as a plain line's is.
    if self.target and alts then return self:AltRollsText(alts) end
    if list and #list > 0 then return A.Upgrade.FormatRange(list) end
    return nil
end

--- A random-suffix line's cell while shopping for an alt (CompareAlt
--- answers for its rolls): one roll it can wear exactly as a plain line
--- shows ("at 23 +4.2 | 0 | -9"); several as a range with "at N" (the
--- soonest) when every one is for later; none it can wear: why ("at 40",
--- "can't use", "?"). SkullCandyEdit 11-24: shopping for a feral druid
--- from a mage, "Dwarven Magestaff of Strength" was compared with the
--- mage's own staff, with no "at N".
function View:AltRollsText(alts)
    local fit = {}
    for _, r in ipairs(alts or {}) do
        if r.deltas and r.wear ~= false and not r.unknown then fit[#fit + 1] = r end
    end
    if #fit == 0 then
        local text = alts and alts[1] and A.Upgrade.FormatAlt(alts[1]) or ""
        return text ~= "" and text or nil
    end
    if #fit == 1 then return A.Upgrade.FormatAlt(fit[1]) end
    local list, soonest, allLater, unsure = {}, nil, true, false
    for _, r in ipairs(fit) do
        list[#list + 1] = r.deltas
        if (r.later or 0) > 0 and r.reqLevel then
            soonest = soonest and math.min(soonest, r.reqLevel) or r.reqLevel
        else
            allLater = false
        end
        if r.wear == nil then unsure = true end
    end
    local dim = A.ccRole("textDim")
    local pre = ""
    if allLater and soonest then
        pre = dim .. "at " .. soonest .. "|r "
    elseif unsure then
        pre = dim .. "?|r "
    end
    return pre .. A.Upgrade.FormatRange(list, pre ~= "")
end

--- Each known roll's deltas for a line whose rolls vary (VariesText; the
--- UPGRADE sort, 2.8.15), or nil when none has been seen.
function View:RollDeltas(item)
    local key = item and item.key
    if not (key and A.Upgrade and A.Upgrade.FormatRange) then return nil end
    local links = {}
    if self.selected and self.listings and A.KeyId(self.selected.key) == A.KeyId(key) then
        for _, l in ipairs(self.listings) do
            if l.link and not l.mine then links[#links + 1] = l.link end
        end
    end
    -- Every roll looked up for it (the "look up stat ranges" setting).
    if #links == 0 and A.RangeLinks then
        local all = A.RangeLinks(key)
        if all then for _, l in ipairs(all) do links[#links + 1] = l end end
    end
    if #links == 0 and A.ListingLink then
        local real = A.ListingLink(key)
        if real then links[1] = real end
    end
    if #links == 0 then return nil end
    -- Shopping for an alt: its own comparison (level, gear, stats); a roll
    -- it can't wear isn't in the range. Second value: every answer, for
    -- the cell when none fits ("at 24", "can't use", "?").
    if self.target then
        local profile = self.targetProfile
        if not profile then return nil, { { unknown = true } } end
        local list, alts, seen = {}, {}, {}
        for _, link in ipairs(links) do
            if not seen[link] then
                seen[link] = true
                local res = A.Upgrade:CompareAlt(link, profile)
                if res then
                    if res.pending then
                        self.rangeWait = true
                    else
                        alts[#alts + 1] = res
                        if res.deltas and res.wear ~= false and not res.unknown then list[#list + 1] = res.deltas end
                    end
                end
            end
        end
        return (#list > 0) and list or nil, alts
    end
    local list, seen = {}, {}
    for _, link in ipairs(links) do
        if not seen[link] then
            seen[link] = true
            local d, pending = A.Upgrade:Compare(link)
            if type(d) == "table" and #d > 0 then
                list[#list + 1] = d
            elseif pending then
                -- Its item data is still on the way: redrawn when it
                -- arrives (ITEM_DATA, 2.8.15) - it used to wait for a hover.
                self.rangeWait = true
            end
        end
    end
    if #list == 0 then return nil end
    return list
end

--- A plain (not random-suffix) line's deltas: the item as it comes, plus
--- each enchanted listing seen under it with its enchant counted - so a
--- line of bracers with a "+3 Strength" listing shows "0~+3" (SkullCandyEdit
--- 11-24: the line was only ever compared bare, so Str said 0). Just the
--- line's own deltas when none is enchanted or enchants aren't counted
--- (Auction » Upgrades). nil when there's nothing to compare.
function View:LineDeltas(item, info)
    local d = self:Deltas(item, info)
    local g = Ench and Ench.Counts() and Ench.Group(item.key)
    if not (g and g.n > 0) then return d and { d } or nil end
    local list = {}
    -- (Every listing enchanted: the bare item isn't for sale.)
    if d and (g.total == nil or g.total > g.n) then list[1] = d end
    for _, l in ipairs(g.list) do
        local e, pending = A.Upgrade:Compare(l.link)
        if type(e) == "table" and #e > 0 then
            list[#list + 1] = e
        elseif pending then
            self.rangeWait = true
        end
    end
    if #list == 0 then return d and { d } or nil end
    return list
end

--- The UPGRADE cell of a plain line: a range when its listings differ.
function View:LineUpText(item, info)
    local list = self:LineDeltas(item, info)
    if not list then return "" end
    if #list == 1 then return A.Upgrade.Format(list[1]) end
    return A.Upgrade.FormatRange(list)
end

--- "Look up stat ranges for every gear line" (browse.lookUpRanges, off by
--- default - SkullCandyEdit 11-14: "a toggle that looks through all of
--- those before"): after a search, each random-suffix line not looked up
--- in the last 10 minutes gets its listings fetched quietly - at most
--- RANGE_MAX lines a search, as "range" searches (they wait while the
--- sniper runs: Sniper.lua's Search.defer).
--- 2.8.15 (SkullCandyEdit 11-24: "items don't actually get analyzed fully
--- on their own"): the server answers a search for one suffix under the
--- plain item's key (suffix 0), with every suffix's listings. Only an
--- answer under the very line's key was used, so most lines stayed
--- "varies - open" for good - asked once, never filled, never asked again;
--- pointing at one fixed it, as its search hands on what the game holds
--- under the line's own key. Now every answer for the item, under any key
--- and whoever asked, is sorted onto its lines by the listings' names
--- (View:NoteLookUp), and a line still not filled is asked again
--- (RANGE_TRIES in all). self.rangeAsked[id] is { key, at, tries, done }.
local RANGE_MAX, RANGE_LIFE = 40, 600
local RANGE_TRIES, RANGE_RETRY = 3, 5
View.RANGE_MAX, View.RANGE_TRIES, View.RANGE_RETRY = RANGE_MAX, RANGE_TRIES, RANGE_RETRY
View.RANGE_LIFE = RANGE_LIFE
function View:LookUpRanges(results)
    if not A.Get("browse.lookUpRanges", false) or type(results) ~= "table" then return end
    self.rangeAsked = self.rangeAsked or {}
    self.rangeN = self.rangeN or 0
    local n, now = 0, GetTime()
    for _, item in ipairs(results) do
        local key = item and item.itemKey
        if key and (key.itemSuffix or 0) ~= 0 then
            local id = A.KeyId(key)
            local _, at = A.RangeLinks(key)
            local st = self.rangeAsked[id]
            if at and now - at < RANGE_LIFE then
                if st then st.done = true end
            elseif not st then
                if self.rangeN < RANGE_MAX then
                    self.rangeAsked[id] = { key = key, at = now, tries = 1 }
                    self.rangeN = self.rangeN + 1
                    A.Search:Request(key, "range")
                    n = n + 1
                end
            elseif (st.done or st.tries < RANGE_TRIES) and now - st.at >= RANGE_RETRY
                and not A.Search:Has("range", key) then
                -- Not filled yet (or looked up too long ago): once more.
                if st.done then st.done, st.tries = nil, 0 end
                st.at, st.tries = now, st.tries + 1
                A.Search:Request(key, "range")
                n = n + 1
            end
        end
    end
    return n
end

--- A new search: the look-ups (stat ranges, enchants) start over, with
--- their caps.
function View:ForgetLookUps()
    self.enchAsked, self.enchAskedN = {}, 0
    self.rangeAsked, self.rangeN = {}, 0
    self.lookPool, self.rangeWait, self.rangeWaitN = {}, nil, 0
end

function View:Varies(item)
    local key = item and item.key
    if not key then return false end
    if (key.itemSuffix or 0) ~= 0 then return true end
    if self.selected and self.listings and #self.listings > 1
        and A.KeyId(self.selected.key) == A.KeyId(key) then
        return self:RollsDiffer(true)
    end
    return false
end

------------------------------------------------------------------ Wiring

local pendingRedraw
local function redrawSoon(v)
    if pendingRedraw then return end
    pendingRedraw = true
    C_Timer.After(0.15, function()
        pendingRedraw = false
        -- Sorted by UPGRADE while the look-ups fill lines in: the rows'
        -- text is brought up to date, but the order waits until the mouse
        -- leaves the list - a row doesn't jump away from under it (2.8.15).
        local list = v.resultList
        if v.sortKey == "upgrade" and v.parent:IsVisible() and list and list.IsMouseOver
            and list:IsMouseOver() and list.Refresh then
            list:Refresh()
            C_Timer.After(0.35, function() redrawSoon(v) end)
            return
        end
        if v.parent:IsVisible() then
            v.keepScroll = true
            v:ApplyFilter()
            if v.selected then
                local info = A.KeyInfo(v.selected.key)
                if info then
                    v.dName:SetText(info.name)
                    v.dIcon:SetItem(info.icon, info.quality)
                end
            end
        end
    end)
end

------------------------------------------------- Look-ups' answers (2.8.15)
-- An item search's answer, whatever key it came under (the server answers
-- one suffix's search under the plain item, with every suffix's listings)
-- and whoever asked for it (these look-ups, a hover, an opened line, the
-- sniper): its listings are kept per item while a line of it waits, and
-- each waiting line - stat range or enchants - takes the ones that are
-- its own. One answer can fill several lines; their queued searches are
-- then dropped (fewer of the server's 100 a minute).

--- The name a link shows ("Chrome Ring of Agility"), or nil.
local function nameOf(link)
    if type(link) ~= "string" or (issecretvalue and issecretvalue(link)) then return nil end
    local n = link:match("|h%[(.-)%]|h")
    if n == "" then return nil end
    return n
end

--- A listing's random suffix: by its name (Core's A.SuffixOf), else by
--- its own key when the answer came under the plain item (an answer under
--- a suffix's key may just repeat it). nil: none, or can't tell yet.
local function rollSuffix(itemID, row)
    if row.sfx then return row.sfx end
    local s = A.SuffixOf and A.SuffixOf(itemID, row.link)
    if type(s) ~= "number" or s == 0 then
        local k = row.key
        s = row.fromSuffix == 0 and type(k) == "table" and tonumber(k.itemSuffix) or nil
    end
    if s == 0 then s = nil end
    row.sfx = s   -- (only an answer is kept: a name may load later)
    return s
end

--- Is this listing the line's? The same name ("Chrome Ring of Agility"),
--- or else the same suffix. One whose suffix can't be told goes with a
--- line of the plain item, or with the line whose own search brought it
--- - unless the names say it's another roll. (A line's name can come
--- without its suffix while the item loads: then only the suffix counts.)
local function fits(st, id, row, lineName)
    if lineName and row.name and row.name == lineName then return true end
    local want = st.key.itemSuffix or 0
    local s = rollSuffix(st.key.itemID, row)
    if want == 0 then return s == nil end
    if s then return s == want end
    if lineName and row.name and lineName:find(" of ", 1, true) then return false end
    return row.from == id
end

--- Is a line of this item still waiting on a look-up? (nil: any item)
function View:LookUpOpen(itemID)
    for _, t in ipairs({ self.rangeAsked or {}, self.enchAsked or {} }) do
        for _, st in pairs(t) do
            if type(st) == "table" and not st.done and (itemID == nil or st.key.itemID == itemID) then return true end
        end
    end
    return false
end

--- An item search's answer for `key`: kept for the item's waiting lines,
--- then given out (ResolveLookUps). Returns how many lines it filled.
function View:NoteLookUp(key)
    if not (key and key.itemID) or not self:LookUpOpen(key.itemID) then return 0 end
    self.lookPool = self.lookPool or {}
    local pool = self.lookPool[key.itemID] or {}
    self.lookPool[key.itemID] = pool
    local from = A.KeyId(key)
    -- This key's earlier answer is replaced by this one.
    for i = #pool, 1, -1 do
        if pool[i].from == from then table.remove(pool, i) end
    end
    local seen = {}
    for _, row in ipairs(pool) do seen[row.id] = true end
    for i = 1, AH.GetNumItemSearchResults(key) do
        local res = AH.GetItemSearchResultInfo(key, i)
        local link = res and res.itemLink
        if type(link) == "string" then
            local rid = res.auctionID and ("a" .. tostring(res.auctionID)) or (link .. "|" .. tostring(res.buyoutAmount))
            if not seen[rid] then
                seen[rid] = true
                pool[#pool + 1] = { id = rid, link = link, name = nameOf(link), price = res.buyoutAmount,
                    mine = res.containsOwnerItem, key = res.itemKey, from = from, fromSuffix = key.itemSuffix or 0 }
            end
        end
    end
    return self:ResolveLookUps(key.itemID)
end

--- Give the item's kept listings to its waiting lines: a stat range for
--- each random-suffix line with listings of its roll, the enchants noted
--- for each gear line. Lines filled are redrawn.
function View:ResolveLookUps(itemID)
    local pool = itemID and self.lookPool and self.lookPool[itemID]
    if not pool or #pool == 0 then return 0 end
    local function rowsFor(st, id)
        local info = A.KeyInfo(st.key)
        local lineName = info and info.name
        if type(lineName) ~= "string" or lineName == "" or (issecretvalue and issecretvalue(lineName)) then
            lineName = nil
        end
        local rows = {}
        for _, row in ipairs(pool) do
            if fits(st, id, row, lineName) then rows[#rows + 1] = row end
        end
        return rows
    end
    local n = 0
    if A.RememberRange then
        for id, st in pairs(self.rangeAsked or {}) do
            if type(st) == "table" and not st.done and st.key.itemID == itemID then
                local links, own = {}, {}
                for _, row in ipairs(rowsFor(st, id)) do
                    if row.mine then own[#own + 1] = row.link else links[#links + 1] = row.link end
                end
                -- (Only yours listed: yours still shows the roll.)
                if #links == 0 then links = own end
                if #links > 0 then
                    A.RememberRange(st.key, links)
                    st.done = true
                    n = n + 1
                end
            end
        end
    end
    if Ench then
        for id, st in pairs(self.enchAsked or {}) do
            if type(st) == "table" and not st.done and st.key.itemID == itemID then
                local rows = rowsFor(st, id)
                if #rows > 0 then
                    Ench.Note(st.key, rows)
                    if self.meUp then self.meUp[id] = nil end
                    st.done = true
                    n = n + 1
                end
            end
        end
    end
    if n == 0 then return 0 end
    -- Their searches not sent yet aren't needed any more.
    for _, t in ipairs({ self.rangeAsked or {}, self.enchAsked or {} }) do
        for id, st in pairs(t) do
            if type(st) == "table" and st.done and st.key.itemID == itemID then
                local r, e = self.rangeAsked and self.rangeAsked[id], self.enchAsked and self.enchAsked[id]
                local waits = (type(r) == "table" and not r.done) or (type(e) == "table" and not e.done)
                if not waits then A.Search:Unqueue("range", st.key) end
            end
        end
    end
    if self.parent then redrawSoon(self) end
    return n
end

--- A line asked and not filled whose search is no longer out: it can be
--- asked again (after RANGE_RETRY / ENCH_RETRY).
function View:LookUpStalled()
    for _, t in ipairs({ { self.rangeAsked, RANGE_TRIES }, { self.enchAsked, ENCH_TRIES } }) do
        for _, st in pairs(t[1] or {}) do
            if type(st) == "table" and not st.done and st.tries < t[2] and not A.Search:Has("range", st.key) then
                return true
            end
        end
    end
    return false
end

--- Look again in a few seconds: lines whose answer didn't fill them (a
--- search lost, item data still loading) are asked again or redrawn.
local LOOK_AGAIN, LOOK_WAIT_MAX = 5, 6
function View:LookUpKick()
    if self.lookKicked then return end
    self.lookKicked = true
    C_Timer.After(LOOK_AGAIN, function()
        self.lookKicked = nil
        self:LookUpPass()
    end)
end

--- Results in look-up order: the lines on screen first, then the rest
--- (SkullCandyEdit 11-25: with 42 suffixes hidden and Upgrades for me on,
--- the 40 look-ups a search gets went to lines that weren't even shown -
--- about 10 filled, then nothing).
function View:LookOrder(results)
    local shown = self.shownRaw
    if type(results) ~= "table" or type(shown) ~= "table" then return results end
    local first, rest = {}, {}
    for _, r in ipairs(results) do
        if shown[r] then first[#first + 1] = r else rest[#rest + 1] = r end
    end
    for _, r in ipairs(rest) do first[#first + 1] = r end
    return first
end

function View:LookUpPass()
    if not A.IsOpen() then return end
    for itemID in pairs(self.lookPool or {}) do
        if self:LookUpOpen(itemID) then self:ResolveLookUps(itemID) end
    end
    self:LookUpRanges(self:LookOrder(self.raw))
    self:LookUpEnchants(self.raw)
    local redraw = self:WantEnchants() and state().enchOnly   -- (the status line's count)
    local again = self:LookUpStalled()
    -- Stats whose item data was still loading: drawn again, a few times.
    if self.rangeWait and (self.rangeWaitN or 0) < LOOK_WAIT_MAX then
        self.rangeWaitN = (self.rangeWaitN or 0) + 1
        self.rangeWait = nil
        redraw, again = true, true
    end
    if redraw and self.parent then redrawSoon(self) end
    if again then self:LookUpKick() end
end

function View:Wire()
    A:On("BROWSE_STARTED", function()
        if A.Browse.owner == "browse" then self:ApplyFilter() end
    end)
    A:On("BROWSE_UPDATED", function(results)
        if A.Browse.owner ~= "browse" then return end
        self.raw = results
        self.keepScroll = true
        self:ApplyFilter()
        self:LookUpRanges(self:LookOrder(results))
    end)
    A:On("BROWSE_FAILED", function()
        if A.Browse.owner == "browse" then A.Window:SetStatus("The search failed. Try again in a moment.") end
    end)
    A:On("ITEM_INFO", function(itemID)
        infoGen = infoGen + 1
        -- (A line's own name now known: its listings can be told apart.)
        if itemID and self.lookPool and self.lookPool[itemID] and self:LookUpOpen(itemID) then
            self:ResolveLookUps(itemID)
        end
        redrawSoon(self)
    end)
    -- An item's own data arrived (Query.lua, 2.8.15): listings waiting on
    -- their names are given out, stats waiting on it drawn.
    A:On("ITEM_DATA", function(itemID)
        if itemID and self.lookPool and self.lookPool[itemID] and self:LookUpOpen(itemID) then
            self:ResolveLookUps(itemID)
        end
        if self.rangeWait then
            self.rangeWait = nil
            redrawSoon(self)
        end
    end)
    -- A look-up's search got no answer: asked again shortly.
    A:On("SEARCH_TIMEOUT", function(_, kind)
        if kind == "range" and self:LookUpOpen() then self:LookUpKick() end
    end)
    A:On("ITEM_RESULTS", function(key)
        -- Any item's listings: note which carry an enchant (2.8.13), and
        -- redraw when that's what the list shows.
        if key and Ench then
            local had = Ench.Group(key)
            self:NoteEnchants(key)
            local now = Ench.Group(key)
            if self.parent:IsVisible() and (self:WantEnchants() or state().meUp
                or (now and now.n > 0) or (had and had.n > 0)) then
                redrawSoon(self)
            end
        end
        if self.selected and not self.commodity and key and key.itemID == self.selected.key.itemID then
            self:LoadListings()
        end
        -- The look-ups' answers (stat ranges, enchants): sorted onto every
        -- waiting line of the item, whatever key it came under (2.8.15).
        -- A line still waiting is looked at again in a few seconds.
        if key and key.itemID then
            self:NoteLookUp(key)
            if self:LookUpOpen(key.itemID) then self:LookUpKick() end
        end
        -- A tooltip waiting for its listings (row hover, above): remember a
        -- real one and redraw the tooltip if it's still up.
        local tf = self.tipFetch
        if tf and key and A.KeyId(key) == A.KeyId(tf.key) then
            self.tipFetch = nil
            for i = 1, AH.GetNumItemSearchResults(key) do
                local res = AH.GetItemSearchResultInfo(key, i)
                if res and res.itemLink then A.RememberLink(key, res.itemLink) break end
            end
            local row = tf.row
            if row and row:IsVisible() and GameTooltip:IsOwned(row) and A.ListingLink(key) then
                local onEnter = row:GetScript("OnEnter")
                if onEnter then onEnter(row) end
            end
        end
    end)
    A:On("COMMODITY_RESULTS", function(itemID)
        if self.selected and self.commodity and itemID == self.selected.key.itemID then
            self:LoadListings()
        end
    end)
    A:On("PURCHASE_DONE", function(ok, itemID)
        if ok and self.selected and self.parent:IsVisible() then
            self.selectedListing = nil
            A.Search:Request(self.selected.key, "buy", true)
        elseif not ok and itemID and self.commodity and self.selected and self.parent:IsVisible()
            and self.selected.key.itemID == itemID then
            -- Not bought (2.8.12: the price was far over the total shown):
            -- the listings again, so the Total shows what it costs now.
            A.Search:Request(self.selected.key, "buy", true)
        end
    end)
    A:On("SETTINGS", function(path)
        -- The heading menu's own settings: only the layout changes.
        if type(path) == "string" and (path:find("^browse%.cols%.") or path == "browse.font"
            or path == "browse.textSize") then
            self:LayoutColumns()
            -- A column shown again: is there anything in it for these results?
            if path:find("^browse%.cols%.hide_") and self.parent:IsVisible() then
                self.keepScroll = true
                self:ApplyFilter()
            end
            return
        end
        self.upgradeCache = {}
        self.deCache = {}
        self:ForgetAlt()
        if path == "browse.hideEmpty" or path == nil then self.hasValue = nil end
        self:LayoutColumns()
        if path == "browse.hideEmpty" and self.parent:IsVisible() then
            self.keepScroll = true
            self:ApplyFilter()
        end
        self:UpdateBuyLabel()
        self:UpHeading()
        if self.parent:IsVisible() then self.resultList:Refresh() end
    end)
    -- Shopping for someone else now: compare and filter again. The
    -- server's Usable / Upgrades flags only apply to you, so with either
    -- ticked the search itself is sent again.
    A:On("SHOP_FOR", function()
        self:SyncTarget()
        self:UpHeading()
        for _, m in ipairs(self.multis or {}) do m:UpdateText() end
        -- Picked on another page: View:OnShow searches again if it must.
        if not self.parent:IsVisible() then return end
        if self.searched and A.IsOpen() and self:FlagsStale() then
            self:Search()
            return
        end
        self.hasValue = nil
        self.keepScroll = true
        self:ApplyFilter()
        self:UpdateAltsLine()
    end)
    -- That alt's own data changed (its gear read again): work it out again.
    A:On("SHOP_FOR_DATA", function(key)
        if key ~= self.target then return end
        self.targetProfile = A.Upgrade.ProfileFor and A.Upgrade.ProfileFor(key) or nil
        self:ForgetAlt()
        if self.parent:IsVisible() then redrawSoon(self) end
    end)
    -- Any alt's counts changed: "Your alts already have" is read again.
    if F.Registry and F.Registry.On then
        F.Registry:On("FG_ALTS_CHANGED", function(key, section)
            if section == "intents" then return end
            -- Every character (nil), or who is listed / can be mailed.
            if (key == nil and not NOT_GEAR[section]) or ROSTER_CHANGES[section] then self:ForgetAnyAlt(nil) end
            if key ~= nil and F.PlayerKey and key == F.PlayerKey() then
                -- Your own gear, level or professions: "any of my
                -- characters" and the DE answers count you too.
                if OWN_CHANGES[section] then
                    self:ForgetAnyAlt(key)
                    self.recipeTags, self.deWho = {}, {}
                end
                return
            end
            wipe(self.haveCache)
            -- Gear, professions or settings of an alt: dots, tags and DE
            -- answers are worked out again on the next redraw (the dots
            -- only for that alt; the others' answers are kept).
            -- A letter on its way, bags or mail read: none of them (nor
            -- the row lists, worked out again from the answers kept).
            if not NOT_GEAR[section] then
                if key ~= nil then self:ForgetAnyAlt(key) end
                self.anyUp, self.recipeTags, self.deWho = {}, {}, {}
            end
            if self.selected and self.parent:IsVisible() then self:UpdateAltsLine() end
        end)
    end
    -- An alt included or left out, the bank alt, a level window: the alt
    -- answers are worked out again.
    if F.Registry and F.Registry.On then
        F.Registry:On("FG_ALT_SETTINGS_CHANGED", function()
            self:ForgetAlt()
            self:ForgetAnyAlt(nil)
            if self.parent:IsVisible() then redrawSoon(self) end
        end)
        F.Registry:On("FG_ALT_RENAMED", function() self:ForgetAnyAlt(nil) end)
        F.Registry:On("FG_ALT_FORGOTTEN", function() self:ForgetAnyAlt(nil) end)
        -- Core's ranked stats, level window or alt switches (core
        -- Upgrade.lua forgets its answers on the same ones).
        F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
            if moduleKey == nil or (moduleKey == "core" and (path == nil or type(path) ~= "string"
                or path:find("^upgrades%.") or path:find("^alts%."))) then
                self:ForgetAnyAlt(nil)
            end
        end)
    end
    local eq = CreateFrame("Frame")
    F.RegisterEvents(eq, "PLAYER_EQUIPMENT_CHANGED", "GET_ITEM_INFO_RECEIVED")
    eq:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_EQUIPMENT_CHANGED" then
            self.upgradeCache = {}
            self:ForgetAnyAlt(F.PlayerKey and F.PlayerKey() or nil)
            self.deWho = {}
        else
            infoGen = infoGen + 1
        end
        if self.parent:IsVisible() then redrawSoon(self) end
    end)
end

function View:OnShow()
    self:LayoutColumns()
    self:RefreshCategories()
    self:UpdateBuyLabel()
    self:SyncTarget()
    self:UpHeading()
    for _, m in ipairs(self.multis) do m:UpdateText() end
    -- Shopping-for changed on another page: results the server filtered
    -- for the wrong character are searched again.
    if self.searched and A.IsOpen() and self:FlagsStale() then
        self:Search()
    else
        self:ApplyFilter()
    end
    if not self.searched then self.empty:SetText("Pick a category or type a search, then press Enter.") end
end

--- Level range, rarity, filters, suffixes and category back to nothing
--- (RESET does this too, and also empties the search text).
function View:ClearFilters()
    local st = state()
    wipe(st.qualities); wipe(st.options)
    -- Suffixes you hide stay hidden (RESET, item searches); show-only
    -- picks belong to one search and go.
    if suffixState().mode ~= "hide" then wipe(suffixState().picks) end
    st.anyAlt, st.meUp, st.enchOnly = nil, nil, nil
    st.minLevel, st.maxLevel = nil, nil
    self.minL:SetText(""); self.maxL:SetText("")
    self.selectedPath, self.category = nil, nil
    for _, m in ipairs(self.multis or {}) do m:UpdateText() end
    self:RefreshCategories()
end

--- Search for an item by name (Shift+click, SEARCH AH buttons): the box
--- filled and searched, like Blizzard's window does. Filters left from an
--- earlier search are cleared first - Strange Dust is never found while
--- Weapons + Uncommon are still picked (Walord, 10-12).
function View:SearchFor(name, qty)
    self:ClearFilters()
    self.searchBox:SetText(name)
    self:Search()
    -- SEARCH AH from a shopping list: open that item once it's in the
    -- results, with the quantity to buy already in the box - one click on
    -- BUY (Walord, 10-12). Shift+click gives no quantity: just the search.
    qty = tonumber(qty)
    if qty and qty > 0 and type(name) == "string" then
        self.pendingOpen = { name = string.lower(name), qty = math.floor(qty) }
    end
end

--- The results are in: the item SEARCH AH asked for (same name, or the
--- only result) is opened and its quantity filled in. Once.
function View:OpenPending(out)
    local want = self.pendingOpen
    if not want or self.selected then return end
    local hit
    for _, item in ipairs(out) do
        local info = item.key and A.KeyInfo(item.key)
        if info and info.name and string.lower(info.name) == want.name then hit = item break end
    end
    if not hit and #out == 1 then hit = out[1] end
    if not hit then return end
    self.pendingOpen = nil
    C_Timer.After(0, function()
        if self.selected or not self.parent:IsVisible() then return end
        self:Select(hit)
        if self.commodity then
            self.cQty:SetText(tostring(want.qty))
            self:UpdateCommodityTotal()
        end
    end)
end

A.Window:AddPage("browse", "Browse", build, 1)

---------------------------------------------------------- Shift+click

-- Shift+click any item - in your bags (ours, Blizzard's, another bag
-- addon's), a link in chat, a loot or profession window - and Browse
-- searches for it, while our auction window is open. All of those go
-- through the game's one "put this link somewhere" function; we look
-- after it has run, and only act when nothing else took the link: no chat
-- box being typed in, no macro or search box with the cursor in it.
-- Blizzard's own auction window handles its own (it is checked first).

--- Our own search box doesn't count as "taken": typing in it then
--- Shift+clicking an item is exactly when you want the search.
local function ours(focus, view)
    local box = view and view.searchBox
    if not box then return false end
    return focus == box or focus == box.box or focus == box.editBox or focus:GetParent() == box
end

local function linkTaken(view)
    local active = (ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow())
        or (ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow())
    if active then return "a chat box is open" end
    local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    if focus and not ours(focus, view) then
        return "typing in " .. tostring(focus.GetName and focus:GetName() or "another box")
    end
    -- Blizzard's window takes it only when you're using it: behind ours it
    -- is still open, just shrunk out of sight (Window:HideBlizzard).
    local ah = _G.AuctionHouseFrame
    if ah and ah:IsVisible() and not A.Window:IsBlizzardHidden() then return "Blizzard's auction window is in use" end
    return false
end

local lastText, lastAt
local function onInsertLink(text)
    if type(text) ~= "string" then return end
    if not A.IsOpen() then A.ShiftLast = "auction house not open" return end
    local w = A.Window
    if not (w.frame and w.frame:IsShown()) then A.ShiftLast = "our auction window not shown" return end
    -- The LIVE BOARD's + WATCH box has the cursor: Shift+click watches the
    -- item there (Parzival 11-14 / Walord).
    local board = A.LiveBoard
    if board and board.HasWatchFocus and board:HasWatchFocus() then
        local t = GetTime()
        if text == lastText and lastAt == t then return end
        lastText, lastAt = text, t
        A.ShiftLast = "watched on the live board"
        board:TakeLink(text)
        return
    end
    -- The Market tab open: Shift+click adds the item to it instead
    -- (stackables only - it says so otherwise). Parzival 11-13 / Walord.
    local market = w:Current() == "market" and w.pages.market and w.pages.market.view
    if market and market.TakeLink then
        local taken = linkTaken(market)
        if taken then A.ShiftLast = "left alone - " .. taken return end
        -- (Once per click, as below.)
        local t = GetTime()
        if text == lastText and lastAt == t then return end
        lastText, lastAt = text, t
        A.ShiftLast = "added to the Market tab"
        market:TakeLink(text)
        return
    end
    local page = w.pages.browse
    if not A.Get("browse.shiftSearch", true) then A.ShiftLast = "turned off in settings" return end
    local taken = linkTaken(page and page.view)
    if taken then A.ShiftLast = "left alone - " .. taken return end
    -- The same click can reach both names for the function: once is enough.
    local now = GetTime()
    if text == lastText and lastAt == now then return end
    lastText, lastAt = text, now
    local name
    if text:find("battlepet:", 1, true) then
        name = text:match("%[(.+)%]")
    elseif text:find("item:", 1, true) then
        name = F.API.GetItemInfo(text) or text:match("%[(.+)%]")
    end
    if not name or name == "" then A.ShiftLast = "not an item link" return end
    A.ShiftLast = "searched for " .. name
    if w:Current() ~= "browse" then w:Select("browse") end
    page = w.pages.browse
    if page and page.view and page.view.SearchFor then page.view:SearchFor(name) end
end

do
    local util = _G.ChatFrameUtil
    local hookedOriginal
    if util and type(util.InsertLink) == "function" then
        hookedOriginal = util.InsertLink
        hooksecurefunc(util, "InsertLink", onInsertLink)
        A.ShiftHooks = "ChatFrameUtil.InsertLink"
    end
    -- The old name. On this client it is the same function, kept under a
    -- second name, so callers of either are covered (the time check above
    -- stops a double search if one ever calls the other).
    if type(_G.ChatEdit_InsertLink) == "function" and _G.ChatEdit_InsertLink ~= (util and util.InsertLink) then
        hooksecurefunc("ChatEdit_InsertLink", onInsertLink)
        A.ShiftHooks = (A.ShiftHooks and (A.ShiftHooks .. " + ") or "") .. "ChatEdit_InsertLink"
    elseif not hookedOriginal and type(_G.ChatEdit_InsertLink) == "function" then
        hooksecurefunc("ChatEdit_InsertLink", onInsertLink)
    end
end
