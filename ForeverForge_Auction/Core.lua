--[[---------------------------------------------------------------------------
    ForeverForge Auction - Core.lua

    Namespace, saved data and the small services everything else shares:
    a callback bus, money text, item-key helpers, the price memory, the
    posting ignore list and the posting conditions.

    How this client's auction house works (checked against the Gethe
    wow-ui-source `forever` branch): it is the retail C_AuctionHouse, not the
    classic one. A browse query returns every matching item already grouped
    with its lowest price in one round trip - that is why Blizzard's window
    is instant, and it is what we use. Per-item searches are limited to 100 a
    minute, so they are only ever sent for what the player is looking at or
    posting, through the throttled queue in Query.lua.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge

local A = {}
ForeverForgeAuction = A
A.ADDON = ADDON

function A.Say(msg) F.Print("Auction: " .. tostring(msg)) end

--- An error of ours goes to core's error log (ForeverForge settings »
--- Errors & reports, core 2.8.0) - never chat. With an older core it's
--- kept quiet, or with opts.hand passed to the game's error handler as
--- before. `where` names the part. opts: { hand, friendly, severity }
function A.ReportError(err, where, opts)
    opts = opts or {}
    local E = F.Errors
    if E and E.Report then
        pcall(E.Report, "ForeverForge_Auction", "error", (where and (tostring(where) .. ": ") or "") .. tostring(err), {
            stack = debugstack and debugstack(2) or nil,
            friendly = opts.friendly, severity = opts.severity,
        })
    elseif opts.hand then
        geterrorhandler()(err)
    end
end

--- Why something didn't happen (a target left out at GO, a purchase or
--- post the server refused), kept as an info line in core's error log for
--- later. Never chat; nothing with an older core. `context` = a table of
--- short fields (no character names).
function A.ErrNote(msg, context)
    local E = F.Errors
    if not (E and E.Note) then return end
    pcall(E.Note, "ForeverForge_Auction", tostring(msg), context and { context = context } or nil)
end

function A.Store() return F.Config:GetStore("auction") end
function A.Get(path, fallback) return A.Store():Get(path, fallback) end
function A.Set(path, value) A.Store():Set(path, value) end

--- One of Auction's alt features (ForeverForge 2.0): on when core's
--- alt-aware layer is there and switched on, and its own setting
--- ("alts.<name>", Settings.lua YOUR ALTS) isn't off.
function A.AltOn(name)
    local Alts = F.Alts
    if not (Alts and Alts.Enabled) then return false end
    local ok, on = pcall(Alts.Enabled, Alts)
    if not ok or not on then return false end
    if name and A.Get("alts." .. name, true) == false then return false end
    return true
end

-- Sections of core's FG_ALTS_CHANGED(key, section) that never change a
-- character's gear, level, professions or stats, nor who can be mailed:
-- what's in the bags and bank, letters, listings, bookkeeping. Browse's
-- upgrade answers and the "Shopping for" comparisons stay through them.
A.ALT_NOT_GEAR = { mail = true, ah = true, requests = true, intents = true, pending = true, quests = true,
    bags = true, bank = true, keys = true, inventory = true, free = true, dur = true, lockouts = true,
    social = true, taxi = true, currency = true, mounts = true, played = true, guild = true, bind = true,
    missed = true, accountBank = true, guildBank = true }

--- Is what you buy for an alt set aside for it as it lands in your bags?
--- Only ForeverForge Bags with "Set up alt groupings" on does that (it
--- files core's purchase note, F.Alts:AddIntent, in the alt's group); it
--- may also say so itself in F.IntentTakers[source]. Only then is core
--- told (A.NoteBoughtFor, Buy.lua); without it Auction notes the purchase
--- itself (Paid.lua, for the arriving copy's tooltip), and the wording
--- says "mail it to them" instead of promising it's set aside. source:
--- "auction", "sniper".
function A.SetsAside(source)
    local takers = F.IntentTakers
    local said
    if type(takers) == "table" then said = takers[source or "auction"] end
    if said ~= nil then return said == true end
    if not A.AltOn() then return false end
    local FB = _G.ForeverForgeBags
    local AG = type(FB) == "table" and FB.AltGroups or nil
    if not (type(AG) == "table" and AG.Enabled) then return false end
    local ok, on = pcall(AG.Enabled, AG)
    return ok and on == true
end

-------------------------------------------------------------------- Skins

-- The suite's skins (Core » General » Skin) came with ForeverForge 1.26.0.
-- The skin is set before any module file runs and changes only after a
-- reload, so it is read once, here. With an older core there are no skins:
-- this module then draws ForeverForge's look exactly as it always did (the
-- colour codes below are the ones it used before skins) instead of failing.
local M = F.Media
A.BLIZZ = (M.IsBlizzard and M:IsBlizzard()) and true or false

local FORGE_CODES = {
    accent = "4FD6D2", green = "5FCF8E", danger = "E06A7A",
    textMuted = "88A6B4", textDim = "6E8C9B", textFaint = "4A6B7B",
}

