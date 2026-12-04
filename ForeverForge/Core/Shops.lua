--[[---------------------------------------------------------------------------
    ForeverForge - Core/Shops.lua

    The shop book behind "Where to buy" (core 2.9.0, Walord 11-16): every
    shop anyone of yours opens, with everything it sells - so the finder
    window (UI/ShopFinder.lua), the item tooltip's "Sold by" line and the
    low pet food warning can say where to buy something, nearest first.

    ONLY Forever data (Walord's rule): no vendor lists from Classic, Retail,
    Wowhead or any other version. There is no ready-made list of WoW
    Forever's vendors, so the book is built by players: the shops you open,
    plus the shops other ForeverForge players open and share (F.Net).

    Kept account-wide in ForeverForgeDB.shopBook:
      shops[npcID] = { n = name, map, x, y (0-100), mn = map name,
          f = faction it serves ("Alliance" / "Horde", nil = everyone),
          fa / fh = seen by an Alliance / Horde character, at = server
          time of the visit, src = "me" | "shared", imp = "training" (came
          from Training's book), items = { [itemID] = { p = copper for one,
          q = lot size (> 1 only), lim = limited stock, x = other costs
          ("i<itemID>*<n>+c<currencyID>*<n>", "?" when unreadable) } } }
      names[itemID] = the name the shop showed (for searching)
      diet = { loc, names = { [food type] = the game's word for it },
          ev = { [food type] = { y = { [word] = true } } } (what the pets
          that ate one had in their diets), items = { [itemID] = { y, t } }
          (fallback tags), warned = { [itemID] = true } }
    Your own visit replaces that shop's list (what it no longer sells drops
    out); a shared one only adds or improves (2.9.5, below).
    At login, Training's ForeverForgeTrainingDB.shops (mats only) is taken
    in once, never over a newer visit here.

    Pet food types come from Forever's own item data (Core/PetFoodData.lua,
    generated from Item.db2 ItemPetFoodID + ItemPetFood.db2 by
    D:/AddonVersions/Data/make_pet_food.py): Meat, Fish, Bread, Cheese,
    Fruit, Fungus (and Raw Meat / Raw Fish). While a hunter's pet is out,
    food in the book and the bags is asked C_PetInfo.CanPetEatItem - only
    as a check and a fallback: it gives each food type its name in the
    game's own words (C_PetInfo.GetPetFoodTypes; English: ItemPetFood's
    names), tags food the data has no type for, notes (Info) a pet eating
    food outside its diet by the data, and the Pet food category asks it
    directly. Only a yes counts - a pet can turn food down for other
    reasons (its level, say), so a no proves nothing. Not shared.

    Sharing (F.Net channel "SHOP", hidden addon whispers): a shop you open
    goes out a few seconds later, and a slow trickle of your book follows
    (one shop every few minutes, yours first). The newest visit wins per
    shop; what came from someone else is kept as "shared". Switch it off in
    Core » Automations » Where to buy.
    MONEY SAFETY (2.9.4, audit 11-19 - Auction's sniper caps what it pays
    by these prices): a shared visit never replaces or changes a shop you
    opened yourself (src "me"), however new it says it is; a visit dated
    more than a minute ahead is refused; each shared shop keeps who sent
    it (by); every price must be over 0 (or come with other costs), and
    item IDs and lot sizes must be sane. A sender whose messages keep
    failing those checks is muted for a week (book.muted) and their shops
    are dropped.
    MONEY SAFETY (2.9.5, sageris 11-19): a newer shared visit of a shop
    known only from shared visits no longer replaces it whole. It adds
    items and takes lower prices at once; anything that would weaken what
    is known - an item left out, a higher price, newly "limited" or with
    other costs - waits (pend[itemID] = { by, it }) until a second,
    different sender's visit agrees. Your own visit still replaces the
    shop whole. Shared shops also keep vby = who sent the newest visit.
    NAMES IN YOUR LANGUAGE ONLY (2.9.6, Wohee 11-20: a vendor shared from
    a Chinese game showed as boxes in an English one): a shop's message
    now ends with the sender's game language (GetLocale). A shared NPC or
    zone name is kept only when it's in your game's language - the same
    language, or for an older sender that doesn't say, the right script
    (SH.Foreign). The zone is always named by your own game from the map
    ID (C_Map.GetMapInfo); a shop with no name we can use is named from
    your own records (Training's shops, trainers and recipe vendors), the
    game's creature cache, else "a vendor" (rows: unnamed = true; SH.Where
    says "a vendor in <zone>"). Saved shared names from another language
    are cleared at login (SH.CleanForeign). Your own shops are untouched.

    API:
      F.Shops.For(itemID, opts)     -> rows, nearest first (see SH.For)
      F.Shops.Nearest(itemID)       -> the first of those, or nil
      F.Shops.Search(text, max)     -> { { id, name, shops }, ... }
      F.Shops.Category(key)         -> { itemID, ... } in the book
      F.Shops.ForCategory(key, max) -> rows for every item of a category
      F.Shops.Pin(row)              -> map pin + tracking arrow
      F.Shops.Count()               -> shops known, of those from you
      F.Shops.OnChange(fn)          -> fn(why) when the book changes
      F.Shops.Where(row)            -> "Shop, Zone" / "a vendor in Zone"

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
if not F then return end

local SH = {}
F.Shops = SH

SH.CHANNEL = "SHOP"           -- F.Net channel
SH.PROTO = "1"

local MAX_ITEMS = 400          -- items kept per shop
local MSG_ROOM = 1250          -- bytes of items in one message (F.Net cuts it in pieces)
local TRICKLE_EVERY = 300      -- seconds between two trickled shops
local RESEND_GAP = 30 * 60     -- a shop isn't sent again within this
local SHARE_MAX_AGE = 60 * 86400   -- trickle: shared shops seen in the last 60 days
local MAX_PAST = 400 * 86400   -- a shared visit older than this is refused
local FUTURE_SKEW = 60         -- a shared visit dated later than now + this is refused
local MUTE_FOR = 7 * 86400     -- a sender who keeps failing the checks: ignored this long
local BAD_MIN = 3              -- refused messages from one sender before the mute
local LEARN_GAP = 20           -- seconds between two diet passes on bag changes
local ROWS_MAX = 150

local floor, lower, format = math.floor, string.lower, string.format

------------------------------------------------------------------ Helpers

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g end
end

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

local function now() return (F.Now and F.Now()) or (time and time()) or 0 end

local function store() return F.Config and F.Config.GetStore and F.Config:GetStore("core") end
local function opt(path, fallback)
    local s = store()
    if not s then return fallback end
    local v = s:Get(path, fallback)
    if v == nil then return fallback end
    return v
end

--- A note for the error log's Info (why something didn't happen).
local function note(msg, context)
    local E = F.Errors
    if E and E.Note then E.Note(ADDON, "Where to buy: " .. tostring(msg), { context = context }) end
end

local function report(msg)
    local E = F.Errors
    if E and E.Report then E.Report(ADDON, "error", "Where to buy: " .. tostring(msg)) end
end

