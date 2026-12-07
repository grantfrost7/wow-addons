-- FrostScraper: every time the Auction House opens, look up the cheapest
-- buyout of each tracked enchanting material and store it in FrostScraperDB.
--
-- WoW only writes SavedVariables to disk on /reload, logout or game exit, so
-- after a scan type /reload (or /frost export) to push the file to:
--   WTF\Account\<ACCOUNT>\SavedVariables\FrostScraper.lua
local ADDON_NAME = ...

local ITEMS = {
    {id = 11083, name = "Soul Dust"},
    {id = 11137, name = "Vision Dust"},
    {id = 11176, name = "Dream Dust"},
    {id = 16204, name = "Illusion Dust"},
    {id = 11082, name = "Greater Astral Essence"},
    {id = 11135, name = "Greater Mystic Essence"},
    {id = 11175, name = "Greater Nether Essence"},
    {id = 16203, name = "Greater Eternal Essence"},
    {id = 11084, name = "Large Glimmering Shard"},
    {id = 11138, name = "Small Glowing Shard"},
    {id = 11139, name = "Large Glowing Shard"},
    {id = 11177, name = "Small Radiant Shard"},
    {id = 11178, name = "Large Radiant Shard"},
    {id = 14343, name = "Small Brilliant Shard"},
    {id = 14344, name = "Large Brilliant Shard"},
    -- Green weapons of item level 21-30 disenchant into this (WoW Forever).
    {id = 10939, name = "Greater Magic Essence"},
}

local START_DELAY = 2       -- seconds after the AH opens before scanning
local KEY_INFO_TIMEOUT = 5  -- seconds to wait for item key metadata
local ITEM_TIMEOUT = 8      -- seconds to wait for one search response
local MAX_ATTEMPTS = 2      -- searches per item before giving up
local MAX_MORE_PAGES = 10   -- extra result pages for non-commodity items
local HISTORY_LIMIT = 5000  -- keep the SavedVariables file a sane size

local AH = C_AuctionHouse
local Scraper = {state = "idle", trace = {}, autoOnOpen = false}  -- autoOnOpen: scan when the AH opens (off: only /frost scan or Scan())
local frame = CreateFrame("Frame")
local db

local function say(message)
    print("|cff66ccffFrostScraper|r: " .. message)
end

