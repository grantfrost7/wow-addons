--[[---------------------------------------------------------------------------
    ForeverForge Auction - Auctionator.lua

    Scan once (SkullCandyEdit 11-09): when you also run Auctionator, its
    scan's prices are used wherever they are newer than ours, so you don't
    have to scan with both. Auction » Prices » "Use Auctionator's prices"
    (on by default; does nothing without Auctionator).

    Only Auctionator's public, documented API is used (Auctionator.API.v1,
    "intended to remain stable"): no code of theirs is copied, nothing of
    theirs is read or changed directly.
      GetAuctionPriceByItemID(caller, id)  its last scanned lowest price
      GetAuctionAgeByItemID(caller, id)    days since it was seen (nil past 21)
      RegisterForDBUpdate(caller, fn)      after each of its scans

    What it can and can't give:
      - The lowest price and the day it was seen. No count listed and no
        going rate (those need every listing): a price from Auctionator
        fills "Lowest now", the recommendation and costs; the going rate
        and 14-day range still come from our own scans and sharing.
      - Ages are whole days. "Today" is timed from Auctionator's last scan
        this session when we saw it happen; otherwise a few hours ago, so
        a scan of ours from today still wins.
      - Plain items only: an item that comes in random suffixes ("of the
        Bear") has a price per suffix with us, and Auctionator keeps one
        for all of them, so those are left to our scans.
    The tooltip says "Auctionator" on its prices. Like any price, a newer
    one from your own scan or another user replaces it.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction

local AT = {}
A.Auctionator = AT

AT.SRC = "Auctionator"
local CALLER = "ForeverForge_Auction"
local DAY = 86400
local TODAY_GUESS = 6 * 3600   -- "seen today", with no scan of theirs seen: 6 hours ago

local function api()
    local a = rawget(_G, "Auctionator")
    local api_ = type(a) == "table" and type(a.API) == "table" and a.API.v1
    if type(api_) == "table" and type(api_.GetAuctionPriceByItemID) == "function" then return api_ end
    return nil
end

--- Is Auctionator here with its API?
function AT.Available() return api() ~= nil end

--- Are its prices to be used (here, and the setting on)?
function AT.On()
    return A.Get("market.auctionator", true) ~= false and api() ~= nil
end

-- When we last saw one of its scans finish (time()), and a generation that
-- moves on with each one and each new day, so an item is asked about once
-- per change rather than on every tooltip.
AT.updated = nil
local gen, genDay = 0, nil
local checked = {}

local function generation()
    local d = math.floor(time() / DAY)
    if d ~= genDay then genDay, gen, checked = d, gen + 1, {} end
    return gen
end

--- Auctionator's price for an item: copper, and when it was seen (time()),
--- or nil.
function AT.Price(itemID)
    local v1 = api()
    if not v1 or type(itemID) ~= "number" then return nil end
    local okP, price = pcall(v1.GetAuctionPriceByItemID, CALLER, itemID)
    if not okP or type(price) ~= "number" or price <= 0 then return nil end
    local age
    if type(v1.GetAuctionAgeByItemID) == "function" then
        local okA, a = pcall(v1.GetAuctionAgeByItemID, CALLER, itemID)
        if okA and type(a) == "number" and a >= 0 then age = a end
    end
    if not age then return nil end   -- not seen in 21 days: too old to use
    local t
    if age == 0 then
        t = (AT.updated and time() - AT.updated < DAY) and AT.updated or (time() - TODAY_GUESS)
    else
        t = time() - age * DAY
    end
    return math.floor(price + 0.5), t
end

--- Fill or freshen a price-book entry from Auctionator (Market:Get).
--- Returns the entry (maybe the same one, maybe new).
function AT.Fill(book, key, e)
    if type(key) ~= "string" or not AT.On() then return e end
    local id = tonumber(key:match("^(%d+)$"))
    if not id then return e end   -- a suffix price: ours only
    local g = generation()
    if checked[key] == g then return e end
    checked[key] = g
    if A.Market and A.Market.HasSuffixes and A.Market.HasSuffixes(id) then return e end
    if A.HasSuffixes and A.HasSuffixes(id) then return e end
    local price, t = AT.Price(id)
    if not price then return e end
    if type(e) == "table" and e.low and e.t and e.t >= t then return e end
    e = type(e) == "table" and e or {}
    e.low, e.t, e.src, e.qty = price, t, AT.SRC, nil
    e.oLow, e.oT = nil, nil   -- your own Auctionator's scan: yours (Market.OwnLow)
    book.items[key] = e
    return e
end

--- Its scans finished: look again. (Registered once Auctionator is loaded.)
local registered = false
local function register()
    if registered then return end
    local v1 = api()
    if not (v1 and type(v1.RegisterForDBUpdate) == "function") then return end
    registered = true
    pcall(v1.RegisterForDBUpdate, CALLER, function()
        AT.updated = time()
        gen = gen + 1
        checked = {}
    end)
end
AT.Register = register

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(_, event, name)
    if event == "PLAYER_LOGIN" or name == "Auctionator" then pcall(register) end
end)
if IsLoggedIn and IsLoggedIn() then pcall(register) end
