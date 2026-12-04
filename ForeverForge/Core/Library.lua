--[[---------------------------------------------------------------------------
    ForeverForge - Core/Library.lua

    Library books (core 2.9.0, Walord 11-16): WoW Forever's collectible books.
    Each book is picked up from an object in the world and handed to a
    librarian - Garion Wendell (Stormwind, Wizard's Sanctum) or Owen Thadd
    (Undercity, Magic Quarter) - one quest per book, named after it. Every
    book turned in counts toward the reward quests: a neck at 10 books, a
    ring at 20, a bow / shield / off-hand at 25 and more at 35.

    How it's told what you have, per character:
      turned in   C_QuestLog.IsQuestFlaggedCompleted(the book's quest)
      found       C_Item.GetItemCount(the book, with the bank) > 0
      missing     neither

    Where the facts come from:
      - Book items (IDs and names): Forever's own client data, ItemSparse
        (build 1.60.1, D:/AddonVersions/Data/forever_itemsparse.csv): every
        book's text ends "...addition to any library's collection".
      - The quest for each book, the reward quests and where each book is:
        Warcraft Tavern's "Library Books Guide: Locations, Quests & Rewards"
        (warcrafttavern.com/forever/guides/library-books, Nov 2026; IDs from
        forever.warcraftdb.com), checked against Forever's own QuestV2 data
        (D:/AddonVersions/Data/quest/questv2.csv): all 38 book quests and
        the 4 reward quests are in it. Wowhead's Forever quest 79092 is
        "Archmage Theocritus' Research Journal" and asks for item 203755.
      - Spot notes also from Method.gg's "WoW Forever: All Library Books
        Locations and Rewards" (Nov 2026). Coordinates are the guides'.
      - Reward items: Forever's ItemSparse (names and IDs).
    Left out: two more books in Forever's item data, RwlRwlRwlRwl! (215822)
    and The Liminal and the Arcane (220347): no quest for either, and
    Wowhead marks both "may not be in WoW: Forever".

    Map IDs are the game's zone maps (Stormwind 1453, Teldrassil 1438 - the
    ones ForeverForge Training's trainers were recorded on).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge

local LB = {}
F.Library = LB

local EK, KAL = "Eastern Kingdoms", "Kalimdor"

-- item, quest, name (Forever's ItemSparse), zone, map, x, y, spot, levels,
-- side = whose land it's in (the other faction's guards are about), alt =
-- a second copy (either counts, only one can be taken).
LB.BOOKS = {
    { item = 203755, quest = 79092, name = "Archmage Theocritus' Research Journal", continent = EK, zone = "Elwynn Forest", map = 1429, x = 65.4, y = 70.1, levels = "1-10", side = "Alliance",
      spot = "Tower of Azora, on a table on the top floor" },
    { item = 203754, quest = 79091, name = "Archmage Antonidas: The Unabridged Autobiography", continent = EK, zone = "Ironforge", map = 1455, x = 76.1, y = 10.2, side = "Alliance",
      spot = "Hall of Explorers, on the big table" },
    { item = 208185, quest = 79095, name = "The Apothecary's Metaphysical Primer", continent = EK, zone = "Tirisfal Glades", map = 1420, x = 59.5, y = 52.3, levels = "1-10", side = "Horde",
      spot = "Brill, on a shelf in the alchemy shop" },
    { item = 210177, quest = 79096, name = "Ataeric: On Arcane Curiosities", continent = EK, zone = "Silverpine Forest", map = 1421, x = 43.4, y = 41.2, levels = "10-20", side = "Horde",
      spot = "The Sepulcher" },
    { item = 209844, quest = 78127, name = "The Dalaran Digest, Vol. 23", continent = EK, zone = "Silverpine Forest", map = 1421, x = 63.5, y = 63.1, side = "Horde",
      spot = "Ambermill, on a shelf in the main hall of the big building" },
    { item = 208860, quest = 79093, name = "Rumi of Gnomeregan: The Collected Works", continent = EK, zone = "Loch Modan", map = 1432, x = 35.6, y = 48.9, levels = "10-20", side = "Alliance",
      spot = "Thelsamar, upstairs in the Stoutlager Inn",
      alt = { zone = "Westfall", map = 1436, x = 52.7, y = 53.7, spot = "Sentinel Hill, in the inn" } },
    { item = 209850, quest = 78148, name = "Runes of the Sorcerer-Kings", continent = EK, zone = "Loch Modan", map = 1432, x = 77.5, y = 14.1, side = "Alliance",
      spot = "Mo'grosh Stronghold, the ogre cave - the left path" },
    { item = 209845, quest = 78142, name = "Bewitchments and Glamours", continent = EK, zone = "Westfall", map = 1436, x = 45.4, y = 70.4, levels = "10-20", side = "Alliance",
      spot = "Moonbrook, the first house on the east side" },
    { item = 209849, quest = 78147, name = "Crimes Against Anatomy", continent = EK, zone = "Duskwood", map = 1431, x = 6.7, y = 28.5, levels = "18-30",
      spot = "Raven Hill Cemetery crypt, a bench at the foot of the stairs from the west entrance" },
    { item = 209848, quest = 78146, name = "Goaz Scrolls", continent = EK, zone = "Wetlands", map = 1437, x = 33.6, y = 47.9, levels = "20-30",
      spot = "Whelgar's Excavation Site, the lower level" },
    { item = 215815, quest = 79948, name = "Defensive Magics 101", continent = EK, zone = "Alterac Mountains", map = 1416, x = 48.5, y = 57.6, levels = "30-40",
      spot = "Ruins of Alterac, the ogre tower at the crossroads (a level 40 ogre guards it)" },
    { item = 215816, quest = 79949, name = "A Web of Lies: Debunking Myths and Legends", continent = EK, zone = "Arathi Highlands", map = 1417, x = 73.0, y = 65.0, levels = "30-40",
      spot = "Witherbark Village, a hut on the east side" },
    { item = 213165, quest = 79535, name = "Basilisks: Should Petrification be Feared?", continent = EK, zone = "Stranglethorn Vale", map = 1434, x = 41.5, y = 50.8, levels = "30-45",
      spot = "Mistvale Valley, the big table outside the basilisk cave" },
    { item = 215820, quest = 79951, name = "Mummies: A Guide to the Unsavory Undead", continent = EK, zone = "Badlands", map = 1418, x = 57.0, y = 39.0, levels = "35-45",
      spot = "A crypt past the camp with two dwarves" },
    { item = 215824, quest = 79953, name = "A Luddite's Guide to Caring for Your Demonic Pet", continent = EK, zone = "Swamp of Sorrows", map = 1435, x = 61.0, y = 22.0, levels = "35-45",
      spot = "Fallow Sanctuary" },
    { item = 220345, quest = 81947, name = "Sanguine Sorcery", continent = EK, zone = "Swamp of Sorrows", map = 1435, x = 70.0, y = 51.0,
      spot = "Temple of Atal'Hakkar, the top level, at the back" },
    { item = 220350, quest = 81954, name = "Venomous Journeys", continent = EK, zone = "The Hinterlands", map = 1425, x = 36.0, y = 72.7, levels = "40-50",
      spot = "Shadra'Alor, the first pyramid on the left, on the half-circle wall" },
    { item = 220352, quest = 81955, name = "A Mind of Metal", continent = EK, zone = "Searing Gorge", map = 1427, x = 37.0, y = 49.0, levels = "43-50",
      spot = "The Cauldron, a tent beside a Dark Iron dwarf" },
    { item = 220353, quest = 81956, name = "Conjurer's Codex", continent = EK, zone = "Blasted Lands", map = 1419, x = 55.3, y = 32.2, levels = "47-55",
      spot = "In the rubble by the middle road" },
    { item = 220349, quest = 81953, name = "Stonewrought Design", continent = EK, zone = "Burning Steppes", map = 1428, x = 31.0, y = 30.0, levels = "50-58",
      spot = "Blackrock Mountain: the tomb near the meeting stone, by Franclorn Forgewright" },
    { item = 228133, quest = 84396, name = "Magma or Lava?", continent = EK, zone = "Burning Steppes", map = 1428, x = 31.0, y = 30.0, levels = "50-58",
      spot = "Blackrock Mountain: past Lothos Riftwaker, near the Blackrock Depths entrance" },
    { item = 228141, quest = 84402, name = "Necromancy 101", continent = EK, zone = "Western Plaguelands", map = 1422, x = 69.4, y = 72.5, levels = "50-60",
      spot = "Caer Darrow: upstairs in Scholomance, on a table" },
    { item = 228132, quest = 84395, name = "Undead Potatoes", continent = EK, zone = "Western Plaguelands", map = 1422, x = 38.0, y = 54.0, levels = "50-60",
      spot = "Felstone Field, upstairs in the house beside the barn" },
    { item = 228135, quest = 84398, name = "A Study of the Light", continent = EK, zone = "Eastern Plaguelands", map = 1423, x = 72.0, y = 48.0, levels = "53-60",
      spot = "Inside Light's Hope Chapel" },
    { item = 228140, quest = 84401, name = "Scourge: Undead Menace or Misunderstood?", continent = EK, zone = "Eastern Plaguelands", map = 1423, x = 26.5, y = 14.5, levels = "53-60",
      spot = "By the bridge in front of Stratholme, on the zone side" },
    { item = 228138, quest = 84400, name = "The Knight and the Lady", continent = EK, zone = "Eastern Plaguelands", map = 1423, x = 47.3, y = 42.3, levels = "53-60",
      spot = "Blackwood Lake, the burnt-down house by the lake" },
    { item = 207972, quest = 79094, name = "The Lessons of Ta'zo", continent = KAL, zone = "Orgrimmar", map = 1454, x = 38.5, y = 78.2, side = "Horde",
      spot = "Valley of Spirits, the big tablet at Darkbriar Lodge" },
    { item = 209843, quest = 78124, name = "Nar'thalas Almanac, Vol. 74", continent = KAL, zone = "Darkshore", map = 1439, x = 59.6, y = 22.2, levels = "10-20", side = "Alliance",
      spot = "Ruins of Mathystra, on the stairs above the flooded bottom floor" },
    { item = 209847, quest = 78145, name = "Arcanic Systems Manual", continent = KAL, zone = "The Barrens", map = 1413, x = 56.3, y = 8.8, levels = "10-25", side = "Horde",
      spot = "The Sludge Fen, the control room at the top of the oil rig" },
    { item = 208800, quest = 79097, name = "Baxtan: On Destructive Magics", continent = KAL, zone = "The Barrens", map = 1413, x = 62.7, y = 36.3, side = "Horde",
      spot = "Ratchet, the engineering building - the table behind the flight master" },
    { item = 209846, quest = 78143, name = "Secrets of the Dreamers", continent = KAL, zone = "The Barrens", map = 1413, x = 46.0, y = 36.4, side = "Horde",
      spot = "Cavern of Mists (outside Wailing Caverns), the last room" },
    { item = 209851, quest = 78149, name = "Fury of the Land", continent = KAL, zone = "Stonetalon Mountains", map = 1442, x = 74.4, y = 85.7, levels = "15-27",
      spot = "Grimtotem Post, a barrel in the tent by the big totem" },
    { item = 215683, quest = 79947, name = "Geomancy: The Stone-Cold Truth", continent = KAL, zone = "Thousand Needles", map = 1441, x = 34.0, y = 40.0, levels = "25-35",
      spot = "Darkcloud Pinnacle, the biggest hut at the top" },
    { item = 215817, quest = 79950, name = "Demons and You", continent = KAL, zone = "Desolace", map = 1443, x = 55.0, y = 28.0, levels = "30-40",
      spot = "Thunder Axe Fortress, the big building in the inner ring" },
    { item = 220346, quest = 81949, name = "Legends of the Tidesages", continent = KAL, zone = "Tanaris", map = 1446, x = 72.7, y = 47.8, levels = "40-50",
      spot = "Lost Rigger Cove, a bookshelf among the three buildings" },
    { item = 220348, quest = 81952, name = "Everyday Etiquette", continent = KAL, zone = "Azshara", map = 1447, x = 20.0, y = 61.0, levels = "48-55",
      spot = "Near the Heldarr camp, north of the flight path" },
    { item = 228134, quest = 84397, name = "Northern Kalimdor - A Comprehensive Guide", continent = KAL, zone = "Felwood", map = 1448, x = 65.2, y = 3.2, levels = "48-55",
      spot = "Timbermaw Hold tunnel, halfway, left of the bridge" },
    { item = 228136, quest = 84399, name = "Ka-Boom!", continent = KAL, zone = "Winterspring", map = 1452, x = 61.0, y = 38.0, levels = "55-60",
      spot = "Everlook, the alchemy shop" },
}

-- The reward quests: how many books, and the rewards to pick from.
LB.TIERS = {
    { quest = 78150, books = 10, name = "Friend of the Library", what = "neck",
      rewards = { { 277203, "Scholarly Pendant" }, { 277204, "Erudite's Amulet" } } },
    { quest = 79536, books = 20, name = "Greater Friend of the Library", what = "ring",
      rewards = { { 281634, "Field Researcher's Loop" }, { 281635, "Philanthropist's Ring" } } },
    { quest = 82208, books = 25, name = "Greater Friend of the Library", what = "bow, shield or off-hand",
      rewards = { { 277254, "Truthseeker's Bow" }, { 277258, "Crest of Elucidation" }, { 277260, "Researcher's Night Light" } } },
    { quest = 84394, books = 35, name = "Greater Friend of the Library", what = "shield or neck",
      rewards = { { 281637, "Antique Bulwark" }, { 277202, "Artifact Seeker's Pendant" }, { 281636, "Museum Keeper's Chain" } } },
}

-- Where to hand them in, per faction.
LB.LIBRARIANS = {
    Alliance = { name = "Garion Wendell", zone = "Stormwind City", map = 1453, x = 49.0, y = 86.0,
                 spot = "Mage Quarter, the top of the Wizard's Sanctum tower" },
    Horde = { name = "Owen Thadd", zone = "Undercity", map = 1458, x = 74.0, y = 33.0,
              spot = "The Magic Quarter" },
}

local BY_ITEM = {}
for i, b in ipairs(LB.BOOKS) do b.index = i BY_ITEM[b.item] = b end

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

--- The book for an item ID, or nil.
function LB.Book(itemID) return BY_ITEM[tonumber(itemID) or 0] end

--- A quest done on this character?
local function questDone(id)
    local Q = C_QuestLog
    local fn = Q and Q.IsQuestFlaggedCompleted or _G.IsQuestFlaggedCompleted
    return call(fn, id) and true or false
end
LB.QuestDone = questDone

local function itemCount(id)
    local fn = (C_Item and C_Item.GetItemCount) or _G.GetItemCount
    return tonumber(call(fn, id, true)) or 0
end

--- "done" (turned in), "have" (in your bags or bank) or "missing".
function LB.State(b)
    if type(b) == "number" then b = BY_ITEM[b] end
    if not b then return nil end
    if questDone(b.quest) then return "done" end
    if itemCount(b.item) > 0 then return "have" end
    return "missing"
end

--- The book's name: the game's own (your language) once it knows it.
function LB.Name(b)
    local fn = C_Item and C_Item.GetItemNameByID
    local n = fn and call(fn, b.item)
    if type(n) == "string" and n ~= "" then return n end
    return b.name
end

--- Counts: turned in, in your bags, still to find, total.
function LB.Counts()
    local done, have, missing = 0, 0, 0
    for _, b in ipairs(LB.BOOKS) do
        local s = LB.State(b)
        if s == "done" then done = done + 1
        elseif s == "have" then have = have + 1
        else missing = missing + 1 end
    end
    return done, have, missing, #LB.BOOKS
end

--- Each reward quest with where you are on it: { tier, done (quest
--- turned in), ready (enough books) }.
function LB.TierStates()
    local turned = LB.Counts()
    local out = {}
    for _, t in ipairs(LB.TIERS) do
        out[#out + 1] = { tier = t, done = questDone(t.quest), ready = turned >= t.books }
    end
    return out
end

--- The next reward quest not yet turned in (nil: all done).
function LB.NextTier()
    for _, s in ipairs(LB.TierStates()) do
        if not s.done then return s end
    end
    return nil
end

--- Your faction's librarian.
function LB.Librarian()
    local faction = call(UnitFactionGroup, "player")
    return LB.LIBRARIANS[faction or ""] or nil
end

--- The books in list order: `filter` "all", "missing" (not turned in) or
--- "done"; each { book, state }. Ordered as LB.BOOKS (continent, then level).
function LB.List(filter)
    local out = {}
    for _, b in ipairs(LB.BOOKS) do
        local s = LB.State(b)
        if filter == "done" and s == "done" or filter == "missing" and s ~= "done" or filter ~= "done" and filter ~= "missing" then
            out[#out + 1] = { book = b, state = s }
        end
    end
    return out
end

--- Blizzard's map pin and tracking arrow on a book (or `alt` copy) or the
--- librarian.
function LB.Pin(where, name)
    if not (where and where.map and where.x and where.y) then return false end
    local S = F.Shops
    if S and S.Pin then
        return S.Pin({ map = where.map, x = where.x, y = where.y, name = name, mapName = where.zone })
    end
    return false
end