-- Listeners: fn(why) when the book changes ("visit", "shared", "import",
-- "diet").
local listeners = {}
function SH.OnChange(fn) listeners[#listeners + 1] = fn end

local indexDirty = true
local function changed(why)
    indexDirty = true
    for _, fn in ipairs(listeners) do
        local ok, err = pcall(fn, why)
        if not ok and F.Errors and F.Errors.Caught then F.Errors.Caught("where to buy", err) end
    end
end

------------------------------------------------------------------ The book

local scratch = { shops = {}, names = {}, diet = { names = {}, ev = {}, items = {}, warned = {} } }

--- The saved book (a scratch one until the saved variables are in).
local function book()
    if type(ForeverForgeDB) ~= "table" then return scratch end
    local b = ForeverForgeDB.shopBook
    if type(b) ~= "table" then
        b = { v = 1 }
        ForeverForgeDB.shopBook = b
    end
    if type(b.shops) ~= "table" then b.shops = {} end
    if type(b.names) ~= "table" then b.names = {} end
    return b
end
SH.Book = book

local function shops() return book().shops end

--- The diet notes, for this game language (another language's names
--- can't be compared: they start over).
local function dietDB()
    local b = book()
    local loc = (GetLocale and GetLocale()) or "enUS"
    local d = b.diet
    if type(d) ~= "table" or d.loc ~= loc then
        d = { loc = loc }
        b.diet = d
    end
    for _, k in ipairs({ "names", "ev", "items", "warned" }) do
        if type(d[k]) ~= "table" then d[k] = {} end
    end
    return d
end
SH.DietDB = dietDB

-- itemID -> { npcID, ... } of the shops selling it, rebuilt on change.
local index = {}
local function getIndex()
    if not indexDirty then return index end
    index = {}
    for npc, s in pairs(shops()) do
        if type(s) == "table" and type(s.items) == "table" then
            for id in pairs(s.items) do
                local l = index[id]
                if not l then l = {} index[id] = l end
                l[#l + 1] = npc
            end
        end
    end
    indexDirty = false
    return index
end

--- How many shops are known, and how many of those you opened yourself.
function SH.Count()
    local n, mine = 0, 0
    for _, s in pairs(shops()) do
        if type(s) == "table" then
            n = n + 1
            if s.src ~= "shared" then mine = mine + 1 end
        end
    end
    return n, mine
end

------------------------------------------------------------------ Where

local function playerFaction()
    local f = call(UnitFactionGroup, "player")
    if f == "Alliance" or f == "Horde" then return f end
end
SH.PlayerFaction = playerFaction

--- Where the player is: map ID, x, y (0-100), map name.
function SH.Here()
    local map = C_Map and call(C_Map.GetBestMapForUnit, "player")
    if map ~= nil and (secret(map) or type(map) ~= "number") then map = nil end
    local x, y
    if map then
        local pos = call(C_Map.GetPlayerMapPosition, map, "player")
        if pos and pos.GetXY then
            local ok, a, b = pcall(pos.GetXY, pos)
            if ok and type(a) == "number" and type(b) == "number" and not secret(a) then x, y = a, b end
        end
    end
    local info = map and call(C_Map.GetMapInfo, map)
    local name = type(info) == "table" and info.name or nil
    if name ~= nil and secret(name) then name = nil end
    return map, x and floor(x * 1000 + 0.5) / 10, y and floor(y * 1000 + 0.5) / 10, name
end

--- A map spot (x, y 0-1) as world coordinates: continent, x, y (yards).
local function worldPos(map, x, y)
    if not (map and x and y and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local ok, cont, pos = pcall(function() return C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x, y)) end)
    if not ok or not cont or not pos or secret(cont) then return nil end
    local okXY, wx, wy = pcall(pos.GetXY, pos)
    if not okXY or type(wx) ~= "number" or type(wy) ~= "number" then return nil end
    return cont, wx, wy
end

-- A shop's world spot, worked out once per session per spot.
local posCache = {}
local function shopPos(npc, s)
    if not (s.map and s.x and s.y) then return nil end
    local key = s.map .. ":" .. s.x .. ":" .. s.y
    local c = posCache[npc]
    if c and c.key == key then return c.cont, c.x, c.y end
    local cont, wx, wy = worldPos(s.map, s.x / 100, s.y / 100)
    -- (Not kept when the map couldn't say: asked again next time.)
    if cont then posCache[npc] = { key = key, cont = cont, x = wx, y = wy } end
    return cont, wx, wy
end

-- The player's world spot, read at most once a second.
local mePos = { at = -10 }
local function playerPos()
    local t = GetTime and GetTime() or 0
    if t - mePos.at < 1 then return mePos.cont, mePos.x, mePos.y end
    mePos.at = t
    local map, x, y = SH.Here()
    local cont, wx, wy
    if map and x and y then cont, wx, wy = worldPos(map, x / 100, y / 100) end
    mePos.cont, mePos.x, mePos.y = cont, wx, wy
    return cont, wx, wy
end
--- (Tests: forget the player's spot so the next ask reads it again.)
function SH.ForgetPosition() mePos.at = -10 posCache = {} end

--- Does this shop serve your faction? Shops of the other faction hide.
local function friendly(s, mine)
    if not s.f then return true end
    mine = mine or playerFaction()
    return not mine or s.f == mine
end
SH.Friendly = friendly

------------------------------------------------------------------ Names

-- 2.9.6 (Wohee 11-20): a vendor shared from a Chinese game showed as
-- boxes in an English one. Only names in your game's language are shown;
-- the zone always comes from your own game (the map ID).

-- Game languages written in Latin letters.
local LATIN = { enUS = true, enGB = true, deDE = true, frFR = true, esES = true, esMX = true,
    itIT = true, ptBR = true, ptPT = true }

--- Your game's language ("enUS" when it can't say).
local function myLocale()
    local l = call(GetLocale)
    if type(l) ~= "string" or secret(l) or l == "" then return "enUS" end
    return l
end
SH.MyLocale = myLocale

--- The same game language? (English games name things alike.)
local function sameLanguage(a, b)
    if a == b then return true end
    return type(a) == "string" and type(b) == "string" and a:sub(1, 2) == "en" and b:sub(1, 2) == "en"
end
SH.SameLanguage = sameLanguage

-- Is one character (code point) written in Latin letters (or the
-- punctuation and currency signs Latin text uses)?
local function latinChar(cp)
    return cp < 0x250 or (cp >= 0x1E00 and cp <= 0x1EFF) or (cp >= 0x2000 and cp <= 0x206F)
        or (cp >= 0x20A0 and cp <= 0x20CF)
end

--- Does a UTF-8 string have a character that isn't Latin? (A broken
--- byte counts as one.)
local function hasNonLatin(s)
    local i, n = 1, #s
    while i <= n do
        local c = s:byte(i)
        local cp, len
        if c < 0x80 then cp, len = c, 1
        elseif c >= 0xC2 and c < 0xE0 then cp, len = c % 0x20, 2
        elseif c >= 0xE0 and c < 0xF0 then cp, len = c % 0x10, 3
        elseif c >= 0xF0 and c < 0xF5 then cp, len = c % 0x08, 4
        else return true end
        for k = 1, len - 1 do
            local d = s:byte(i + k)
            if not d or d < 0x80 or d > 0xBF then return true end
            cp = cp * 64 + d % 64
        end
        if not latinChar(cp) then return true end
        i = i + len
    end
    return false
end

local foreignCache = {}
--- Is `text` (a name) written for another game's language than `loc`
--- (yours by default)? In a Latin-letter game (English, German...): any
--- character of another script (Chinese, Korean, Russian...). In any
--- other game: Latin letters only.
function SH.Foreign(text, loc)
    if type(text) ~= "string" or secret(text) or text == "" then return false end
    local latinGame = LATIN[loc or myLocale()] and true or false
    local key = (latinGame and "L" or "O") .. text
    local hit = foreignCache[key]
    if hit ~= nil then return hit end
    local other = hasNonLatin(text)
    local r
    if latinGame then r = other else r = (not other) and text:find("%a") ~= nil end
    foreignCache[key] = r
    return r
end

--- May a shared name show in your game? `loc`: the sender's game
--- language (nil from older versions, which don't say: the script
--- decides). Never "?" or empty.
local function usableName(text, loc)
    if type(text) ~= "string" or secret(text) or text == "" or text == "?" then return false end
    if loc and not sameLanguage(loc, myLocale()) then return false end
    return not SH.Foreign(text)
end
SH.UsableName = usableName

local mapNames = {}
--- A map's name in your game's words (C_Map.GetMapInfo), or nil.
function SH.MapName(map)
    map = tonumber(map)
    if not map then return nil end
    local n = mapNames[map]
    if n then return n end
    local info = C_Map and call(C_Map.GetMapInfo, map)
    n = type(info) == "table" and info.name or nil
    if type(n) ~= "string" or secret(n) or n == "" then return nil end
    mapNames[map] = n
    return n
end

-- npcID -> its name from your own records: Training's shops, trainers
-- and recipe vendors (what you opened, in your game's words), and its
-- built-in list (English, for English games). Built when first asked,
-- again a minute after a miss (you may have opened it since).
local ownNames, ownAt = nil, -1e9
local function buildOwnNames()
    local out = {}
    local function add(npc, name)
        npc = tonumber(npc)
        if npc and type(name) == "string" and name ~= "" and name ~= "?" and not out[npc]
            and not secret(name) and not SH.Foreign(name) then
            out[npc] = name
        end
    end
    local function scan(src)
        if type(src) ~= "table" then return end
        for npc, s in pairs(type(src.shops) == "table" and src.shops or {}) do
            if type(s) == "table" then add(npc, s.n) end
        end
        for npc, t in pairs(type(src.trainers) == "table" and src.trainers or {}) do
            if type(t) == "table" then add(npc, t.name) end
        end
        for _, r in pairs(type(src.recipes) == "table" and src.recipes or {}) do
            local v = type(r) == "table" and r.vendor
            if type(v) == "table" then add(v.npc, v.name) end
        end
    end
    scan(_G.ForeverForgeTrainingDB)
    local TR = _G.ForeverForgeTraining
    if myLocale():sub(1, 2) == "en" and type(TR) == "table" then scan(TR.Data) end
    return out
end

-- The game's creature cache, through a unit link's tooltip (only NPCs
-- this game has seen; a miss isn't asked again for a minute).
local creatureMiss = {}
local function creatureName(npc)
    if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return nil end
    local t = GetTime and GetTime() or 0
    if creatureMiss[npc] and t - creatureMiss[npc] < 60 then return nil end
    local data = call(C_TooltipInfo.GetHyperlink, format("unit:Creature-0-0-0-0-%d-0000000000", npc))
    local line = type(data) == "table" and type(data.lines) == "table" and data.lines[1]
    local n = type(line) == "table" and line.leftText or nil
    if type(n) ~= "string" or secret(n) or n == "" or n == _G.UNKNOWNOBJECT or n == _G.UNKNOWN
        or n == _G.RETRIEVING_DATA or n == _G.RETRIEVING_ITEM_INFO or SH.Foreign(n) then
        creatureMiss[npc] = t
        return nil
    end
    return n
end

local localNames = {}
--- An NPC's name from your own game: your records, else the creature
--- cache. nil when nothing here knows it.
function SH.LocalName(npc)
    npc = tonumber(npc)
    if not npc then return nil end
    local n = localNames[npc]
    if n then return n end
    local t = GetTime and GetTime() or 0
    if not ownNames or (t - ownAt >= 60 and not ownNames[npc]) then
        ownNames, ownAt = buildOwnNames(), t
    end
    n = ownNames[npc] or creatureName(npc)
    if n then localNames[npc] = n end
    return n
end

--- (Tests: forget the names worked out this session.)
function SH.ForgetNames()
    ownNames, ownAt = nil, -1e9
    localNames, creatureMiss, mapNames, foreignCache = {}, {}, {}, {}
end

--- A shop's name to show: its own (your visit; a shared one only in your
--- game's language), else your own game's (SH.LocalName), else nil.
function SH.ShopName(npc, s)
    local n = type(s) == "table" and s.n
    if type(n) == "string" and n ~= "" and n ~= "?" and not secret(n) then
        if s.src ~= "shared" or usableName(n, s.loc) then return n end
    end
    return SH.LocalName(npc)
end

--- A shop's zone to show: your game's name for its map, else what was
--- recorded (a shared one only in your game's language), else nil.
function SH.ZoneName(s)
    if type(s) ~= "table" then return nil end
    local z = SH.MapName(s.map)
    if z then return z end
    local mn = s.mn
    if type(mn) == "string" and mn ~= "" and mn ~= "?" and not secret(mn) then
        if s.src ~= "shared" or usableName(mn, s.loc) then return mn end
    end
    return nil
end

--- A row's "who, where": "Shop, Zone", or "a vendor in Zone" when no name
--- in your language is known.
function SH.Where(r)
    if type(r) ~= "table" then return "?" end
    local zone = (type(r.mapName) == "string" and r.mapName ~= "?" and r.mapName ~= "") and r.mapName or nil
    if r.unnamed then return zone and ("a vendor in " .. zone) or "a vendor" end
    return tostring(r.name or "?") .. (zone and (", " .. zone) or "")
end

--- Shared shops' saved names from another game's language out (2.9.6,
--- at login): the zone is named from the map; the shop from your own
--- game, else "a vendor". Your own shops are never touched. -> how many.
function SH.CleanForeign()
    local b = book()
    if b == scratch then return 0 end
    local n = 0
    for _, s in pairs(b.shops) do
        if type(s) == "table" and s.src == "shared" then
            if type(s.n) == "string" and s.n ~= "?" and not usableName(s.n, s.loc) then
                s.n = "?"
                n = n + 1
            end
            if s.mn ~= nil and not usableName(s.mn, s.loc) then
                s.mn = nil
                n = n + 1
            end
        end
    end
    if n > 0 then changed("names") end
    return n
end

------------------------------------------------------------------ Asking

local function rowFor(npc, s, id, it, cont, px, py)
    -- (2.9.6) Names in your game's language only: no name we can show is
    -- "a vendor" (unnamed), the zone is your game's name for the map.
    local name = SH.ShopName(npc, s)
    local r = { npc = npc, id = id, name = name or "a vendor", unnamed = name == nil or nil, map = s.map, x = s.x,
        y = s.y, mapName = SH.ZoneName(s) or "?",
        price = it.p, lot = it.q, limited = it.lim and true or false, ext = it.x, at = s.at, src = s.src,
        faction = s.f }
    if cont then
        local sc, sx, sy = shopPos(npc, s)
        if sc and sc == cont then
            r.dist = math.sqrt((sx - px) ^ 2 + (sy - py) ^ 2)
        elseif sc then
            r.otherContinent = true
        end
    end
    return r
end

-- Nearest first; then the rest (other continents, unknown spots) by name.
local function sortRows(a, b)
    if (a.dist ~= nil) ~= (b.dist ~= nil) then return a.dist ~= nil end
    if a.dist and b.dist and a.dist ~= b.dist then return a.dist < b.dist end
    if a.name ~= b.name then return a.name < b.name end
    if (a.price or 0) ~= (b.price or 0) then return (a.price or 0) < (b.price or 0) end
    return (a.id or 0) < (b.id or 0)
end
SH.SortRows = sortRows

--- Every shop known to sell an item, for your faction (opts.allFactions:
--- both): { npc, id, name ("a vendor" with unnamed = true when no name in
--- your game's language is known), map, x, y, mapName, price (copper for one),
--- lot, limited, ext, at, src, faction, dist (yards, same continent) or
--- otherContinent }, nearest first.
function SH.For(itemID, opts)
    itemID = tonumber(itemID)
    local out = {}
    if not itemID then return out end
    local list = getIndex()[itemID]
    if not list then return out end
    local all = shops()
    local mine = playerFaction()
    local cont, px, py = playerPos()
    for _, npc in ipairs(list) do
        local s = all[npc]
        local it = type(s) == "table" and type(s.items) == "table" and s.items[itemID]
        if it and (opts and opts.allFactions or friendly(s, mine)) then
            out[#out + 1] = rowFor(npc, s, itemID, it, cont, px, py)
        end
    end
    table.sort(out, sortRows)
    return out
end

--- The nearest shop known to sell an item (your faction), or nil.
function SH.Nearest(itemID)
    return SH.For(itemID)[1]
end

------------------------------------------------------------------ Items

--- An item's name: what a shop showed, else the game's, else Forever's
--- item list (Core/ItemIndex.lua).
function SH.ItemName(id)
    local b = book()
    local n = b.names[id]
    if type(n) == "string" then return n end
    n = C_Item and call(C_Item.GetItemNameByID, id)
    if type(n) == "string" and n ~= "" and not secret(n) then return n end
    local IX = F.ItemIndex
    if IX and IX.Name then
        local ok, x = pcall(IX.Name, IX, id)
        if ok and type(x) == "string" then return x end
    end
    return nil
end

-- itemID -> { classID, subclassID } (the client's own item data).
local kinds = {}
function SH.ItemKind(id)
    local k = kinds[id]
    if k then return k[1], k[2] end
    local c, s
    if C_Item and C_Item.GetItemInfoInstant then
        local _, _, _, _, _, a, b = call(C_Item.GetItemInfoInstant, id)
        c, s = a, b
    end
    if c == nil then
        local IX = F.ItemIndex
        local info = IX and IX.Info and select(2, pcall(IX.Info, IX, id))
        if type(info) == "table" then c, s = info.classID, info.subclassID end
    end
    if c == nil then return nil end
    kinds[id] = { c, s }
    return c, s
end

local CONSUMABLE, FOOD_DRINK = 0, 5      -- Consumable » Food & Drink
local PROJECTILE, ARROW, BULLET = 6, 2, 3
local TRADEGOODS, MEAT = 7, 8            -- raw meat (pets eat it too)

--- Food or drink (Consumable » Food & Drink).
function SH.IsFoodDrink(id)
    local c, s = SH.ItemKind(id)
    return c == CONSUMABLE and s == FOOD_DRINK
end

--- Could a pet eat it? Food & drink, and raw meat.
function SH.IsFoodish(id)
    local c, s = SH.ItemKind(id)
    return (c == CONSUMABLE and s == FOOD_DRINK) or (c == TRADEGOODS and s == MEAT)
end

--- Food and drink can only be told apart by the item's own spell name,
--- which this client gives in its own language: done in English only
--- (elsewhere one "Food & Drink" category).
function SH.SplitFoodDrink()
    local loc = GetLocale and GetLocale() or "enUS"
    return loc == "enUS" or loc == "enGB"
end

local fdCache = {}
--- "food", "drink" or "both" (Refreshment, unknown) for a food & drink item.
function SH.FoodKind(id)
    local hit = fdCache[id]
    if hit then return hit end
    local name = C_Item and call(C_Item.GetItemSpell, id)
    if type(name) ~= "string" or secret(name) then
        if C_Item and C_Item.RequestLoadItemDataByID then call(C_Item.RequestLoadItemDataByID, id) end
        return "both"
    end
    local l = lower(name)
    local r = (l == "food" and "food") or (l == "drink" and "drink") or "both"
    fdCache[id] = r
    return r
end

------------------------------------------------------------------ Pets

--- A hunter's pet is out.
function SH.HunterPetOut()
    if not call(UnitExists, "pet") then return false end
    if type(HasPetUI) == "function" then
        local ok, has, isHunter = pcall(HasPetUI)
        if ok and has ~= nil then return (has and isHunter) and true or false end
    end
    local _, class = call(UnitClass, "player")
    return class == "HUNTER"
end

function SH.IsHunter()
    local _, class = call(UnitClass, "player")
    return class == "HUNTER"
end

--- What your pet eats now (the game's own words), or nil.
function SH.PetDiet()
    if not (C_PetInfo and C_PetInfo.GetPetFoodTypes) or not SH.HunterPetOut() then return nil end
    local list = call(C_PetInfo.GetPetFoodTypes)
    if type(list) ~= "table" then return nil end
    local out = {}
    for _, t in ipairs(list) do
        if type(t) == "string" and t ~= "" and not secret(t) then out[#out + 1] = t end
    end
    if #out == 0 then return nil end
    table.sort(out)
    return out
end

--- Can your pet eat this item? nil when that can't be asked.
function SH.PetCanEat(id)
    if not (C_PetInfo and C_PetInfo.CanPetEatItem) then return nil end
    local ok, yes = pcall(C_PetInfo.CanPetEatItem, id)
    if not ok or secret(yes) then return nil end
    return yes and true or false
end

--- Your pet's happiness: 1 unhappy, 2 content, 3 happy, and its text.
function SH.PetHappiness()
    if not (C_PetInfo and C_PetInfo.GetPetHappiness) or not SH.HunterPetOut() then return nil end
    local h = call(C_PetInfo.GetPetHappiness)
    if type(h) ~= "number" or secret(h) then return nil end
    local fallback = { "Unhappy", "Content", "Happy" }
    return h, _G["PET_HAPPINESS" .. h] or fallback[h]
end

-- What kind of pet food each item is comes from Forever's own item data
-- (Core/PetFoodData.lua, generated from Item.db2's ItemPetFoodID and
-- ItemPetFood.db2): itemID -> food type (1 Meat, 2 Fish, 3 Cheese, 4
-- Bread, 5 Fungus, 6 Fruit, 7 Raw Meat, 8 Raw Fish). Split on first use.
local foodType
local function foodTypes()
    if foodType then return foodType end
    foodType = {}
    local data = F.PetFoodData
    if type(data) == "table" then
        for t, list in pairs(data) do
            if type(t) == "number" and type(list) == "string" then
                for id in string.gmatch(list, "%d+") do foodType[tonumber(id)] = t end
            end
        end
    end
    return foodType
end

--- The kind of pet food an item is, by the game's own data, or nil.
function SH.FoodType(id) return foodTypes()[tonumber(id) or 0] end

-- The diet buttons' order: Meat, Fish, Bread, Cheese, Fruit, Fungus, then
-- Raw Meat and Raw Fish (only when the book has some).
SH.DIET_ORDER = { 1, 2, 4, 3, 6, 5, 7, 8 }

--- A food type's name: the game's own word for it in your language once a
--- pet has shown it (C_PetInfo.GetPetFoodTypes), else ItemPetFood's
--- English name.
function SH.TypeName(t)
    local n = dietDB().names[t]
    if n then return n end
    local data = F.PetFoodData
    return (data and data.names and data.names[t]) or ("Food type " .. tostring(t))
end

local function has(list, word)
    for _, w in ipairs(list) do if w == word then return true end end
    return false
end

--- The one word a set of candidates comes down to: the data's English
--- name when it's among them (an English game), else the only one left
--- once words other food types already have are taken out.
local function solve(cand, english, taken)
    if english and cand[english] then return english end
    local only, k = nil, 0
    for w in pairs(cand) do
        if not taken[w] then k = k + 1 only = w end
    end
    return k == 1 and only or nil
end

--- A pet ate (`yes`) or wouldn't eat an item, with `diet` its food types
--- in the game's words. Only a yes teaches anything - a pet can turn food
--- down for other reasons, so a no proves nothing:
---   an item in the game's data: its food type's word must be one of the
---     diet's (the intersection over every pet that ate one; a word
---     another type has is out). One word left: that type's name in your
---     language. A pet eating food its diet doesn't have, by the data, is
---     noted (Errors & reports » Info) as a check on the data.
---   an item the data has no type for (the fallback): tagged the same way.
--- True when a name or tag changed.
function SH.Evidence(id, diet, yes)
    if not (id and yes and type(diet) == "table" and #diet > 0) then return false end
    local D = dietDB()
    local t = SH.FoodType(id)
    local e
    if t then
        e = D.ev[t]
        if type(e) ~= "table" then e = {} D.ev[t] = e end
    else
        e = D.items[id]
        if type(e) ~= "table" then e = {} D.items[id] = e end
    end
    if type(e.y) ~= "table" then
        e.y = {}
        for _, w in ipairs(diet) do e.y[w] = true end
    else
        for w in pairs(e.y) do if not has(diet, w) then e.y[w] = nil end end
    end
    if not t then
        local only = solve(e.y, nil, {})
        if only and e.t ~= only then e.t = only return true end
        return false
    end
    local known = D.names[t]
    if known and not has(diet, known) and not D.warned[id] then
        D.warned[id] = true
        note("a pet ate food its diet doesn't have, by the game's data", {
            item = id, type = t, diet = table.concat(diet, "/") })
    end
    if known then return false end
    local taken = {}
    for ot, w in pairs(D.names) do if ot ~= t then taken[w] = true end end
    local data = F.PetFoodData
    local english = data and data.names and data.names[t]
    local only = solve(e.y, english, taken)
    if only then
        D.names[t] = only
        return true
    end
    return false
end

--- An item's diet: { type, name } by the game's data, else the word a pet
--- showed (fallback), else nil.
function SH.DietTag(id)
    local t = SH.FoodType(id)
    if t then return SH.TypeName(t), t end
    local e = dietDB().items[id]
    return type(e) == "table" and e.t or nil
end

--- The diet buttons: { { t, name }, ... } - the six main food types, and
--- Raw Meat / Raw Fish when the book has some.
function SH.DietChips()
    local inBook = {}
    for id in pairs(getIndex()) do
        local t = SH.FoodType(id)
        if t then inBook[t] = true end
    end
    local out = {}
    local data = F.PetFoodData
    for _, t in ipairs(SH.DIET_ORDER) do
        if (t <= 6 or inBook[t]) and data and data.names and data.names[t] then
            out[#out + 1] = { t = t, name = SH.TypeName(t) }
        end
    end
    return out
end

--- Ask your pet about food: the book's and the bags' (or `ids`, a set).
--- Out of combat, with a hunter's pet out. -> names / tags that changed.
function SH.Learn(ids)
    if (InCombatLockdown and InCombatLockdown()) then return 0 end
    local diet = SH.PetDiet()
    if not diet then return 0 end
    if not ids then
        ids = {}
        for id in pairs(getIndex()) do ids[id] = true end
        local C = C_Container
        if C and F.API and F.API.PlayerBags then
            for _, bag in ipairs(F.API.PlayerBags()) do
                for slot = 1, call(C.GetContainerNumSlots, bag) or 0 do
                    local id = call(C.GetContainerItemID, bag, slot)
                    if type(id) == "number" then ids[id] = true end
                end
            end
        end
    end
    local n = 0
    for id in pairs(ids) do
        if SH.IsFoodish(id) and SH.PetCanEat(id) and SH.Evidence(id, diet, true) then n = n + 1 end
    end
    if n > 0 then changed("diet") end
    return n
end

------------------------------------------------------------------ Categories

SH.CATEGORY_NAMES = {
    arrows = "Arrows", bullets = "Bullets", food = "Food", drink = "Drink",
    fooddrink = "Food & Drink", pet = "Pet food",
}

--- What a category is called ("diet:1" -> "Meat", in your game's words
--- once a pet has shown them).
function SH.CategoryName(key)
    if type(key) ~= "string" then return "?" end
    local t = tonumber(key:match("^diet:(%d+)$"))
    if t then return SH.TypeName(t) end
    return SH.CATEGORY_NAMES[key] or key
end

--- Does item `id` belong to category `key`? `pet`: { diet = set of words,
--- out = pet is out } for the "pet" category.
local function inCategory(id, key, pet)
    if key == "arrows" or key == "bullets" then
        local c, s = SH.ItemKind(id)
        return c == PROJECTILE and s == (key == "arrows" and ARROW or BULLET)
    elseif key == "fooddrink" then
        return SH.IsFoodDrink(id)
    elseif key == "food" or key == "drink" then
        if not SH.IsFoodDrink(id) then return false end
        local k = SH.FoodKind(id)
        return k == key or k == "both"
    elseif key == "pet" then
        if not (pet and pet.out) then return false end
        local t = SH.FoodType(id)
        if not t and not SH.IsFoodish(id) then return false end
        -- The game's own answer for your pet first; the data when it can't say.
        local yes = SH.PetCanEat(id)
        if yes ~= nil then return yes end
        local name = SH.DietTag(id)
        return name ~= nil and pet.diet[name] == true
    else
        local want = tonumber(key:match("^diet:(%d+)$"))
        if not want then return false end
        local t = SH.FoodType(id)
        if t then return t == want end
        local name = SH.DietTag(id)
        return name ~= nil and name == SH.TypeName(want)
    end
end

--- The book's items in a category: { itemID, ... }.
function SH.Category(key)
    local out = {}
    local pet
    if key == "pet" then
        local diet = SH.PetDiet()
        pet = { out = diet ~= nil, diet = {} }
        for _, w in ipairs(diet or {}) do pet.diet[w] = true end
    end
    for id in pairs(getIndex()) do
        if inCategory(id, key, pet) then out[#out + 1] = id end
    end
    table.sort(out)
    return out
end

--- Every shop selling an item of a category, nearest first (one row per
--- shop and item, at most `max`).
function SH.ForCategory(key, max)
    local out = {}
    for _, id in ipairs(SH.Category(key)) do
        for _, r in ipairs(SH.For(id)) do out[#out + 1] = r end
    end
    table.sort(out, sortRows)
    max = max or ROWS_MAX
    for i = #out, max + 1, -1 do out[i] = nil end
    return out
end

--- The nearest shop selling food your pet eats: the row, or nil.
function SH.NearestPetFood()
    return SH.ForCategory("pet", 1)[1]
end

------------------------------------------------------------------ Search

local function words(text)
    local out = {}
    for w in string.gmatch(lower(tostring(text or "")), "%S+") do out[#out + 1] = w end
    return out
end
SH.Words = words

--- Do all of `ws` appear in `name` (any order, any case, parts of words)?
function SH.Matches(name, ws)
    if type(name) ~= "string" then return false end
    local l = lower(name)
    for _, w in ipairs(ws) do
        if not string.find(l, w, 1, true) then return false end
    end
    return true
end

--- Items in the book whose name has every typed word: { { id, name,
--- shops }, ... }, names starting with the text first, then A-Z.
function SH.Search(text, max)
    local ws = words(text)
    local out = {}
    if #ws == 0 then return out end
    local mine = playerFaction()
    local all = shops()
    for id, list in pairs(getIndex()) do
        local name = SH.ItemName(id)
        if SH.Matches(name, ws) then
            local n = 0
            for _, npc in ipairs(list) do
                if all[npc] and friendly(all[npc], mine) then n = n + 1 end
            end
            out[#out + 1] = { id = id, name = name, shops = n }
        end
    end
    local first = ws[1]
    table.sort(out, function(a, b)
        local pa = lower(a.name):sub(1, #first) == first
        local pb = lower(b.name):sub(1, #first) == first
        if pa ~= pb then return pa end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    if max then for i = #out, max + 1, -1 do out[i] = nil end end
    return out
end

------------------------------------------------------------------ Pin

--- Blizzard's map pin and tracking arrow on a shop (a SH.For row).
function SH.Pin(r)
    if not (r and r.map and r.x and r.y) then return false end
    if not (C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then
        note("no map pins on this client")
        return false
    end
    if C_Map.CanSetUserWaypointOnMap and not call(C_Map.CanSetUserWaypointOnMap, r.map) then
        F.Print("that map doesn't take pins.")
        return false
    end
    local ok, err = pcall(function()
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(r.map, r.x / 100, r.y / 100))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        end
    end)
    if ok then
        F.Print(format("pin set on %s (%.1f, %.1f).", SH.Where(r), r.x, r.y))
    else
        report("map pin failed: " .. tostring(err))
    end
    return ok
end

------------------------------------------------------------------ Recording

--- The NPC's ID from its GUID; nil when hidden from addons or not a creature.
function SH.NpcID(unit)
    local guid = call(UnitGUID, unit or "npc")
    if type(guid) ~= "string" or secret(guid) then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return tonumber(id)
end

local function clean(s)
    if type(s) ~= "string" or secret(s) then return nil end
    -- (2.9.6: control bytes spelled out - %c / %s can take bytes of a
    -- UTF-8 letter under some C locales.)
    s = s:gsub("[;~|,:=%z\1-\31\127]", " "):gsub(" +", " "):gsub("^ ", ""):gsub(" $", "")
    if s == "" then return nil end
    -- (Cut at 60 bytes, never inside a letter.)
    if #s > 60 then s = s:sub(1, 60):gsub("[\192-\255][\128-\191]*$", "") end
    if s == "" then return nil end
    return s
end
SH.Clean = clean

--- Other costs of merchant item `i` as "i<id>*<n>+c<id>*<n>"; "?" when
--- some can't be read.
local function extCosts(i)
    local V = F.Vendor
    local list = V and V.ExtraCosts and V.ExtraCosts(i) or {}
    local parts = {}
    for _, c in ipairs(list) do
        local link = type(c.link) == "string" and c.link or ""
        local item = tonumber(link:match("item:(%d+)"))
        local cur = tonumber(link:match("currency:(%d+)"))
        local n = tonumber(c.value)
        if item and n then parts[#parts + 1] = "i" .. item .. "*" .. n
        elseif cur and n then parts[#parts + 1] = "c" .. cur .. "*" .. n
        else return "?" end
    end
    if #parts == 0 then return "?" end
    return table.concat(parts, "+")
end

local shareSoon   -- (set below: sharing)

--- The open shop into the book: everything it sells. Nothing for a shop
--- the game hides or one that sells nothing. True when recorded.
function SH.Record()
    local V = F.Vendor
    local n = call(GetMerchantNumItems) or 0
    if type(n) ~= "number" or n <= 0 then return false end
    local npc = SH.NpcID("npc")
    if not npc then return false end
    local items, count = {}, 0
    local b = book()
    for i = 1, n do
        local info = V and V.ItemInfo and V.ItemInfo(i)
        local id = info and tonumber(info.itemID)
        if not id and info and type(info.link) == "string" then id = tonumber(info.link:match("item:(%d+)")) end
        if id and count < MAX_ITEMS then
            local lot = math.max(1, tonumber(info.stackCount) or 1)
            local price = tonumber(info.price) or 0
            local it = { p = price / lot }
            if lot > 1 then it.q = lot end
            if (tonumber(info.numAvailable) or -1) >= 0 then it.lim = true end
            if info.hasExtendedCost then it.x = extCosts(i) end
            -- (copper per one with at most 3 decimals: 200 arrows for 1s.)
            it.p = floor(it.p * 1000 + 0.5) / 1000
            if not items[id] then count = count + 1 end
            items[id] = it
            local nm = clean(info.name)
            if nm then b.names[id] = nm end
        end
    end
    if count == 0 then return false end
    local name = call(UnitName, "npc")
    if secret(name) then name = nil end
    local map, x, y, mapName = SH.Here()
    local all = shops()
    local old = all[npc]
    local mine = playerFaction()
    -- (No name from the game: the old one - a shared one only when it's
    -- in your game's language.)
    local oldName = old and (old.src ~= "shared" or usableName(old.n, old.loc)) and old.n or nil
    local s = { n = clean(name) or oldName or "?", map = map, x = x, y = y, mn = clean(mapName),
        at = now(), src = "me", loc = myLocale(), items = items }
    -- Which faction it serves: what the game says of the NPC; else both
    -- factions have shopped there (neutral); else yours.
    local nf = call(UnitFactionGroup, "npc")
    if secret(nf) then nf = nil end
    if nf == "Alliance" or nf == "Horde" then
        s.f = nf
    else
        s.fa = (old and old.fa) or (mine == "Alliance") or nil
        s.fh = (old and old.fh) or (mine == "Horde") or nil
        if nf == "Neutral" or (s.fa and s.fh) then s.f = nil else s.f = mine end
    end
    all[npc] = s
    changed("visit")
    if shareSoon then shareSoon(npc) end
    return true
end

--- Training's shops (mats only) into the book, once: never over a newer
--- visit here. -> how many came in.
function SH.ImportTraining()
    local b = book()
    if b == scratch or b.imported then return 0 end
    local tdb = _G.ForeverForgeTrainingDB
    if type(tdb) ~= "table" or type(tdb.shops) ~= "table" then return 0 end
    local all, n = b.shops, 0
    for npc, s in pairs(tdb.shops) do
        npc = tonumber(npc)
        if npc and type(s) == "table" and type(s.items) == "table" then
            local cur = all[npc]
            if not cur or (tonumber(cur.at) or 0) < (tonumber(s.at) or 0) then
                local items = {}
                for id, it in pairs(s.items) do
                    id = tonumber(id)
                    if id and type(it) == "table" and tonumber(it.p) then
                        items[id] = { p = tonumber(it.p), lim = it.lim and true or nil }
                    end
                end
                if next(items) then
                    all[npc] = { n = clean(s.n) or "?", map = tonumber(s.map), x = tonumber(s.x), y = tonumber(s.y),
                        mn = clean(s.mn), f = (s.f == "Alliance" or s.f == "Horde") and s.f or nil,
                        at = tonumber(s.at) or 0, src = "me", imp = "training", items = items }
                    n = n + 1
                end
            end
        end
    end
    b.imported = true
    if n > 0 then changed("import") end
    return n
end

------------------------------------------------------------------ Sharing

SH.stats = { sent = 0, got = 0, merged = 0, refused = 0, muted = 0 }
SH.FUTURE_SKEW, SH.MUTE_FOR, SH.BAD_MIN = FUTURE_SKEW, MUTE_FOR, BAD_MIN
local sentAt = {}       -- npc -> GetTime() we last sent it
local sentSig = {}      -- npc -> what we sent (same again: not sent)

local function shareOn() return opt("shops.share", true) and true or false end
SH.ShareOn = shareOn

local function net()
    local N = F.Net
    if N and N.Broadcast and N.Register then return N end
end

local function paused()
    if not shareOn() then return "switched off" end
    if InCombatLockdown and InCombatLockdown() then return "in combat" end
    local N = net()
    if not N then return "no network" end
    local why = N.PausedWhy and N.PausedWhy()
    if why then return why end
    return nil
end
SH.PausedWhy = paused

local function num(v, decimals)
    if v == nil then return "" end
    if decimals then return (format("%." .. decimals .. "f", v):gsub("%.?0+$", "")) end
    return tostring(floor(v + 0.5))
end

--- A shop as messages: { "S;1;npc;at;map;x;y;f;k;n;name;map name;items;locale" }.
--- The game language its names are in (2.9.6) goes last, so older
--- versions read the rest as before. A shared shop's names are kept only
--- in your language (SH.Merge), so it goes out as yours.
function SH.Encode(npc, s)
    if type(s) ~= "table" or type(s.items) ~= "table" then return {} end
    local parts, cur, len = {}, {}, 0
    local ids = {}
    for id in pairs(s.items) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local it = s.items[id]
        local q = tonumber(it.q) or 1
        local e = table.concat({ id, num((tonumber(it.p) or 0) * q), q > 1 and q or "", it.lim and "l" or "",
            type(it.x) == "string" and it.x:gsub("[^%w%*%+%?]", "") or "" }, ":")
        e = e:gsub(":+$", "")
        if len + #e + 1 > MSG_ROOM and #cur > 0 then
            parts[#parts + 1] = cur
            cur, len = {}, 0
        end
        cur[#cur + 1] = e
        len = len + #e + 1
    end
    if #cur > 0 then parts[#parts + 1] = cur end
    local out = {}
    local f = s.f == "Alliance" and "A" or (s.f == "Horde" and "H" or "")
    local loc = (s.src ~= "shared" and type(s.loc) == "string" and s.loc:match("^%l%l%u%u$")) or myLocale()
    local shared = s.src == "shared"
    local name = (s.n ~= "?" and (not shared or usableName(s.n, s.loc)) and clean(s.n)) or ""
    local zone = ((not shared or usableName(s.mn, s.loc)) and clean(s.mn)) or ""
    for k, list in ipairs(parts) do
        out[k] = table.concat({ "S", SH.PROTO, npc, num(s.at), num(s.map), num(s.x, 1), num(s.y, 1), f,
            k, #parts, name, zone, table.concat(list, ","), loc }, ";")
    end
    return out
end

local function sig(s)
    local n, sum = 0, 0
    for id, it in pairs(s.items or {}) do n = n + 1 sum = (sum + id * 7 + (tonumber(it.p) or 0)) % 1e9 end
    return n .. ":" .. sum
end

--- Send one shop to everyone (now). True when it went out.
function SH.Send(npc)
    local s = shops()[npc]
    local N = net()
    if not (s and N) or paused() then return false end
    for _, msg in ipairs(SH.Encode(npc, s)) do N:Broadcast(SH.CHANNEL, msg) end
    sentAt[npc] = GetTime()
    sentSig[npc] = sig(s)
    SH.stats.sent = SH.stats.sent + 1
    return true
end

-- A shop you just opened goes out a few seconds later (after the late
-- re-reads), once per visit.
local pendingSend = {}
local sendQueued = false
shareSoon = function(npc)
    pendingSend[npc] = true
    if sendQueued then return end
    sendQueued = true
    C_Timer.After(4, function()
        sendQueued = false
        local list = pendingSend
        pendingSend = {}
        if paused() or not (net() and net():Ready()) then return end
        for id in pairs(list) do
            local s = shops()[id]
            -- The same list sent lately: not again (a purchase re-reads
            -- the shop; nothing new for anyone).
            if s and (sentSig[id] ~= sig(s) or not sentAt[id] or GetTime() - sentAt[id] > RESEND_GAP) then
                SH.Send(id)
            end
        end
    end)
end

--- "First Surname" without a realm, lower case: who sent a shop.
local function senderKey(s)
    if type(s) ~= "string" or secret(s) then return nil end
    local k = lower((s:gsub("%-.*$", "")))
    if k == "" then return nil end
    return k:sub(1, 60)
end
SH.SenderKey = senderKey

local badBy = {}   -- sender -> refused messages this session

--- Is this sender muted (their shops are ignored)?
function SH.Muted(from)
    local k = senderKey(from)
    local m = k and book().muted
    local u = type(m) == "table" and tonumber(m[k])
    if u and u > now() then return true end
    if u then m[k] = nil end
    return false
end

--- Mute a sender for a week: nothing more of theirs is taken, and the
--- shops they sent are dropped.
function SH.Mute(from, why)
    local k = senderKey(from)
    if not k then return end
    local b = book()
    if type(b.muted) ~= "table" then b.muted = {} end
    b.muted[k] = now() + MUTE_FOR
    SH.stats.muted = SH.stats.muted + 1
    local dropped = 0
    for npc, s in pairs(b.shops) do
        if type(s) == "table" and s.src == "shared" then
            -- (2.9.5) Their word on an item waiting for a second sender
            -- is forgotten; a shop another sender has since sent a newer
            -- visit of stays, theirs now (dropping it would drop that
            -- sender's prices too - and with them the sniper's caps).
            if type(s.pend) == "table" then
                for id, p in pairs(s.pend) do
                    if type(p) ~= "table" or p.by == k then s.pend[id] = nil end
                end
            end
            if s.by == k then
                if s.vby and s.vby ~= k then
                    s.by = s.vby
                else
                    b.shops[npc] = nil
                    dropped = dropped + 1
                end
            end
        end
    end
    note("muted " .. k .. (why and (" (" .. why .. ")") or "") .. ", " .. dropped .. " of their shops dropped")
    if dropped > 0 then changed("shared") end
end

-- A message that failed the checks: counted against its sender.
local function refuse(from, why)
    SH.stats.refused = SH.stats.refused + 1
    local k = senderKey(from)
    if not k then return false end
    badBy[k] = (badBy[k] or 0) + 1
    if badBy[k] >= BAD_MIN then
        badBy[k] = nil
        SH.Mute(k, why)
    end
    return false
end

-- MONEY SAFETY (2.9.5, sageris 11-19): what a newer shared visit may do
-- to a shop known only from shared visits. Before, it replaced the shop
-- whole: one that left an item out took away the sniper's vendor-price
-- cap for it (Auction's Sniper.ShopCap). Now additions and lower prices
-- are taken at once; whatever WEAKENS what's known waits until a second,
-- different sender agrees (or you visit the shop yourself).

--- Does item `new` (nil / false: left out) say less than `old` about a
--- gold price you can always buy at? A higher price for one, newly
--- limited, or newly with other costs.
local function weaker(new, old)
    if not new then return true end
    if type(old) ~= "table" then return false end
    if (tonumber(new.p) or 0) > (tonumber(old.p) or 0) then return true end
    if new.lim and not old.lim then return true end
    if new.x and not old.x then return true end
    return false
end
SH.Weaker = weaker   -- (tests)

local function sameItem(a, b)
    return type(a) == "table" and type(b) == "table" and a.p == b.p and a.q == b.q
        and (a.lim or false) == (b.lim or false) and a.x == b.x
end

--- Of two senders' claims that weaken an item, the less weak (nil: both
--- left it out).
local function lessWeak(a, b)
    if not a then return b or nil end
    if not b then return a end
    if weaker(a, b) then return b end
    return a
end

--- A weakening claim on one item of a shared shop: waits for a second,
--- different sender. -> true when it was applied (they agree).
local function claimWeaker(s, id, it, by)
    if type(s.pend) ~= "table" then s.pend = {} end
    local p = s.pend[id]
    if type(p) == "table" and p.by and by and p.by ~= by then
        s.pend[id] = nil
        s.items[id] = lessWeak(it, p.it)
        return true
    end
    s.pend[id] = { by = by, it = it or false }
    return false
end

--- One visit's items into a shared shop: new ones added, better or equal
--- ones taken, weaker ones waiting (claimWeaker). -> true when it changed.
local function mergeItems(s, items, by)
    local n = 0
    for _ in pairs(s.items) do n = n + 1 end
    local did = false
    for id, it in pairs(items) do
        local old = s.items[id]
        if not old then
            if n < MAX_ITEMS then
                s.items[id] = it
                n = n + 1
                did = true
                if type(s.pend) == "table" then s.pend[id] = nil end
            end
        elseif not weaker(it, old) then
            if type(s.pend) == "table" then s.pend[id] = nil end
            if not sameItem(it, old) then s.items[id] = it did = true end
        elseif claimWeaker(s, id, it, by) then
            did = true
        end
    end
    if type(s.pend) == "table" and next(s.pend) == nil then s.pend = nil end
    return did
end

-- A newer visit's pieces as they arrive (this session only): once every
-- piece is in, what it left out is known. A piece lost on the way: nothing
-- is taken as left out.
local visits = {}   -- npc -> { at, by, n = pieces, got = { [k] = true }, seen = { [itemID] = true } }

local function notePiece(npc, s, k, items)
    local v = visits[npc]
    if not v then return false end
    v.got[k] = true
    for id in pairs(items) do v.seen[id] = true end
    local got = 0
    for _ in pairs(v.got) do got = got + 1 end
    if got < v.n then return false end
    visits[npc] = nil
    local left = {}
    for id in pairs(s.items) do
        if not v.seen[id] then left[#left + 1] = id end
    end
    local did = false
    for _, id in ipairs(left) do
        if claimWeaker(s, id, false, v.by) then did = true end
    end
    if type(s.pend) == "table" and next(s.pend) == nil then s.pend = nil end
    return did
end

--- A shared shop message into the book. -> true when it changed it.
--- MONEY SAFETY (2.9.4): never over a shop you opened yourself.
--- MONEY SAFETY (2.9.5): a newer shared visit of a shared shop only adds
--- or improves; weakening it takes two different senders (mergeItems).
function SH.Merge(payload, from)
    if type(payload) ~= "string" or #payload > 4000 then return false end
    local by = senderKey(from)
    if by and SH.Muted(by) then return false end
    local f = {}
    for x in (payload .. ";"):gmatch("([^;]*);") do f[#f + 1] = x end
    if f[1] ~= "S" or f[2] ~= SH.PROTO or #f < 13 then return refuse(from, "unreadable") end
    local npc, at, map, x, y = tonumber(f[3]), tonumber(f[4]), tonumber(f[5]), tonumber(f[6]), tonumber(f[7])
    local k, nParts = tonumber(f[9]), tonumber(f[10])
    local t = now()
    local ok = npc and npc > 0 and npc < 1e8 and at and at <= t + FUTURE_SKEW and at >= t - MAX_PAST
        and (not map or (map > 0 and map < 1e6)) and (not x or (x >= 0 and x <= 100)) and (not y or (y >= 0 and y <= 100))
        and k and nParts and k >= 1 and k <= nParts and nParts <= 20
    if not ok then return refuse(from, "bad shop") end
    local items, count = {}, 0
    for e in string.gmatch(f[13], "[^,]+") do
        local id, lp, q, flags, ext = e:match("^(%d+):?([%d%.]*):?(%d*):?(%a*):?([%w%*%+%?]*)$")
        id, lp, q = tonumber(id), tonumber(lp), tonumber(q) or 1
        -- A price over 0 (an item for tokens alone has other costs), a real
        -- item ID and a lot size a shop can have.
        if not (id and id > 0 and id < 1e7 and q >= 1 and q <= 1000 and q == floor(q)
            and ((lp and lp > 0 and lp < 1e10) or ((lp == nil or lp == 0) and ext and ext ~= ""))) then
            return refuse(from, "bad price")
        end
        if count >= MAX_ITEMS then break end
        local it = { p = floor((lp or 0) / q * 1000 + 0.5) / 1000 }
        if q > 1 then it.q = q end
        if flags:find("l", 1, true) then it.lim = true end
        if ext ~= "" then it.x = ext end
        items[id] = it
        count = count + 1
    end
    if count == 0 then return false end
    local all = shops()
    local cur = all[npc]
    -- A shop you opened yourself (or took in from Training): never
    -- replaced or changed by anyone else's visit, however new.
    if type(cur) == "table" and cur.src ~= "shared" then return false end
    local curAt = cur and tonumber(cur.at) or -1
    if cur and curAt > at then return false end
    if cur and curAt == at then
        -- Another piece of the same visit, from the same sender: merged.
        local vby = cur.vby or cur.by
        if vby and by and vby ~= by then return false end
        if type(cur.items) ~= "table" then return false end
        local did = mergeItems(cur, items, by)
        local v = visits[npc]
        if v and v.at == at and v.by == by and notePiece(npc, cur, k, items) then did = true end
        if did then SH.stats.merged = SH.stats.merged + 1 changed("shared") end
        return did
    end
    local fac = (f[8] == "A" and "Alliance") or (f[8] == "H" and "Horde") or nil
    -- (2.9.6) Names only in your game's language: the sender's language
    -- comes last (older versions don't say: the script decides). Another
    -- language's names are never kept - the zone comes from the map ID,
    -- the shop's name from your own game (SH.ShopName).
    local sloc = f[14]
    if type(sloc) ~= "string" or not sloc:match("^%l%l%u%u$") then sloc = nil end
    local sn, smn = clean(f[11]), clean(f[12])
    if not usableName(sn, sloc) then sn = nil end
    if not usableName(smn, sloc) then smn = nil end
    if cur then
        -- A newer visit of a shop known only from shared visits (2.9.5):
        -- merged, never replacing it whole.
        if type(cur.items) ~= "table" then cur.items = {} end
        mergeItems(cur, items, by)
        cur.at, cur.vby = at, by
        cur.n = sn or (usableName(cur.n, cur.loc) and cur.n) or "?"
        cur.mn = smn or (usableName(cur.mn, cur.loc) and cur.mn) or nil
        if map then cur.map, cur.x, cur.y = map, x, y end
        if fac then cur.f = fac end
        visits[npc] = { at = at, by = by, n = nParts, got = {}, seen = {} }
        notePiece(npc, cur, k, items)
        SH.stats.merged = SH.stats.merged + 1
        changed("shared")
        return true
    end
    all[npc] = { n = sn or "?", map = map, x = x, y = y, mn = smn,
        f = fac, at = at, src = "shared", by = by, items = items }
    SH.stats.merged = SH.stats.merged + 1
    changed("shared")
    return true
end

--- What arrives on our channel.
function SH.OnShare(payload, origin)
    if not shareOn() or type(payload) ~= "string" or secret(payload) then return end
    SH.stats.got = SH.stats.got + 1
    local kind = payload:sub(1, 1)
    if kind == "S" then SH.Merge(payload, origin) end
end

-- The trickle: one shop every few minutes - yours first (the least
-- recently sent), then shared ones from the last two months.
function SH.Trickle()
    local N = net()
    if paused() or not (N and N:Ready()) then return false end
    local t, cut = GetTime(), now() - SHARE_MAX_AGE
    local best, bestKey
    for npc, s in pairs(shops()) do
        if type(s) == "table" and not (sentAt[npc] and t - sentAt[npc] < RESEND_GAP)
            and (s.src ~= "shared" or (tonumber(s.at) or 0) > cut) then
            local key = (s.src ~= "shared" and 0 or 1e12) + (sentAt[npc] or 0) * 1000 + (npc % 997)
            if not best or key < bestKey then best, bestKey = npc, key end
        end
    end
    if best then return SH.Send(best) end
    return false
end

do
    local N = net()
    if N then N:Register(SH.CHANNEL, function(payload, origin) SH.OnShare(payload, origin) end) end
end

------------------------------------------------------------------ Tooltip

local function money(c)
    c = floor((tonumber(c) or 0) + 0.5)
    if GetCoinTextureString then
        local ok, s = pcall(GetCoinTextureString, c)
        if ok and type(s) == "string" then return s end
    end
    local V = F.Vendor
    if V and V.MoneyPlain then return V.MoneyPlain(c) end
    return c .. "c"
end
SH.Money = money

--- A row's price as text: "5c", "1s for 200", "+ 3 tokens".
function SH.PriceText(r, plain)
    local m = plain and (F.Vendor and F.Vendor.MoneyPlain or tostring) or money
    local p = tonumber(r.price) or 0
    local out
    if r.lot and r.lot > 1 then
        out = m(floor(p * r.lot + 0.5)) .. " for " .. r.lot
    elseif p > 0 or not r.ext then
        out = m(p)
    end
    if r.ext then out = (out and (out .. " + ") or "") .. "other costs" end
    return out or "?"
end

--- The tooltip's line for an item: "Sold by <shop>, <zone> (<price>)" or
--- "Sold by 3 shops - nearest <shop>, <zone> (<price>)". nil when none.
function SH.TooltipLine(id)
    local rows = SH.For(id)
    local r = rows[1]
    if not r then return nil end
    local where = SH.Where(r)
    local price = SH.PriceText(r)
    if #rows == 1 then
        return "|cffffd100Sold by|r " .. where .. " (" .. price .. ")"
    end
    return format("|cffffd100Sold by|r %d shops - %s %s (%s)", #rows, r.dist and "nearest" or "e.g.", where, price)
end

local function tooltipLineOn() return opt("itemtip.shopLine", true) and true or false end

-- With the item tooltip builder off, the line goes at the bottom (the
-- builder draws it as its own row, "Where to buy").
local tipHooked = false
local function hookTooltip()
    if tipHooked then return end
    local P = TooltipDataProcessor
    local T = Enum and Enum.TooltipDataType
    if not (P and P.AddTooltipPostCall and T and T.Item) then return end
    tipHooked = true
    P.AddTooltipPostCall(T.Item, function(tip, data)
        if not tooltipLineOn() then return end
        local IT = F.ItemTooltip
        if IT and IT.Enabled and IT.Enabled() then return end
        if tip.isShopping or (tip ~= _G.GameTooltip and tip ~= _G.ItemRefTooltip) then return end
        local id = type(data) == "table" and data.id
        if type(id) ~= "number" or secret(id) then return end
        local ok, line = pcall(SH.TooltipLine, id)
        if ok and line then
            tip:AddLine(line, 1, 1, 1, true)
            if tip.Show then tip:Show() end
        elseif not ok and not SH.tipErrored then
            SH.tipErrored = true
            if F.Errors and F.Errors.Caught then F.Errors.Caught("where to buy tooltip", line) end
        end
    end)
end

------------------------------------------------------------------ Events

local merchantOpen = false
local updateQueued = false
local lastLearn = -LEARN_GAP
local learnQueued = false

local function record()
    if not merchantOpen then return end
    local ok, err = pcall(SH.Record)
    if not ok then report("recording a shop: " .. tostring(err)) end
end

local function learnSoon(delay)
    if learnQueued or not SH.IsHunter() then return end
    learnQueued = true
    C_Timer.After(delay or 2, function()
        learnQueued = false
        lastLearn = GetTime()
        local ok, err = pcall(SH.Learn)
        if not ok then report("learning pet food: " .. tostring(err)) end
    end)
end
SH.LearnSoon = learnSoon

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED", "PLAYER_LOGIN", "UNIT_PET",
    "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "MERCHANT_SHOW" then
        merchantOpen = true
        -- A shop's items can arrive a moment late: read again after.
        record()
        C_Timer.After(0.5, record)
        C_Timer.After(2, function()
            record()
            if SH.HunterPetOut() then learnSoon(0.5) end
        end)
    elseif event == "MERCHANT_UPDATE" then
        if not merchantOpen or updateQueued then return end
        updateQueued = true
        C_Timer.After(1, function()
            updateQueued = false
            record()
        end)
    elseif event == "MERCHANT_CLOSED" then
        merchantOpen = false
    elseif event == "PLAYER_LOGIN" then
        hookTooltip()
        C_Timer.After(5, function()
            local ok, err = pcall(SH.ImportTraining)
            if not ok then report("taking in Training's shops: " .. tostring(err)) end
            ok, err = pcall(SH.CleanForeign)
            if not ok then report("clearing other languages' shop names: " .. tostring(err)) end
        end)
        learnSoon(12)
    elseif event == "UNIT_PET" then
        if arg1 == "player" then learnSoon(2) end
    elseif event == "BAG_UPDATE_DELAYED" then
        if SH.HunterPetOut() and GetTime() - lastLearn > LEARN_GAP then learnSoon(3) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if SH.HunterPetOut() and GetTime() - lastLearn > LEARN_GAP then learnSoon(3) end
    end
end)

if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(TRICKLE_EVERY, function()
        local ok, err = pcall(SH.Trickle)
        if not ok then report("sharing shops: " .. tostring(err)) end
    end)
end

------------------------------------------------------------------ Status

--- /forge shops status: lines for chat.
function SH.StatusLines()
    local n, mine = SH.Count()
    local s = SH.stats
    local why = paused()
    local names = 0
    for _ in pairs(dietDB().names) do names = names + 1 end
    return {
        format("where to buy: %d shops known (%d from you); %d pet food types named by your pets.", n, mine, names),
        format("sharing %s: sent %d shops; heard %d messages, took %d, refused %d; %d senders muted.",
            why and ("paused - " .. why) or "on", s.sent, s.got, s.merged, s.refused, s.muted or 0),
    }
end