local function trace(message)
    local log = Scraper.trace
    log[#log + 1] = string.format("%.1f %s", GetTime(), message)
    if #log > 30 then table.remove(log, 1) end
end

local function formatMoney(copper)
    if not copper then return "n/a" end
    if GetMoneyString then return GetMoneyString(copper) end
    return string.format("%dg %ds %dc", copper / 10000, (copper / 100) % 100, copper % 100)
end

local function supported()
    if not AH then return false end
    for _, name in ipairs({"SendSearchQuery", "GetNumCommoditySearchResults", "GetCommoditySearchResultInfo",
        "GetNumItemSearchResults", "GetItemSearchResultInfo"}) do
        if type(AH[name]) ~= "function" then return false end
    end
    return true
end

local function makeKey(itemID)
    if AH.MakeItemKey then return AH.MakeItemKey(itemID) end
    return {itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0}
end

local function priceSorts()
    local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
    return {{sortOrder = order, reverseSort = false}}
end

local function initDB()
    FrostScraperDB = FrostScraperDB or {}
    db = FrostScraperDB
    db.version = 1
    db.latest = db.latest or {}
    db.history = db.history or {}
end

-- Listeners (other addons, e.g. ForeverForgeFrost) -------------------------
-- fn(event, data): "item" (a FrostScraperDB.latest row), "complete"
-- (FrostScraperDB.lastScan) or "stopped" (the AH closed mid-scan).
local listeners = {}
local function notify(event, data)
    for _, fn in ipairs(listeners) do
        local ok, err = pcall(fn, event, data)
        if not ok then trace("listener error: " .. tostring(err)) end
    end
end

-- Scan lifecycle -----------------------------------------------------------

local function stopTicker()
    if Scraper.ticker then Scraper.ticker:Cancel(); Scraper.ticker = nil end
end

local function stop(reason)
    stopTicker()
    if Scraper.state ~= "idle" and Scraper.state ~= "done" then trace("stop: " .. reason) end
    Scraper.state = reason == "done" and "done" or "idle"
    Scraper.current = nil
end

local function completeScan()
    local priced, total = 0, #ITEMS
    for _, entry in ipairs(ITEMS) do
        local row = db.latest[entry.id]
        if row and row.scanID == Scraper.scanID and row.status == "ok" then priced = priced + 1 end
    end
    db.lastScan = {
        scanID = Scraper.scanID,
        startedAt = Scraper.startedAt,
        finishedAt = time(),
        realm = Scraper.realm,
        faction = Scraper.faction,
        character = Scraper.character,
        priced = priced,
        total = total,
    }
    stop("done")
    say(string.format("scan complete: %d/%d items priced. Type /reload (or /frost export) to write them to disk.",
        priced, total))
    notify("complete", db.lastScan)
end

local function nextItem()
    Scraper.index = Scraper.index + 1
    local entry = ITEMS[Scraper.index]
    if not entry then completeScan(); return end
    Scraper.current = entry
    Scraper.key = makeKey(entry.id)
    Scraper.attempts = 0
    Scraper.morePages = 0
    Scraper.state = "keyinfo"
    Scraper.deadline = GetTime() + KEY_INFO_TIMEOUT
end

--- Save one item's price as its latest (and in the history when priced).
local function storeRow(entry, unitPrice, quantity, status, scanID, source)
    local row = {
        itemID = entry.id,
        name = entry.name,
        unitPrice = unitPrice,          -- copper per unit; nil when nothing is listed
        quantity = quantity or 0,       -- total units seen on the AH
        status = status,                -- "ok", "none" (no listings) or "timeout"
        scannedAt = time(),
        scanID = scanID,
        source = source,                -- nil: FrostScraper's own scan; else e.g. "fullscan"
        realm = GetRealmName(),
        faction = UnitFactionGroup("player"),
    }
    db.latest[entry.id] = row
    if status == "ok" then
        local history = db.history
        local copy = {}
        for field, value in pairs(row) do copy[field] = value end
        history[#history + 1] = copy
        while #history > HISTORY_LIMIT do table.remove(history, 1) end
    end
    trace(string.format("%s: %s (%s, qty %d)", entry.name, formatMoney(unitPrice), status, quantity or 0))
    notify("item", row)
    return row
end

local function record(unitPrice, quantity, status)
    storeRow(Scraper.current, unitPrice, quantity, status, Scraper.scanID)
    nextItem()
end

local function startScan(manual)
    if not supported() then
        say("this client's Auction House API isn't supported.")
        return
    end
    if not Scraper.ahOpen then
        if manual then say("open the Auction House first.") end
        return
    end
    if Scraper.state ~= "idle" and Scraper.state ~= "done" then
        if manual then say("a scan is already running.") end
        return
    end
    Scraper.scanID = time()
    Scraper.startedAt = Scraper.scanID
    Scraper.realm = GetRealmName()
    Scraper.faction = UnitFactionGroup("player")
    Scraper.character = UnitName("player")
    Scraper.index = 0
    Scraper.trace = {}
    trace("scan start")
    say(string.format("scanning %d items...", #ITEMS))
    nextItem()
    stopTicker()
    Scraper.ticker = C_Timer.NewTicker(0.1, function() Scraper.Tick() end)
end

-- Result readers -----------------------------------------------------------

local function readCommodity()
    local id = Scraper.current.id
    local count = AH.GetNumCommoditySearchResults(id) or 0
    local best
    for index = 1, count do
        local result = AH.GetCommoditySearchResultInfo(id, index)
        if result and result.unitPrice and result.unitPrice > 0 and (not best or result.unitPrice < best) then
            best = result.unitPrice
        end
    end
    local quantity = AH.GetCommoditySearchResultsQuantity and AH.GetCommoditySearchResultsQuantity(id) or 0
    record(best, quantity, best and "ok" or "none")
end

local function readItems()
    local key = Scraper.key
    local best, quantity = nil, 0
    for index = 1, AH.GetNumItemSearchResults(key) or 0 do
        local result = AH.GetItemSearchResultInfo(key, index)
        -- buyoutAmount covers the whole stack; skip bid-only auctions.
        if result and result.buyoutAmount and result.buyoutAmount > 0 then
            local count = math.max(1, result.quantity or 1)
            local unit = math.floor(result.buyoutAmount / count + 0.5)
            quantity = quantity + count
            if not best or unit < best then best = unit end
        end
    end
    Scraper.best, Scraper.quantity = best, quantity
    local full = not AH.HasFullItemSearchResults or AH.HasFullItemSearchResults(key)
    if not full and AH.RequestMoreItemSearchResults and Scraper.morePages < MAX_MORE_PAGES then
        Scraper.morePages = Scraper.morePages + 1
        Scraper.state = "more"
    else
        record(best, quantity, best and "ok" or "none")
    end
end

-- Driver -------------------------------------------------------------------

function Scraper.Tick()
    local state = Scraper.state
    if state == "keyinfo" then
        -- Uncached item keys can silently drop a search; GetItemKeyInfo also
        -- requests the metadata, so poll until it arrives or we time out.
        if not AH.GetItemKeyInfo or AH.GetItemKeyInfo(Scraper.key) or GetTime() > Scraper.deadline then
            Scraper.state = "send"
        end
        return
    end
    if state == "send" or state == "more" then
        if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then return end
        local ok, err
        if state == "send" then
            Scraper.attempts = Scraper.attempts + 1
            ok, err = pcall(AH.SendSearchQuery, Scraper.key, priceSorts(), false)
        else
            ok, err = pcall(AH.RequestMoreItemSearchResults, Scraper.key)
        end
        if not ok then
            trace("query error: " .. tostring(err))
            record(nil, 0, "error")
            return
        end
        Scraper.waitingFor = state
        Scraper.state = "waiting"
        Scraper.deadline = GetTime() + ITEM_TIMEOUT
        return
    end
    if state == "waiting" and GetTime() > Scraper.deadline then
        if Scraper.waitingFor == "more" then
            -- Keep whatever pages already arrived.
            record(Scraper.best, Scraper.quantity, Scraper.best and "ok" or "none")
        elseif Scraper.attempts < MAX_ATTEMPTS then
            trace(Scraper.current.name .. ": timeout, retrying")
            Scraper.state = "send"
        else
            record(nil, 0, "timeout")
        end
    end
end

frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then initDB() end
    elseif event == "AUCTION_HOUSE_SHOW" then
        Scraper.ahOpen = true
        -- Another addon may start scans itself instead (ForeverForgeFrost: when you
        -- switch to the ForeverForge AH window), so posting isn't held up.
        if Scraper.autoOnOpen then
            C_Timer.After(START_DELAY, function() startScan(false) end)
        end
    elseif event == "AUCTION_HOUSE_CLOSED" then
        Scraper.ahOpen = false
        if Scraper.state ~= "idle" and Scraper.state ~= "done" then
            say("Auction House closed; scan stopped early.")
            stop("closed")
            notify("stopped", "closed")
        end
        stop("closed")
    elseif Scraper.state == "waiting" and Scraper.current then
        if event == "COMMODITY_SEARCH_RESULTS_UPDATED" and arg1 == Scraper.current.id then
            readCommodity()
        elseif event == "ITEM_SEARCH_RESULTS_UPDATED" and type(arg1) == "table"
            and arg1.itemID == Scraper.current.id then
            readItems()
        end
    end
end)

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("AUCTION_HOUSE_SHOW")
frame:RegisterEvent("AUCTION_HOUSE_CLOSED")
frame:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
frame:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")

-- Slash commands -----------------------------------------------------------

local function printStatus()
    say("state: " .. Scraper.state)
    local scan = db and db.lastScan
    if scan then
        say(string.format("last scan %s on %s (%s): %d/%d priced",
            date("%Y-%m-%d %H:%M", scan.finishedAt), tostring(scan.realm), tostring(scan.faction),
            scan.priced or 0, scan.total or 0))
    end
    for _, entry in ipairs(ITEMS) do
        local row = db and db.latest[entry.id]
        if row then
            print(string.format("  %s: %s (%s, qty %d)", entry.name, formatMoney(row.unitPrice), row.status, row.quantity or 0))
        else
            print(string.format("  %s: never scanned", entry.name))
        end
    end
end

SLASH_FROSTSCRAPER1 = "/frost"
SLASH_FROSTSCRAPER2 = "/frostscraper"
SlashCmdList.FROSTSCRAPER = function(input)
    local command = strtrim(input or ""):lower()
    if command == "scan" then
        startScan(true)
    elseif command == "status" or command == "" then
        printStatus()
    elseif command == "export" then
        ReloadUI()
    elseif command == "debug" then
        say("trace:")
        for _, line in ipairs(Scraper.trace) do print("  " .. line) end
    elseif command == "clear" then
        db.history = {}
        say("price history cleared.")
    else
        say("commands: /frost status | scan | export (reload to save) | debug | clear")
    end
end

-- Prices from another addon's scan (ForeverForge's 15-minute full scan) ------
-- RecordExternal for each tracked item that scan saw, then CompleteExternal
-- once it's finished: tracked items it never saw had nothing listed.

local ITEM_BY_ID = {}
for _, entry in ipairs(ITEMS) do ITEM_BY_ID[entry.id] = entry end
local external

local function recordExternal(itemID, unitPrice, quantity, source)
    local entry = ITEM_BY_ID[tonumber(itemID)]
    if not (entry and db) then return end
    external = external or { scanID = time(), source = source, seen = {} }
    unitPrice = tonumber(unitPrice)
    local status = (unitPrice and unitPrice > 0) and "ok" or "none"
    storeRow(entry, status == "ok" and math.floor(unitPrice + 0.5) or nil, tonumber(quantity) or 0, status,
        external.scanID, source)
    external.seen[entry.id] = true
end

local function completeExternal(label)
    if not (external and db) then return end
    local scan = external
    external = nil
    local priced = 0
    for _, entry in ipairs(ITEMS) do
        if not scan.seen[entry.id] then
            storeRow(entry, nil, 0, "none", scan.scanID, scan.source)
        elseif db.latest[entry.id] and db.latest[entry.id].status == "ok" then
            priced = priced + 1
        end
    end
    db.lastScan = {
        scanID = scan.scanID,
        startedAt = scan.scanID,
        finishedAt = time(),
        realm = GetRealmName(),
        faction = UnitFactionGroup("player"),
        character = UnitName("player"),
        priced = priced,
        total = #ITEMS,
        source = scan.source,
    }
    say(string.format("prices refreshed from %s: %d/%d items priced.", label or scan.source or "another scan", priced, #ITEMS))
    notify("complete", db.lastScan)
end

-- Public API -----------------------------------------------------------------

FrostScraper = {
    ITEMS = ITEMS,
    --- fn(event, data) - see notify() above.
    RegisterCallback = function(fn)
        if type(fn) == "function" then listeners[#listeners + 1] = fn end
    end,
    --- Start a scan now (the AH must be open). Returns nothing.
    Scan = function() startScan(true) end,
    IsScanning = function() return Scraper.state ~= "idle" and Scraper.state ~= "done" end,
    --- false: don't scan by itself when the AH opens (only /frost scan, Scan() or another addon).
    SetAutoScanOnOpen = function(on) Scraper.autoOnOpen = on and true or false end,
    --- Live FrostScraperDB (latest prices update in memory as each item is read).
    DB = function() return db end,
    --- Another addon's scan saw a tracked item: its cheapest buyout per unit (copper) and count.
    RecordExternal = recordExternal,
    --- That scan finished; tracked items it didn't see are marked "none" listed.
    CompleteExternal = completeExternal,
}