--- An inline colour code ("|cffRRGGBB") for a colour role, in the skin.
function A.ccRole(role)
    if M.ccRole then return M.ccRole(role) end
    return "|cff" .. (FORGE_CODES[role] or "FFFFFF")
end

--- The same for one of ForeverForge's hexes (toned in Blizzard's skin).
function A.cc(hex)
    if M.cc then return M.cc(hex) end
    return "|cff" .. hex
end

--------------------------------------------------------------- Saved data

--- Account-wide: price memory and the ignore list.
function A.DB()
    ForeverForgeAuctionDB = ForeverForgeAuctionDB or {}
    local db = ForeverForgeAuctionDB
    db.prices = db.prices or {}
    db.ignore = db.ignore or {}
    return db
end

--- This character: window position and the last UI used.
function A.CharDB()
    ForeverForgeAuctionCharDB = ForeverForgeAuctionCharDB or {}
    return ForeverForgeAuctionCharDB
end

------------------------------------------------------------ Callback bus

local listeners = {}

function A:On(name, fn)
    listeners[name] = listeners[name] or {}
    table.insert(listeners[name], fn)
end

function A:Fire(name, ...)
    for _, fn in ipairs(listeners[name] or {}) do
        local ok, err = pcall(fn, ...)
        if not ok then A.ReportError(err, name) end
    end
end

--------------------------------------------------------------- Durations

-- Posting durations as this client names them (Blizzard's own sell window
-- reads the same strings). On Forever they are 2, 8 and 24 hours.
A.DURATIONS = {
    { 1, _G.AUCTION_DURATION_ONE or "2 hours" },
    { 2, _G.AUCTION_DURATION_TWO or "8 hours" },
    { 3, _G.AUCTION_DURATION_THREE or "24 hours" },
}

------------------------------------------------------------------ Money

local GOLD = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"

--- "12g 40s 5c" with coin icons, leaving out empty leading units.
function A.Money(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g = math.floor(copper / 10000)
    local s = math.floor(copper / 100) % 100
    local c = copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. GOLD end
    if s > 0 or g > 0 then parts[#parts + 1] = s .. SILVER end
    parts[#parts + 1] = c .. COPPER
    return table.concat(parts, " ")
end

--- A.Money in three parts, each with its coin: gold, silver, copper ("" for
--- an empty leading unit, as A.Money leaves it out). For columns that line
--- the units up down a list (My auctions - Equinox 11-18).
function A.MoneyParts(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g = math.floor(copper / 10000)
    local s = math.floor(copper / 100) % 100
    local c = copper % 100
    return g > 0 and (g .. GOLD) or "", (s > 0 or g > 0) and (s .. SILVER) or "", c .. COPPER
end

--- Plain text version for chat and tooltips that can't show icons.
function A.MoneyPlain(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g = math.floor(copper / 10000)
    local s = math.floor(copper / 100) % 100
    local c = copper % 100
    if g > 0 then return string.format("%dg %ds %dc", g, s, c) end
    if s > 0 then return string.format("%ds %dc", s, c) end
    return c .. "c"
end

--- Short plain money for a button's label (2.8.12, "BUY 9 (72g 5s)"):
--- gold and silver once there's gold, silver and copper below that. Never
--- shows less than it is - copper left out rounds the silver UP.
function A.MoneyShort(copper)
    copper = math.max(0, math.ceil(tonumber(copper) or 0))
    if copper >= 10000 then
        local s = math.ceil(copper / 100)
        local g, ss = math.floor(s / 100), s % 100
        return ss > 0 and string.format("%dg %ds", g, ss) or (g .. "g")
    end
    return A.MoneyPlain(copper)
end

---------------------------------------------------------------- Item keys

--- A stable string for an item key, for use as a table key.
--- Built once per key table: sorting and redrawing ask for it over and
--- over. The game hands out a fresh key table with every result and nothing
--- here changes one after it's made, so a remembered id can't go stale.
--- (Kept beside the key, not on it: key tables are handed back to the
--- game's search calls, so they stay exactly as the game made them.)
local keyIds = setmetatable({}, { __mode = "k" })

function A.KeyId(key)
    if not key then return "" end
    local id = keyIds[key]
    if id then return id end
    id = (key.itemID or 0) .. ":" .. (key.itemLevel or 0) .. ":" .. (key.itemSuffix or 0)
        .. ":" .. (key.battlePetSpeciesID or 0)
    keyIds[key] = id
    return id
end

--- How many items one (non-stackable-kind) auction really holds. Forever
--- can report a quantity of about 100 for a single recipe, which made one
--- 2s pattern look like 100 at 2c each: the sniper bought it under vendor
--- price, "Bought" jumped by 100 a time, and min profit was always met
--- (illuviumnft, Auction 0.8.2). So never more than the item can stack
--- to; when that isn't known yet, 1 - a higher unit price only ever
--- passes a deal up, never buys a bad one.
local stackSize = C_Item and C_Item.GetItemMaxStackSizeByID
local itemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
function A.ItemResultQty(res, itemID)
    local qty = math.max(1, res and res.quantity or 1)
    if qty == 1 then return 1 end
    local id = itemID or (res.itemKey and res.itemKey.itemID)
    local most = id and stackSize and stackSize(id)
    if not most and id and itemInfo then most = select(8, itemInfo(id)) end
    if type(most) ~= "number" or most < 1 then return 1 end
    return math.min(qty, most)
end

--- How many are listed in one result, for showing (Blizzard's number).
--- Forever groups identical auctions of an item that doesn't stack into
--- one result: "3 at 3s" is three bags of 3s each, quantity 3 - not one
--- auction of 3 (Walord, 10-05: the Available column said x1). The price
--- maths keeps A.ItemResultQty (the buyout is per item for those); this is
--- only how many you could buy.
function A.ItemResultAvail(res, itemID)
    local qty = math.max(1, res and res.quantity or 1)
    if qty == 1 then return 1 end
    local id = itemID or (res.itemKey and res.itemKey.itemID)
    local most = id and stackSize and stackSize(id)
    if not most and id and itemInfo then most = select(8, itemInfo(id)) end
    if most == 1 then return qty end
    return A.ItemResultQty(res, itemID)
end

--- The price-memory key: the item, plus its random suffix when it has one,
--- so "of the Bear" and "of the Eagle" versions are remembered apart.
function A.PriceKey(itemID, suffix)
    if suffix and suffix ~= 0 then return itemID .. ":" .. suffix end
    return tostring(itemID)
end

--- Real listing links, by key: once a group's listings have been fetched,
--- its tooltip is the actual item on sale (exact level, stats, suffix).
local listingLinks = {}

function A.RememberLink(key, link)
    if key and type(link) == "string" and link:find("item:", 1, true) then
        local id = A.KeyId(key)
        if not listingLinks[id] then listingLinks[id] = link end
    end
end

function A.ListingLink(key)
    return key and listingLinks[A.KeyId(key)] or nil
end

--- Every roll seen of a random-suffix group (the "look up stat ranges"
--- setting, SkullCandyEdit 11-14): { links, at } by key - so Browse can
--- show the range without the line being opened.
local rangeLinks = {}
function A.RememberRange(key, links)
    if not key or type(links) ~= "table" or #links == 0 then return end
    rangeLinks[A.KeyId(key)] = { links = links, at = GetTime() }
end
function A.RangeLinks(key)
    local r = key and rangeLinks[A.KeyId(key)]
    return r and r.links or nil, r and r.at or nil
end

--- An item link built from a key. Good enough for stats and tooltips on
--- this client's items; a listing's real link is used once we have one.
function A.LinkFromKey(key)
    if not key or not key.itemID then return nil end
    local suffix = key.itemSuffix or 0
    local s = "item:" .. key.itemID
    if suffix ~= 0 then s = s .. ":0:0:0:0:0:" .. suffix end
    local name, link = F.API.GetItemInfo(s)
    return link or s, name
end

--- A modified click on an item (Wohee 11-22): Ctrl+click opens the dressing
--- room on it, Shift+click puts its link in chat - as in the stock auction
--- house. True when it was handled, so the caller skips its own click.
function A.ModifiedItemClick(link)
    local mod = IsModifiedClick
    if not (mod and (mod("DRESSUP") or mod("CHATLINK"))) then return false end
    -- (A function builds the link only now, when a modifier is held.)
    if type(link) == "function" then
        local ok, l = pcall(link)
        link = ok and l or nil
    end
    if type(link) ~= "string" or link == "" then return false end
    if mod and mod("DRESSUP") then
        local fn = DressUpItemLink or DressUpLink
        if fn then pcall(fn, link) return true end
    end
    if mod and mod("CHATLINK") and ChatEdit_InsertLink then
        pcall(ChatEdit_InsertLink, link)
        return true
    end
    if HandleModifiedItemClick and mod and (mod("DRESSUP") or mod("CHATLINK")) then
        return pcall(HandleModifiedItemClick, link) and true or false
    end
    return false
end

--- Name, quality, icon and the commodity flag for a key. Cached; the name
--- can be nil for a moment while the client fetches it, and the caller
--- redraws on ITEM_KEY_ITEM_INFO_RECEIVED.
local keyInfoCache = {}
-- The same entries by item ID (devzor 11-25: after another addon's full
-- scan the game sends ITEM_KEY_ITEM_INFO_RECEIVED for thousands of items,
-- and forgetting one item walked the WHOLE cache each time - a second or
-- more per event, a long freeze). itemID -> { [key id] = true }.
local keyInfoByItem = {}

function A.KeyInfo(key)
    local id = A.KeyId(key)
    local hit = keyInfoCache[id]
    if hit then return hit end

    local info = C_AuctionHouse.GetItemKeyInfo(key)
    if not info or not info.itemName or info.itemName == "" then return nil end

    local name = info.itemName
    -- Random-suffix items can come back without the suffix in the name. The
    -- item info for the built link has the full "Mace of the Bear" name.
    if key.itemSuffix and key.itemSuffix ~= 0 and not name:find(" of ", 1, true) then
        local _, full = A.LinkFromKey(key)
        if full then name = full end
    end

    local out = {
        name = name,
        quality = info.quality or 1,
        icon = info.iconFileID,
        isCommodity = info.isCommodity,
        isEquipment = info.isEquipment,
    }
    keyInfoCache[id] = out
    local iid = tonumber(key.itemID)
    if iid then
        local set = keyInfoByItem[iid]
        if not set then set = {} keyInfoByItem[iid] = set end
        set[id] = true
    end
    return out
end

function A.ForgetKeyInfo(itemID)
    local iid = tonumber(itemID)
    local set = iid and keyInfoByItem[iid]
    if not set then return end
    for id in pairs(set) do keyInfoCache[id] = nil end
    keyInfoByItem[iid] = nil
end

-------------------------------------------------------------- Random suffixes

-- Which random suffix an item has ("Durable Gloves of Frozen Wrath").
--
-- On Forever the suffix is NOT in an item's link (the suffix field is
-- empty): only the auction house's item key carries it (itemSuffix, the
-- game's ItemNameDescription ID - "of Frozen Wrath" is 14337). The full
-- scan and the tooltips only had the link, so every suffix of an item was
-- priced together as the plain item, at the cheapest 15% of them all:
-- gloves worth 4g showed 17s and "Disenchant" (tomzi1, Auction 0.11.3).
--
-- A.SuffixOf finds it, in this order:
--   1. an item key the caller has (browse and search results, posting)
--   2. the item itself (a bag slot, or the tooltip's item GUID): the
--      auction house's key for it
--   3. the link's suffix field, should a client ever fill it
--   4. the name: the full name less the item's own name leaves
--      "of Frozen Wrath", looked up below (the game's own names and IDs)
--      or in what browsing has taught it
-- It answers the suffix ID, 0 for none, or "?" when the item has a suffix
-- whose ID isn't known - never 0 for an item with a suffix, so nothing is
-- priced as the plain item again.
--
-- Blizzard's sell window zeroes the suffix in the key it posts with
-- (AuctionHouseUtil.ConvertItemSellItemKey); nothing here does that.

-- Every "of ..." name in the game's ItemNameDescription table, 14296-14473
-- (Forever, build 70235), lower case. Intellect, Spirit and Stamina have
-- two IDs each: the later one is here, the earlier in ALT_ID.
local SUFFIX_ID = {
    ["of the owl"] = 14299, ["of the eagle"] = 14300, ["of the whale"] = 14301, ["of the bear"] = 14302,
    ["of the gorilla"] = 14303, ["of the falcon"] = 14304, ["of the boar"] = 14305,
    ["of the wolf"] = 14306, ["of the tiger"] = 14307, ["of agility"] = 14308, ["of intellect"] = 14309,
    ["of spirit"] = 14310, ["of stamina"] = 14311, ["of strength"] = 14312, ["of power"] = 14313,
    ["of magic"] = 14314, ["of healing"] = 14315, ["of defense"] = 14316, ["of regeneration"] = 14317,
    ["of concentration"] = 14318, ["of eluding"] = 14319, ["of arcane protection"] = 14320,
    ["of fire protection"] = 14321, ["of frost protection"] = 14322, ["of nature protection"] = 14323,
    ["of shadow protection"] = 14324, ["of the sorcerer"] = 14325, ["of the elder"] = 14326,
    ["of the channeler"] = 14327, ["of the physician"] = 14328, ["of the hierophant"] = 14329,
    ["of the bandit"] = 14330, ["of the beast"] = 14331, ["of the champion"] = 14332,
    ["of the defender"] = 14333, ["of the knight"] = 14334, ["of arcane wrath"] = 14335,
    ["of fiery wrath"] = 14336, ["of frozen wrath"] = 14337, ["of holy wrath"] = 14338,
    ["of nature's wrath"] = 14339, ["of shadow wrath"] = 14340, ["of arcane resistance"] = 14344,
    ["of fire resistance"] = 14345, ["of frost resistance"] = 14346, ["of nature resistance"] = 14347,
    ["of shadow resistance"] = 14348, ["of the monkey"] = 14455, ["of the prophet"] = 14473,
}
local ALT_ID = { [14309] = 14296, [14310] = 14297, [14311] = 14298 }
A.SUFFIX_ID = SUFFIX_ID

local function secret(v) return issecretvalue and issecretvalue(v) or false end

local function usable(s)
    return type(s) == "string" and s ~= "" and not secret(s)
end

--- The price key for a suffix A.SuffixOf answered: the plain item for 0,
--- "item:suffix" otherwise - "item:?" (never priced) when it isn't known.
function A.SuffixKey(itemID, suffix)
    if suffix == "?" then return itemID .. ":?" end
    return A.PriceKey(itemID, suffix)
end

--- The suffix field (the 7th) of an item link, or 0.
function A.LinkSuffix(link)
    if type(link) ~= "string" or secret(link) then return 0 end
    local fields = link:match("item:([%-%d:]+)")
    if not fields then return 0 end
    local i = 0
    for v in (fields .. ":"):gmatch("([%-%d]*):") do
        i = i + 1
        if i == 7 then return tonumber(v) or 0 end
    end
    return 0
end

--- The name a link shows ("[Durable Gloves of Frozen Wrath]"), or nil.
local function linkName(link)
    if type(link) ~= "string" or secret(link) then return nil end
    local name = link:match("|h%[(.-)%]|h")
    return usable(name) and name or nil
end

--- The item's own name, without any suffix, or nil while it isn't loaded.
local function baseName(itemID)
    local CI = C_Item
    local name
    if CI and CI.GetItemNameByID then
        local ok, n = pcall(CI.GetItemNameByID, itemID)
        if ok then name = n end
    end
    if not usable(name) and F.API and F.API.GetItemInfo then
        local ok, n = pcall(F.API.GetItemInfo, itemID)
        if ok then name = n end
    end
    return usable(name) and name or nil
end

--- Can this item have a random suffix at all? Only weapons and armor do.
--- true while that isn't known yet (GetItemInfoInstant needs no item cache,
--- so that's rare).
local function canHaveSuffix(itemID)
    local classID
    local CI = C_Item
    if CI and CI.GetItemInfoInstant then
        local ok, _, _, _, _, _, c = pcall(CI.GetItemInfoInstant, itemID)
        if ok then classID = c end
    end
    if classID == nil and GetItemInfoInstant then
        local ok, _, _, _, _, _, c = pcall(GetItemInfoInstant, itemID)
        if ok then classID = c end
    end
    if type(classID) ~= "number" then return true end
    return classID == 2 or classID == 4
end

--- What browsing taught for one item: { ["of intellect"] = 14296 }, or nil.
local function learnedFor(itemID)
    local db = A.DB()
    return db.suffixSeen and db.suffixSeen[itemID] or nil
end

--- Does this item come in random suffixes? Known once a price was kept
--- for one of its suffixes, or a name was learned for it.
function A.HasSuffixes(itemID)
    itemID = tonumber(itemID)
    if not itemID then return false end
    if learnedFor(itemID) then return true end
    local M = A.Market
    return (M and M.HasSuffixes and M.HasSuffixes(itemID)) and true or false
end

--- A suffix name ("of intellect") to its ID for this item, or nil.
local function lookup(itemID, tail)
    local mine = learnedFor(itemID)
    if mine and mine[tail] then return mine[tail] end
    local id = SUFFIX_ID[tail]
    -- Two IDs for one name: the one this item's prices are kept under.
    local alt = id and ALT_ID[id]
    if alt then
        local M = A.Market
        local items = M and M.Book and M.Book().items
        if items and items[itemID .. ":" .. alt] and not items[itemID .. ":" .. id] then return alt end
    end
    return id
end

--- What's left after the item's own name, lower case ("of frozen wrath"):
--- "" when nothing is, nil when the full name doesn't start with it.
local function tailAfter(base, full)
    if #full < #base or full:sub(1, #base) ~= base then return nil end
    return string.lower(full:sub(#base + 1):match("^%s*(.-)%s*$") or "")
end

--- The longest known suffix name the (lower case) name ends with, or nil.
local function knownEnding(itemID, low)
    local best
    local function try(t)
        if #low > #t + 1 and low:sub(-#t - 1) == " " .. t and (not best or #t > #best) then best = t end
    end
    for t in pairs(learnedFor(itemID) or {}) do try(t) end
    for t in pairs(SUFFIX_ID) do try(t) end
    return best
end

--- The suffix a full item name shows: its ID, 0 for none, or "?" for one
--- whose ID isn't known.
function A.NameSuffix(itemID, full)
    itemID = tonumber(itemID)
    if not itemID then return 0 end
    -- "Elixir of Agility", "Scroll of Stamina": not gear, never a suffix.
    if not canHaveSuffix(itemID) then return 0 end
    local none = A.HasSuffixes(itemID) and "?" or 0
    if not usable(full) then return none end
    local base = baseName(itemID)
    local tail = base and tailAfter(base, full)
    if tail then
        -- Only "of ..." is a suffix; anything else on the name isn't one.
        if tail == "" or tail:sub(1, 3) ~= "of " then return none end
        return lookup(itemID, tail) or "?"
    end
    -- The item's own name isn't loaded yet. A known suffix at the end of
    -- the name only counts for an item known to come in suffixes: it can't
    -- be told from an item simply called that ("Robe of Power").
    local ending = knownEnding(itemID, string.lower(full))
    if ending then
        if A.HasSuffixes(itemID) then return lookup(itemID, ending) or "?" end
        return "?"
    end
    return none
end

--- The auction house's own key for the item a context points at.
local function fromItem(itemID, ctx)
    local AH = C_AuctionHouse
    if not (AH and AH.GetItemKeyFromItem) then return nil end
    local loc = ctx.loc
    local CI = C_Item
    if not loc and usable(ctx.guid) and CI and CI.GetItemLocation then
        local ok, l = pcall(CI.GetItemLocation, ctx.guid)
        if ok then loc = l end
    end
    if not loc and ctx.bag and ctx.slot and ItemLocation and ItemLocation.CreateFromBagAndSlot then
        local ok, l = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, ctx.bag, ctx.slot)
        if ok then loc = l end
    end
    if not loc then return nil end
    local ok, key = pcall(AH.GetItemKeyFromItem, loc)
    if not ok or type(key) ~= "table" or (key.itemID and key.itemID ~= itemID) then return nil end
    local s = tonumber(key.itemSuffix)
    if s and s ~= 0 then return s end
end

--- Which suffix an item has: its ID, 0 for none, or "?" (it has one, but
--- which isn't known). `ctx` (optional) may hold
---   itemKey  an auction house item key for it
---   loc      its ItemLocation;  guid  its item GUID;  bag, slot
---   name     its full name (the full scan's)
function A.SuffixOf(itemID, link, ctx)
    itemID = tonumber(itemID)
    if not itemID then return 0 end
    if type(ctx) ~= "table" then ctx = nil end
    local k = ctx and ctx.itemKey
    local s = type(k) == "table" and tonumber(k.itemSuffix)
    if s and s ~= 0 then return s end
    s = ctx and fromItem(itemID, ctx)
    if s then return s end
    s = A.LinkSuffix(link)
    if s ~= 0 then return s end
    local full = ctx and usable(ctx.name) and ctx.name or linkName(link)
    if type(link) == "string" and not secret(link) and F.API and F.API.GetItemInfo then
        local ok, n = pcall(F.API.GetItemInfo, link)
        if ok and usable(n) and (not full or #n > #full) then full = n end
    end
    return A.NameSuffix(itemID, full)
end

--- Learn a suffix from the auction house: an item key's ID with the name
--- shown for it. Only what the table above doesn't already say is kept.
function A.LearnSuffix(itemID, full, suffix)
    itemID, suffix = tonumber(itemID), tonumber(suffix)
    if not (itemID and suffix and suffix ~= 0 and usable(full)) then return end
    local base = baseName(itemID)
    local tail = base and tailAfter(base, full)
    if not tail or tail:sub(1, 3) ~= "of " or SUFFIX_ID[tail] == suffix then return end
    local db = A.DB()
    db.suffixSeen = db.suffixSeen or {}
    local mine = db.suffixSeen[itemID] or {}
    db.suffixSeen[itemID] = mine
    mine[tail] = suffix
end

------------------------------------------------------------- Price memory

local Prices = {}
A.Prices = Prices

local KEEP_DAYS = 14

local function today() return math.floor(time() / 86400) end

-- Per realm GROUP (2.8.11, Buzzje): every shard of a ruleset is one
-- market; older shard tables are folded in (Market.FoldBooks).
local function realmTable()
    local db = A.DB()
    local M = A.Market
    if M and M.EnsureFolded then M.EnsureFolded() end
    local realm = (M and M.RealmGroup) and (M.RealmGroup()) or F.RealmKey()
    db.prices[realm] = db.prices[realm] or {}
    return db.prices[realm]
end

--- Remember the lowest unit price seen today for an item.
function Prices:Record(priceKey, unitPrice)
    if not priceKey or not unitPrice or unitPrice <= 0 then return end
    local t = realmTable()
    local days = t[priceKey]
    if type(days) ~= "table" then days = {}; t[priceKey] = days end
    local d = today()
    if not days[d] or unitPrice < days[d] then days[d] = unitPrice end
end

--- Average of the daily lowest prices over the last two weeks, or nil.
function Prices:Average(priceKey)
    local days = realmTable()[priceKey]
    if type(days) ~= "table" then return nil end
    local cutoff, sum, n = today() - KEEP_DAYS, 0, 0
    for d, p in pairs(days) do
        if d > cutoff then sum = sum + p; n = n + 1 end
    end
    if n == 0 then return nil end
    return math.floor(sum / n + 0.5)
end

--- On how many of the last two weeks' days a price was seen (0 when none).
function Prices:Days(priceKey)
    local days = realmTable()[priceKey]
    if type(days) ~= "table" then return 0 end
    local cutoff, n = today() - KEEP_DAYS, 0
    for d in pairs(days) do if d > cutoff then n = n + 1 end end
    return n
end

--- Drop days older than two weeks. Run once per login.
function Prices:Prune()
    local cutoff = today() - KEEP_DAYS
    for _, realm in pairs(A.DB().prices) do
        for key, days in pairs(realm) do
            if type(days) == "table" then
                for d in pairs(days) do
                    if d <= cutoff then days[d] = nil end
                end
                if next(days) == nil then realm[key] = nil end
            else
                realm[key] = nil
            end
        end
    end
end

-------------------------------------------------------------- Ignore list

local Ignore = {}
A.Ignore = Ignore

function Ignore:Has(itemID) return itemID and A.DB().ignore[itemID] and true or false end
function Ignore:Add(itemID) if itemID then A.DB().ignore[itemID] = true end end
function Ignore:Remove(itemID) if itemID then A.DB().ignore[itemID] = nil end end
function Ignore:Clear() wipe(A.DB().ignore) end

function Ignore:List()
    local out = {}
    for id, on in pairs(A.DB().ignore) do
        if on then out[#out + 1] = id end
    end
    table.sort(out)
    return out
end

---------------------------------------------------------------- Hold

-- HOLD (Equinox 11-24, Walord OK 11-25): "not now" for an item - kept out
-- of Posting AND the sniper until its timer runs out, then back to normal.
-- WON'T POST's other reasons stay as they were (a right-click is the
-- permanent "never"). Account-wide, like the ignore list: itemID -> when
-- the hold ends (time()). Expired holds are dropped as they're read.
local Hold = {}
A.Hold = Hold
Hold.CHOICES = { 2, 8, 24 }   -- hours: the auction house's own lengths

local function held()
    local db = A.DB()
    db.held = db.held or {}
    return db.held
end

--- The hold length picked in settings, in seconds (24 hours to start).
function Hold.Default()
    local h = tonumber(A.Get("post.holdHours", 24)) or 24
    return h * 3600
end

--- When the item's hold ends, or nil when it isn't held.
function Hold:Until(itemID)
    if not itemID then return nil end
    local list = held()
    local t = list[itemID]
    if not t then return nil end
    if t <= time() then list[itemID] = nil return nil end
    return t
end

function Hold:Has(itemID) return self:Until(itemID) ~= nil end
function Hold:Add(itemID, seconds) if itemID then held()[itemID] = time() + (seconds or Hold.Default()) end end
function Hold:Remove(itemID) if itemID then held()[itemID] = nil end end

--- Seconds left, or 0.
function Hold:Left(itemID)
    local t = self:Until(itemID)
    return t and math.max(0, t - time()) or 0
end

--- "5h 20m", "40m", "under a minute".
function Hold.Text(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    local h, m = math.floor(seconds / 3600), math.floor((seconds % 3600) / 60)
    if h > 0 then return m > 0 and (h .. "h " .. m .. "m") or (h .. "h") end
    if m > 0 then return m .. "m" end
    return "under a minute"
end

-------------------------------------------------------- Sniper skip list

-- Items the sniper never buys, on every target (SkullCandyEdit: low-level
-- weapons to disenchant, but not the crafted Magic Wands, which can't be).
-- Two kinds of entry, account-wide:
--   ids    an exact item - right-click it in BOUGHT THIS RUN, or drag it
--          from your bags onto the list
--   words  part of a name, typed - "magic wand" skips Lesser and Greater
--          Magic Wand alike
local Skip = {}
A.Skip = Skip

local function skipDB()
    local db = A.DB()
    db.sniperSkip = db.sniperSkip or {}
    local s = db.sniperSkip
    s.ids = s.ids or {}
    s.words = s.words or {}
    return s
end

local function lower(s) return (string.lower(s or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")) end

-- (2.8.12, a CurseForge comment 11-21: a skipped item's live board tile
-- goes the moment it's skipped - SKIP_CHANGED ends a loop on it, then
-- SNIPER_BOARD redraws the board.)
local function skipChanged()
    A:Fire("SKIP_CHANGED")
    A:Fire("SNIPER_BOARD")
end

function Skip:AddID(itemID) if itemID then skipDB().ids[itemID] = true skipChanged() end end
function Skip:RemoveID(itemID) if itemID then skipDB().ids[itemID] = nil skipChanged() end end

--- Add typed words; false when there is nothing to add or it's already there.
function Skip:AddWords(text)
    local w = lower(text)
    if w == "" then return false end
    for _, have in ipairs(skipDB().words) do if have == w then return false end end
    table.insert(skipDB().words, w)
    skipChanged()
    return true
end

function Skip:RemoveWords(text)
    local list = skipDB().words
    for i = #list, 1, -1 do if list[i] == text then table.remove(list, i) end end
    skipChanged()
end

function Skip:Clear()
    local s = skipDB()
    wipe(s.ids)
    wipe(s.words)
    skipChanged()
end

function Skip:IDs()
    local out = {}
    for id, on in pairs(skipDB().ids) do if on then out[#out + 1] = id end end
    table.sort(out)
    return out
end

function Skip:Words() return skipDB().words end

function Skip:Count() return #self:IDs() + #skipDB().words end
function Skip:HasWords() return #skipDB().words > 0 end

--- Do typed words catch this name? Every word, in any order, like the
--- sniper's own search ("wand magic" catches "Lesser Magic Wand").
local function wordsCatch(words, name)
    for word in string.gmatch(words, "%S+") do
        if not string.find(name, word, 1, true) then return false end
    end
    return true
end

--- Is this item on the skip list? `name` may be nil (not loaded yet).
--- Returns true, false, or nil when only the name could tell and it isn't
--- known yet.
function Skip:Catches(itemID, name)
    local s = skipDB()
    if itemID and s.ids[itemID] then return true end
    if #s.words == 0 then return false end
    if not name or name == "" then return nil end
    name = string.lower(name)
    for _, w in ipairs(s.words) do
        if wordsCatch(w, name) then return true end
    end
    return false
end

--- The items your scans have priced whose names hold every typed word -
--- the game has no list of all items, but everything the sniper could buy
--- has passed through the auction house, so the price memory is the list.
--- Names the game hasn't loaded yet are asked for and turn up as you type.
--- Returns { { id, name, icon }, ... } sorted by name (at most `max`) and
--- how many matched in all.
local nameCache = {}     -- itemID -> name, this session
function Skip:Preview(text, max)
    local w = lower(text)
    local out, seen, n = {}, {}, 0
    if #w < 3 then return out, 0 end
    local nameOf = (C_Item and C_Item.GetItemNameByID) or function(id)
        local getInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
        return getInfo and (getInfo(id))
    end
    for key in pairs(realmTable()) do
        local id = tonumber(tostring(key):match("^(%d+)"))
        if id and not seen[id] then
            seen[id] = true
            local name = nameCache[id]
            if not name then
                local ok, got = pcall(nameOf, id)
                if ok and type(got) == "string" and got ~= "" then
                    name = got
                    nameCache[id] = got
                end
            end
            if name and wordsCatch(w, string.lower(name)) then
                n = n + 1
                out[#out + 1] = { id = id, name = name }
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    for i = #out, (max or 6) + 1, -1 do out[i] = nil end
    local iconOf = C_Item and C_Item.GetItemIconByID
    for _, e in ipairs(out) do
        if iconOf then
            local ok, icon = pcall(iconOf, e.id)
            if ok then e.icon = icon end
        end
    end
    return out, n
end

------------------------------------------------------- Posting conditions

-- Each column is an ordered list, checked top to bottom; the first
-- condition that has a price wins. A condition is
--   { src = "lowest" | "average" | "vendor" | "fixed", mult = number|nil,
--     amount = copper (fixed only) }
local Conditions = {}
A.Conditions = Conditions

Conditions.SOURCES = {
    { key = "lowest",  name = "Lowest on the AH", desc = "The cheapest listing right now (MATCH), or under it when you click a line's UNDERCUT." },
    { key = "average", name = "Average seen",     desc = "Average of the daily lowest price over the last 14 days, from your own searches." },
    { key = "vendor",  name = "Vendor price",     desc = "What a merchant pays for it." },
    { key = "fixed",   name = "Fixed amount",     desc = "An exact price you type in." },
}
Conditions.SOURCE_NAME = {}
for _, s in ipairs(Conditions.SOURCES) do Conditions.SOURCE_NAME[s.key] = s.name end

Conditions.COLUMNS = {
    { key = "min",    name = "Minimum price", desc = "Never post below this." },
    { key = "normal", name = "Normal price",  desc = "The price you post at." },
    { key = "max",    name = "Maximum price", desc = "Never post above this." },
}

Conditions.DEFAULT = {
    min    = { { src = "vendor", mult = 1.1 } },
    normal = { { src = "lowest" }, { src = "average" }, { src = "vendor", mult = 3 } },
    max    = { { src = "average", mult = 5 }, { src = "vendor", mult = 20 } },
}

local cache

-- Stored as one string: Config merges tables key by key, which would stitch
-- two lists together. A string replaces whole.
function Conditions:Get()
    if cache then return cache end
    local raw = A.Get("conditions.data")
    local data = type(raw) == "string" and raw ~= "" and F.Serialize.Decode(raw) or nil
    data = type(data) == "table" and data or F.CopyTable(self.DEFAULT)
    for _, col in ipairs(self.COLUMNS) do
        local list = data[col.key]
        local clean = {}
        if type(list) == "table" then
            for i = 1, #list do
                local c = list[i]
                if type(c) == "table" and self.SOURCE_NAME[c.src] then clean[#clean + 1] = c end
            end
        end
        data[col.key] = clean
    end
    cache = data
    return data
end

function Conditions:Save(data)
    cache = nil
    A.Set("conditions.data", F.Serialize.Encode(data))
end

function Conditions:Reset()
    cache = nil
    A.Set("conditions.data", "")
end

function Conditions:Invalidate() cache = nil end

--- Short label, "Vendor price × 1.5".
function Conditions.Describe(c)
    if c.src == "fixed" then return "Fixed " .. A.MoneyPlain(c.amount or 0) end
    local name = Conditions.SOURCE_NAME[c.src] or c.src
    if c.mult and c.mult ~= 1 then
        return string.format("%s \195\151 %s", name, (string.format("%.2f", c.mult):gsub("%.?0+$", "")))
    end
    return name
end
