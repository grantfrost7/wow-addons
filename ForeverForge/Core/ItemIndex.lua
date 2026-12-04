--[[---------------------------------------------------------------------------
    ForeverForge - Core/ItemIndex.lua   (GENERATED - do not edit by hand)

    Every item in WoW Forever (build 1.60.1.70790: 17542 items), so any item can be
    found by name - not only the ones the game has cached this session.
    Read from Forever's own item tables by
    D:/AddonVersions/Data/make_item_index.py - redo it on launch day and
    after every Forever patch. Test, placeholder and deprecated items are
    left out (1739 of them).

    Nothing is worked out at login: the data is two long strings, split
    the first time something asks.

        F.ItemIndex:Search(text, max) -> { {id, name, quality}, ... }
            Names that start with the text first, then names with a word
            that starts with it, then names that have it anywhere; A-Z in
            each group. Case doesn't matter. An item number (or a pasted
            item link) finds that item.
        F.ItemIndex:Info(id) -> { id, name, quality, reqLevel, itemLevel,
            classID, subclassID, invType, bonding, classMask, skill,
            skillRank, stack, lockSkill, teaches } or nil
            bonding: 0 none, 1 on pickup, 2 on equip, 3 on use, 4 quest.
            classMask: nil = every class, else the game's class bits.
            skill / skillRank: the profession and rank it needs, or nil.
            lockSkill: the Lockpicking a lockbox needs, or nil.
            teaches: the spell a recipe item teaches, or nil.
        F.ItemIndex:Each(classID, fn) -> calls fn(info) for every item
            (only that item class when classID is given); fn returning
            true stops. On demand only: it reads every line.
        F.ItemIndex:Teaching(spellID) -> the recipe items that teach it
        F.ItemIndex:NameToID(name) -> id or nil   (exact name, any case)
        F.ItemIndex:Name(id) / :Quality(id)
        F.ItemIndex:Count() -> how many items it knows
        F.ItemIndex:Has(id), :Loaded() (split yet?), .parses (times split)

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local IX = {}
F.ItemIndex = IX

-- The data (set at the bottom of the file, split on first use).
local NAMES, FIELDS

local find, sub, lower, byte = string.find, string.sub, string.lower, string.byte
local tonumber, floor = tonumber, math.floor

-- Filled by load(), once.
local loaded = false
local LOWER                -- NAMES in lower case (same positions)
local starts = {}          -- [index] = where the name starts in NAMES
local ids = {}             -- [index] = item id
local fieldAt = {}         -- [index] = where its line starts in FIELDS
local byID = {}            -- [id] = index
local byName               -- [lower name] = index of the first item so named (built on first NameToID)
local count = 0

--- How many times the data has been split (the tests check it is once).
IX.parses = 0

local function load()
    if loaded then return end
    loaded = true
    IX.parses = IX.parses + 1
    if not (NAMES and FIELDS) then return end
    local n = 0
    for s in NAMES:gmatch("\n()[^\n]") do
        n = n + 1
        starts[n] = s
    end
    local k = 0
    for at, id in FIELDS:gmatch("()(%d+)[^\n]*\n") do
        k = k + 1
        id = tonumber(id)
        ids[k] = id
        fieldAt[k] = at
        if not byID[id] then byID[id] = k end
    end
    count = n < k and n or k
    -- One past the last name: its end is found the same way as the others.
    starts[count + 1] = #NAMES + 1
    LOWER = lower(NAMES)
end

local function nameOf(i)
    return sub(NAMES, starts[i], starts[i + 1] - 2)
end

-- The fields of item `i`, as numbers (0 where empty).
local function fieldsOf(i)
    local line = FIELDS:match("^([^\n]*)", fieldAt[i])
    local out, n = {}, 0
    for v in (line .. ","):gmatch("([^,]*),") do
        n = n + 1
        out[n] = tonumber(v) or 0
    end
    return out
end

local function qualityOf(i)
    local q = FIELDS:match("^%d+,(%d*)", fieldAt[i])
    return tonumber(q) or 0
end

-- The index of the name that holds position `pos` of NAMES (binary search).
local function indexAt(pos)
    local lo, hi = 1, count
    while lo < hi do
        local mid = floor((lo + hi + 1) / 2)
        if starts[mid] <= pos then lo = mid else hi = mid - 1 end
    end
    return lo
end

-- Characters a word can start after ("Heavy Leather Ball", "Swift-
-- feather", "(Old) Map", "Recipe: Fire Oil").
local WORD_BREAK = { [32] = true, [45] = true, [40] = true, [91] = true, [58] = true, [47] = true, [34] = true }

local function result(i)
    return { id = ids[i], name = nameOf(i), quality = qualityOf(i) }
end

--- An item id from what was typed: a number, "item:123" or a link.
local function idFromText(text)
    local id = text:match("|Hitem:(%d+)") or text:match("^%s*item:(%d+)") or text:match("^%s*#?(%d+)%s*$")
    return tonumber(id)
end

--- Find items by name. Returns up to `max` (default 10) results:
--- { id, name, quality }, best first (see the header).
function IX:Search(text, max)
    max = max or 10
    local out = {}
    if type(text) ~= "string" or max < 1 then return out end
    load()
    local seen = {}
    local id = idFromText(text)
    if id then
        local i = byID[id]
        if i then
            out[1] = result(i)
            seen[i] = true
        elseif C_Item and C_Item.GetItemInfo then
            -- One the index doesn't have (a newer patch): the game may know it.
            local ok, name, _, q = pcall(C_Item.GetItemInfo, id)
            if ok and name then out[1] = { id = id, name = name, quality = q or 1 } end
        end
        if text:find("|H") then return out end
    end
    -- "[Linen Cloth]" as chat writes it, and runs of spaces.
    local q = lower(text):gsub("^%s*%[", ""):gsub("%]%s*$", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if q == "" or not LOWER then return out end
    local qlen = #q

    -- One pass over every name: each place the text turns up is a name
    -- that starts with it, a word that starts with it, or neither.
    local tier1, tier2, tier3 = {}, {}, {}
    local best = {}           -- [index] = its best tier so far
    local pos = 1
    while true do
        local p = find(LOWER, q, pos, true)
        if not p then break end
        local i = indexAt(p)
        local e = starts[i + 1] - 2              -- the name's last character
        if p + qlen - 1 > e then
            -- Ran into the next name: look again from there.
            pos = starts[i + 1]
        else
            local prev = byte(LOWER, p - 1)
            local tier = (p == starts[i]) and 1 or (WORD_BREAK[prev] and 2 or 3)
            local had = best[i]
            if not had or tier < had then
                best[i] = tier
                if tier == 1 then
                    tier1[#tier1 + 1] = i
                    -- A-Z order: the first `max` names that start with it are the answer.
                    if #tier1 >= max then break end
                end
            end
            -- Nothing later in this name can beat a word start.
            if tier <= 2 then pos = starts[i + 1] else pos = p + 1 end
        end
    end
    for i, t in pairs(best) do
        if t == 2 then tier2[#tier2 + 1] = i elseif t == 3 then tier3[#tier3 + 1] = i end
    end
    table.sort(tier2)
    table.sort(tier3)
    for _, list in ipairs({ tier1, tier2, tier3 }) do
        for _, i in ipairs(list) do
            if #out >= max then return out end
            if not seen[i] then
                seen[i] = true
                out[#out + 1] = result(i)
            end
        end
    end
    return out
end

--- Everything the index knows about an item, or nil.
function IX:Info(id)
    id = tonumber(id)
    if not id then return nil end
    load()
    local i = byID[id]
    if not i then return nil end
    local f = fieldsOf(i)
    local mask = f[9] or 0
    return {
        id = id, name = nameOf(i), quality = f[2] or 0,
        reqLevel = f[3] or 0, itemLevel = f[4] or 0,
        classID = f[5] or 0, subclassID = f[6] or 0, invType = f[7] or 0,
        bonding = f[8] or 0,
        classMask = mask ~= 0 and mask or nil,
        skill = (f[10] or 0) ~= 0 and f[10] or nil,
        skillRank = (f[10] or 0) ~= 0 and (f[11] or 0) or nil,
        stack = (f[12] or 0) > 0 and f[12] or 1,
        lockSkill = (f[13] or 0) > 0 and f[13] or nil,
        teaches = (f[14] or 0) > 0 and f[14] or nil,
    }
end

--- fn(info) for every item (IX:Info's table), only class `classID` when
--- given. fn returning true stops it. Reads every line: on demand only.
function IX:Each(classID, fn)
    if type(fn) ~= "function" then return end
    load()
    local want = tonumber(classID)
    for i = 1, count do
        local c = want and tonumber(FIELDS:match("^%d+,%d*,%d*,%d*,(%d*)", fieldAt[i]) or "") or nil
        if not want or (c or 0) == want then
            if fn(self:Info(ids[i])) then return end
        end
    end
end

local bySpell             -- [spellID] = { itemID, ... } (built on first Teaching)

--- The recipe items that teach a spell: { itemID, ... } (empty: none).
function IX:Teaching(spellID)
    spellID = tonumber(spellID)
    if not spellID then return {} end
    if not bySpell then
        bySpell = {}
        load()
        for i = 1, count do
            local t = tonumber(FIELDS:match("^[^,%c]*,[^,%c]*,[^,%c]*,[^,%c]*,[^,%c]*,[^,%c]*,[^,%c]*,[^,%c]*,[^,%c]*,[^,%c]*,[^,%c]*,[^,%c]*,[^,%c]*,(%d+)", fieldAt[i]) or "")
            if t then
                bySpell[t] = bySpell[t] or {}
                table.insert(bySpell[t], ids[i])
            end
        end
    end
    return bySpell[spellID] or {}
end

--- The item with exactly this name (any case), or nil. Several items can
--- share a name; this gives the lowest item number.
function IX:NameToID(name)
    if type(name) ~= "string" then return nil end
    load()
    local key = lower(name):gsub("^%s*%[", ""):gsub("%]%s*$", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if key == "" then return nil end
    if not byName then
        byName = {}
        for i = 1, count do
            local k = sub(LOWER, starts[i], starts[i + 1] - 2)
            local had = byName[k]
            if not had or ids[i] < ids[had] then byName[k] = i end
        end
    end
    local i = byName[key]
    if i then return ids[i] end
    -- Not in the index (a newer patch): the game knows the ones it has seen.
    -- Only a name, though: the game reads "25" as item #25, and an item
    -- number or a link is Search's job.
    if find(key, "^#?%d+$") or find(key, "item:", 1, true) or find(key, "|h", 1, true) then return nil end
    if C_Item and C_Item.GetItemInfoInstant then
        local ok, id = pcall(C_Item.GetItemInfoInstant, name)
        if ok and type(id) == "number" then return id end
    end
    return nil
end

function IX:Name(id)
    load()
    local i = byID[tonumber(id) or 0]
    return i and nameOf(i) or nil
end

function IX:Quality(id)
    load()
    local i = byID[tonumber(id) or 0]
    return i and qualityOf(i) or nil
end

--- Is the item in the index?
function IX:Has(id)
    load()
    return byID[tonumber(id) or 0] ~= nil
end

function IX:Count()
    load()
    return count
end

--- Has the data been split yet (false until something first asks)?
function IX:Loaded() return loaded end

-------------------------------------------------------------------- Data

NAMES = [==[

"Gold"
"Mage-Eye" Blunderbuss
"Secret" Bait
10 Pound Mud Snapper
103 Pound Mightfish
12 Pound Lobster
12 Pound Mud Snapper
15 Pound Lobster
15 Pound Mud Snapper
15 Pound Salmon
17 Pound Catfish
18 Pound Salmon
19 Pound Catfish
19 Pound Lobster
20-slot Bag
21 Pound Lobster
22 Pound Catfish
22 Pound Lobster
22 Pound Salmon
25 Pound Salmon
26 Pound Catfish
29 Pound Salmon
32 Pound Catfish
32 Pound Salmon
34 Pound Redgill
37 Pound Redgill
40 Pound Yellowtail
42 Pound Redgill
45 Pound Redgill
47 Pound Yellowtail
49 Pound Redgill
500 Pound Chicken
52 Pound Redgill
53 Pound Yellowtail
59 Pound Yellowtail
68 Pound Yellowtail
7 Pound Lobster
70 Pound Mightfish
85 Pound Mightfish
9 Pound Lobster
92 Pound Mightfish
99-Year-Old Port
A Bigger Shield
A Blood Spattered Letter
A Bloodsoaked Note
A Bloodstained Envelope
A Bloodstained Envelope
A Bloodstained Journal Page
A Bulging Coin Purse
A Carefully-packed Crate
A Careworn Note
A Careworn Note
A Chewed Bone
A Clue to Sander's Treasure
A Crazy Grab Bag
A Crumpled Missive
A Crumpled Missive
A Crumpled Up Note
A Curious Blade
A Dingy Fanny Pack
A Dull and Flat Elven Blade
A Dull and Flat Elven Blade
A Dusty Unsent Letter
A Faded Journal Page
A Footman's Copper Coin
A Frayed Knot
A Gold Tooth
A Head Rag
A Jubling's Tiny Home
A Lesson in Destruction
A Letter from the Keeper of the Rolls
A Letter to Grelin Whitebeard
A Letter to Yvette
A Little Somethin'
A Luddite's Guide to Caring for Your Demonic Pet
A Mangled Journal
A Mind of Metal
A Mysterious Message
A Note to Magus Rimtori
A Parrot Skeleton
A Pile of Random Parts
A Pretty Rock
A Ragged Page
A Ragged Page
A Reasonably Large Bag
A Sack of Coins
A Sealed Pact
A Short Note
A Shrunken Head
A Simple Compass
A Small Container of Gems
A Small Pack
A Small Stave
A Smudged Document
A Smudged Document
A Sparkling Stone
A Stack of Letters
A Study of the Light
A Sycamore Branch
A Talking Head
A Thoroughly Read Copy of "Nat Pagle's Extreme' Anglin."
A Torn Journal Page
A Torn Letter
A Torn Letter
A Treatise on Military Ranks
A Very Large Bag
A Web of Lies: Debunking Myths and Legends
A Winter Veil Gift
A Wooden Leg
A'sharahm, the Roiling Tempest
Abandoned Belongings
Abandoned Boots
Abandoned Ferocity
Abandoned Snapjaw Egg
Abandoned Supplies
Abandoned Training Weapon
Abercrombie's Crate
Abigail's Hope
Abominable Head
Aboriginal Bands
Aboriginal Cape
Aboriginal Rod
Aboriginal Shoulder Pads
Abyssal Crest
Abyssal Scepter
Abyssal Signet
Abyssal War Beads
Acceptable Basilisk Sample
Acceptable Hyena Sample
Acceptable Scorpid Sample
Accurate Scope
Accurate Slugs
Accursed Skull
Ace of Beasts
Ace of Dunes
Ace of Elementals
Ace of Nightmares
Ace of Plagues
Ace of Portals
Ace of Warlords
Ace of Wilds
Acid-Etched Blade
Acidic Goo
Acidic Slime
Acidic Venom Sac
Acidproof Cloak
Acolyte Blade
Acolyte Staff
Acolyte's Boots
Acolyte's Chain Belt
Acolyte's Chain Helm
Acolyte's Chain Leggings
Acolyte's Chain Shirt
Acolyte's Gloves
Acolyte's Knapsack
Acolyte's Knapsack
Acolyte's Note
Acolyte's Note
Acolyte's Pants
Acolyte's Robe
Acolyte's Robe
Acolyte's Sacrificial Robes
Acolyte's Shirt
Acolyte's Shoes
Acolyte's Silvered Chain Helm
Acolyte's Silvered Chain Leggings
Acolyte's Silvered Chain Shirt
Activated Brimstone Carving
Activated Ogre Lightning Rod
Adaptive Combat Assistant
Adder Pheromone
Adept Short Staff
Adept's Cloak
Admiral Proudmoore's Orders
Admiral's Hat
Ados Fragment
Advanced Target Dummy
Adventurer's Cloak
Adventurer's Lost Boots
Adventurer's Tunic
Advertising License Application
Advertising License Application
Advisor Emerson's Instructions
Advisor Nazgrel's Instructions
Advisor's Gnarled Staff
Advisor's Gnarled Staff
Advisor's Gnarled Staff
Advisor's Gnarled Staff
Advisor's Gnarled Staff
Advisor's Ring
Advisor's Ring
Advisor's Ring
Advisor's Ring
Advisor's Ring
Aegis of Battle
Aegis of Preservation
Aegwynn's Silver Coin
Aetherstill Spirits
Agamaggan's Roar
Agamand Family Axe
Agamand Family Dagger
Agamand Family Mace
Agamand Family Sword
Agamand Relic Coffer Key
Aged Envelope
Aged Gorilla Sinew
Aged Kodo Hide
Agent of Nozdormu
Aggor's Belt
Agile Boots
Agmond's Belt Pouch
Ahanu's Leather Goods
Ahn'Qiraj War Effort Supplies
Ahn'Qiraj War Effort Supplies
Ahn'Qiraj War Effort Supplies
Ahn'Qiraj War Effort Supplies
Ahn'Qiraj War Effort Supplies
Air Construct Core
Air Elemental Core
Air Sapta
Air Totem
Airy Magister's Shirt
Airy Peacekeeper's Shirt
Airy Skyseer's Shirt
Airy Windseeker's Shirt
Aka'rai's Tattered Vestments
Akiris Reed
Al'Aketh Cultist's Ear
Al'Aketh Windstone Charm
Al'Aketh Zealot's Belt
Al'Aketh Zealot's Boots
Al'Aketh Zealot's Cloak
Al'Aketh Zealot's Gloves
Al'Aketh Zealot's Helm
Al'Aketh Zealot's Leggings
Al'Aketh Zealot's Pauldrons
Al'Aketh Zealot's Robe
Al'Aketh Zealot's Vest
Alabaster Idol
Alacritous Treads
Alaric's Head
Alaric's Remains
Alchemist's Stone
Alchemist's Wand
Alchemy Certification
Alchemy Laboratory
Alchemy Sign
Alchemy Ward - Fel Ash Experimentation Notes
Alex's Ring of Audacity
Alexston's Reply
Alien Egg
Alleria's Silver Coin
Alliance Battle Standard
Alliance Commendation Signet
Alliance Equipment
Alliance Gift Collection
Alterac Assassin's Gloves
Alterac Granite
Alterac Heavy Runecloth Bandage
Alterac Manna Biscuit
Alterac Ram Hide
Alterac Signet Ring
Alterac Swiss
Alterac Valley Mark of Honor
Altered Black Dragonflight Molt
Altered Black Dragonflight Molt
Altered Concoction of Cleansing
Altered Snapjaw Shell
Althalaxx Orb
Althalaxx Orb
Altruist Ward
Altruist Ward
Ambassador Infernus' Bracer
Ambassador Malcin's Head
Ambassador's Satchel
Amber Idol
Amber Voodoo Feather
Ambercorn
Amberhall's Soulstone
Amethyst Phial
Amethyst Phial
Amethyst Runestone
Amice of Sorrow
Amulet of Allistarj
Amulet of Draconic Subversion
Amulet of Forgiveness
Amulet of Foul Warding
Amulet of Gol'gere
Amulet of Grol
Amulet of Sevine
Amulet of Shadow Shielding
Amulet of Spirits
Amulet of the Darkmoon
Amulet of the Dawn
Amulet of the Fallen God
Amulet of the Shifting Sands
Amulet of Union
Amulet of Vek'nilash
Amulet of Vengeance
An Antique Gun
An Exotic Cookbook
An Old History Book
An Undelivered Letter
An Unsent Letter
An'Alleum Power Stone
An'she's Radiance
Anarchist's Workbench
Anathema
Anaya's Pendant
Ancestral Belt
Ancestral Boots
Ancestral Bracers
Ancestral Cloak
Ancestral Gloves
Ancestral Orb
Ancestral Waistcord
Anchorhold Buckler
Ancient Armor Fragment
Ancient Egg
Ancient Gurubashi Idol
Ancient Heirloom
Ancient Hero's Skull
Ancient Hilt
Ancient Ironwood Branch
Ancient Memento
Ancient Moonstone Seal
Ancient Petrified Leaf
Ancient Qiraji Artifact
Ancient Qiraji Ripper
Ancient Rune Etched Stave
Ancient Rune Etched Stave
Ancient Runestone
Ancient Sinew Wrapped Lamina
Ancient Statuette
Ancient Tablet
Ancient War Sword
Ancona Chicken
Andorhal Watch
Andron's Ledger
Andron's Note
Anduin Wrynn's Gold Coin
Angelista's Charm
Angelista's Touch
Angerclaw Grizzly Hide
Animal Skin Belt
Animist's Caress
Ankh
Ankh of Resurrection
Annals of Darrowshire
Annihilator
Anodyne Epiphany
Another Clue to Sander's Treasure
Ansirem's Copper Coin
Anthion's Holy Water
Anthion's Pouch
Anti-Venom
Antiquated Cloak
Antiquated Nobleman's Tunic
Antique Bulwark
Antonidas' Silver Coin
Anvil
Anvilmar Hammer
Anvilmar Hand Axe
Anvilmar Knife
Anvilmar Musket
Anvilmar Sledge
Aonda's Written Report
Aperitive Epiphany
Apocryphal Epiphany
Apology Ring
Apothecary Notes
Apothecary Vials
Apple Rope
Apple Scope
Applied Divinity
Apprentice Sash
Apprentice Wizard's Gown
Apprentice's Blouse
Apprentice's Boots
Apprentice's Herb Pouch
Apprentice's Mining Pack
Apprentice's Pants
Apprentice's Robe
Apprentice's Robe
Apprentice's Robe
Apprentice's Shirt
Apprentice's Skinning Satchel
Apprentice's Spellstaff
Aquadynamic Fish Attractor
Aquadynamic Fish Lens
Aqual Quintessence
Aquamarine
Aquarius Belt
Arachnidian Branch
Araj's Phylactery Shard
Araj's Scarab
Arathi Armbands
Arathi Basin Enriched Ration
Arathi Basin Field Ration
Arathi Basin Iron Ration
Arathi Basin Mageweave Bandage
Arathi Basin Mark of Honor
Arathi Basin Runecloth Bandage
Arathi Basin Silk Bandage
Arathi Echo
Arathi Resource Crate
Arathor Advanced Care Package
Arathor Basic Care Package
Arathor Battle Tabard
Arathor Standard Care Package
Arcane Bomb
Arcane Censer
Arcane Crystal
Arcane Dust
Arcane Elixir
Arcane Explainer: Magical Stuff in Simple Words
Arcane Forge
Arcane Fragment
Arcane Infused Gem
Arcane Mantle of the Dawn
Arcane Mote
Arcane Orb
Arcane Powder
Arcane Quickener
Arcane Runed Bracers
Arcane Salvager
Arcane Shard
Arcane Staff
Arcane Star
Arcane Wine
Arcanic Systems Manual
Arcanist Doan's Silver Coin
Arcanite Bar
Arcanite Barding
Arcanite Blacksmith Hammer
Arcanite Buoy
Arcanite Champion
Arcanite Dragonling
Arcanite Fishing Pole
Arcanite Reaper
Arcanite Rod
Arcanite Skeleton Key
Arcanum of Focus
Arcanum of Protection
Arcanum of Rapidity
Archaedic Shard
Archaeologist's Gown
Archaeologist's Quarry Boots
Archaic Rune
Archer's Leggings
Archery Training Gloves
Archeus
Archimonde's Gold Coin
Archimtiros' Ring of Reckoning
Archlight Talisman
Archmage Antonidas: The Unabridged Autobiography
Archmage Theocritus' Research Journal
Arclight Spanner
Arcmetal Shoulders
Arena Grand Master
Arena Master
Arena Spoils
Argent Boots
Argent Dawn Commission
Argent Dawn Valor Token
Argent Shoulders
Arikara Serpent Skin
Armor of Thero-shan
Armor Scraps
Armored Chitin
Arms Shipment
Arnak's Hoof
Arthas' Gold Coin
Arthas' Tears
Artifact Seeker's Pendant
Artifact Storage Key
Artifact Storage Key
Artisan's Trousers
Artorius's Head
Arugal's Gold Coin
Ash of Asharell
Ash-tainted Sap
Ashbringer
Ashen Crystal Vial
Ashen Infused Crystal
Ashwood Bow
Ashwood Seed
Aspect of Neptulon
Aspirant's Seal of the Dawn
Aspirant's Seal of the Dawn
Aspirant's Seal of the Dawn
Assassin's Contract
Assassin's Dagger
Assassin's Throwing Axe
Assassin's Waistguard
Assassination Note
Assorted Fish
Astor's Letter of Introduction
Astral Boots, Legs, and Shoulders Set
Astral Gloves and Belt Set
Astral Helm and Chestpiece Set
Astral Icon
Astral Knot Blouse
Astral Knot Robe
Astral Orb
Astringent Spider Venom
Ataeric's Staff
Ataeric: On Arcane Curiosities
Atal'ai Artifact
Atal'ai Haze
Atal'ai Stone Circle
Atal'ai Tablet
Atal'ai Tablet Fragment
Athrikus Narassin's Head
Atiesh, Greatstaff of the Guardian
Atiesh, Greatstaff of the Guardian
Atiesh, Greatstaff of the Guardian
Atiesh, Greatstaff of the Guardian
Atiesh, Greatstaff of the Guardian
Atrophic Poison
Attumen's Copper Coin
Attuned Dampener
Auction Stationery
Augmented Chain Belt
Augmented Chain Boots
Augmented Chain Bracers
Augmented Chain Gloves
Augmented Chain Helm
Augmented Chain Leggings
Augmented Chain Vest
Augustus' Receipt Book
Aura Proc Damage Sword
Auric Bracers
Aurora Sphere
Autographed Picture of Tigule
Avala's Binding
Avala's Core
Avelina's Heart
Avenger's Breastplate
Avenger's Crown
Avenger's Greaves
Avenger's Legguards
Avenger's Pauldrons
Awbee's Scale
Axe of the Ebon Drake
Azeroth Commerce Authority Tabard
Azerothian Diamond
Azerothium Bar
Azerothium Legplates
Azgalor's Ashes
Azora Apprentice Notes
Azora Apprentice Notes: Page 1
Azora Apprentice Notes: Page 2
Azora Apprentice Notes: Page 3
Azora Apprentice Notes: Page 4
Azore's Transcription
Azshara Leycryst
Azsharan Prophecy
Azure Agate
Azure Feather
Azure Gustwoven Belt
Azure Gustwoven Boots
Azure Gustwoven Bracers
Azure Gustwoven Gloves
Azure Gustwoven Harness
Azure Gustwoven Hood
Azure Gustwoven Spaulders
Azure Gustwoven Trousers
Azure Idol
Azure Key
Azure Sash
Azure Shoulders
Azure Silk Belt
Azure Silk Cloak
Azure Silk Gloves
Azure Silk Hood
Azure Silk Pants
Azure Silk Vest
Azure Skyforged Chain
Azure Skyforged Chainmail
Azure Skyforged Gauntlets
Azure Skyforged Greaves
Azure Skyforged Helm
Azure Skyforged Legguards
Azure Skyforged Pauldrons
Azure Skyforged Wristguards
Azure Stormsewn Cord
Azure Stormsewn Cowl
Azure Stormsewn Cuffs
Azure Stormsewn Epaulets
Azure Stormsewn Handwraps
Azure Stormsewn Leggings
Azure Stormsewn Shoes
Azure Stormsewn Vest
Azure Windraveled Armguards
Azure Windraveled Cover
Azure Windraveled Drapes
Azure Windraveled Footwraps
Azure Windraveled Jerkin
Azure Windraveled Mitts
Azure Windraveled Pants
Azure Windraveled Strap
Azuredeep Shards
Baby Shark
Backus' Phat Lewt
Bad Egg
Bad Hat
Bad Rock
Badge of the Swarmguard
Bag of Ashen Warlock Bones
Bag of Ashen Warlock Bones
Bag of Candies
Bag of Empty Ooze Containers
Bag of Enchanted Seeds
Bag of Gold
Bag of Marbles
Bag of Pet Treats
Bag of Smorc Ingredients
Bag of Spoils
Bag of Thorn Seeds
Bag of Water Elemental Bracers
Bagh Nakh
Bait
Baked Salmon
Balanced Fighting Stick
Balanced Long Bow
Balanced Quarterstaff
Balanced Throwing Dagger
Balanced War Axe
Baleful Eye
Balia'mah Trophy
Balloo's Memorial
Balmy Brew
Balnir Snapdragons
Bamboo Cage Key
Band of Allegiance
Band of Cenarius
Band of Dark Dominion
Band of Earthen Might
Band of Earthen Wrath
Band of Elven Grace
Band of Forced Concentration
Band of Icy Depths
Band of Piety
Band of Reanimation
Band of Resolution
Band of Sulfuras
Band of Sulfuras
Band of the Cultist
Band of the Great Tortoise
Band of the Inevitable
Band of the Undercity
Band of the Wraith
Band of Unanswered Prayers
Band of Unending Life
Band of Unnatural Forces
Band of Vaulted Secrets
Band of Veiled Shadows
Banded Buckler
Banded Buckler
Bandit Shoulders
Bandit's Jerkin
Bandolier of the Night Watch
Bank Voucher
Banner of Ironforge
Banner of Provocation
Banner Scrap
Banshee Armor
Barbaric Belt
Barbaric Bracers
Barbaric Cloth Belt
Barbaric Cloth Bracers
Barbaric Cloth Cloak
Barbaric Gloves
Barbaric Harness
Barbaric Iron Boots
Barbaric Iron Breastplate
Barbaric Iron Gloves
Barbaric Iron Helm
Barbaric Iron Shoulders
Barbaric Leggings
Barbaric Linen Vest
Barbaric Shoulders
Barbecued Buzzard Wing
Barbed Choker
Bard's Cloak
Barely Legible Journal Entry, Page I
Barely Legible Journal Entry, Page II
Barely Legible Journal Entry, Page III
Barely Legible Journal Entry, Page IV
Barely Legible Journal Entry, Page IX
Barely Legible Journal Entry, Page V
Barely Legible Journal Entry, Page VI
Barely Legible Journal Entry, Page VII
Barely Legible Journal Entry, Page VIII
Barely Legible Journal Entry, Page X
Bark Iron Pauldrons
Barkeeper's Cloak
Barkmail Leggings
Barkmail Vest
Barkshell Tunic
Barkskin Baubles
Barkskin Purification Tonic
Barkskin Purification Tonic
Barkskin Satchel
Barkskin Scepter
Barkwoven Belt
Barnacle Encrusted Blade
Baron Longshore's Head
Baroque Apron
Barrel of Barleybrew Scalder
Barrel of Plagueland Termites
Barrel of Shimmer Stout
Barrel of Thunder Ale
Barreling Reaper
Barrens Basher
Barrens Headband
Barrens Operations Best Practices
Barrow Key
Bartleby's Mug
Barton's Scouting Report
Basalt Buckler
Base of Atiesh
Bashing Pauldrons
Basic Campfire Kit
Basilisk Brain
Basilisk Heart
Basilisk Scale
Basilisk Venom
Basilisks: Should Petrification be Feared?
Basket of Flowers
Basket of Hearts
Bastard Sword
Bastion of Stormwind
Bat Ear
Bat Hachee
Bat Heart
Bath'rah's Parchment
Bathran's Hair
Battered Buckler
Battered Chest
Battered Cloak
Battered Junkbox
Battered Leather Belt
Battered Leather Boots
Battered Leather Bracers
Battered Leather Gloves
Battered Leather Harness
Battered Leather Pants
Battered Mallet
Battered Zeppelin Parcel
Battle Axe
Battle Chain Boots
Battle Chain Bracers
Battle Chain Cloak
Battle Chain Girdle
Battle Chain Gloves
Battle Harness
Battle Healer's Cloak
Battle Healer's Cloak
Battle Healer's Cloak
Battle Healer's Cloak
Battle Healer's Cloak
Battle Shield
Battle Staff
Battle Tabard of the Defilers
Battle Totem
Battleboar Flank
Battleboar Snout
Battlehard Cape
Battlesmasher
Battleworn Axe
Battleworn Cape
Battleworn Chain Leggings
Battleworn Hammer
Battleworn Leather Gloves
Bauxite
Baxtan: On Destructive Magics
Beacon of Moonlight
Beacon Torch
Beaded Cloak
Beaded Cord
Beaded Cuffs
Beaded Gloves
Beaded Orb
Beaded Sandals
Beads of Ogre Might
Beads of Ogre Mojo
Beady Eye Stalk
Bean Soup
Bear Berries
Bear Bracers
Bear Brisket
Bear Bruscitti
Bear Buckler
Bear Flank
Bear Fur Cowl
Bear Gall Bladder
Bear Jaw
Bear Meat
Bear Poking Stick
Bear Shawl
Bearded Axe
Beast Entrails
Beasthunter Dagger
Beastial Manacles
Beastmaster's Belt
Beastmaster's Bindings
Beastmaster's Boots
Beastmaster's Cap
Beastmaster's Girdle
Beastmaster's Gloves
Beastmaster's Mantle
Beastmaster's Pants
Beastmaster's Tunic
Beasts Deck
Beasts Deck
Beastslayer
Beastsmasher
Beaststalker Blade
Beaten Battle Axe
Beatstick
Beautiful Wildflowers
Beer Basted Boar Ribs
Beerstained Gloves
Befouled Bloodstone Orb
Befouled Water Globe
Beggar's Leggings
Beginnings of the Undead Threat
Beguiler's Blade
Bejeweled Legguards
Bejeweled Punchers
Bel'dugur's Note
Belamoore's Research Journal
Belgrom's Hammer
Belgrom's Sealed Note
Bellara's Nutterbar
Bellygrub's Tusk
Belnistrasz's Oathstone
Belt of Blades
Belt of Corruption
Belt of Faith
Belt of Heroism
Belt of Never-ending Agony
Belt of Preserved Heads
Belt of Shadows
Belt of Shriveled Heads
Belt of Shrunken Heads
Belt of the Archmage
Belt of the Den Watcher
Belt of the Fallen Emperor
Belt of the People's Militia
Belt of the Stars
Belt of Tiny Heads
Benedict's Key
Benedict's Orders
Benediction
Benevolent Bouquet
Bent Goggles
Bent Large Shield
Bent Spoon
Bent Staff
Bent Wire
Berard's Journal
Berdun's Trusty Rifle
Bernice's Necklace
Berserker Bracers
Berserker Bracers
Berserker Bracers
Besseleth's Fang
Bethor's Potion
Bethor's Scroll
Bewitchments and Glamours
Big Bad Basher
Big Bag o' Gold
Big Bag of Enchantment
Big Ball o' Bait
Big Bear Meat
Big Bear Steak
Big Black Mace
Big Bronze Bomb
Big Bronze Knife
Big Iron Bomb
Big Iron Fishing Pole
Big Stick
Big Voodoo Cloak
Big Voodoo Mask
Big Voodoo Pants
Big Voodoo Robe
Big Will's Ear
Big-mouth Clam
Bijou's Belongings
Bijou's Information
Bijou's Reconnaissance Report
Bileblister Boots
Bileblister Claws
Bileblister Girdle
Billy Club
Binding Girdle
Bindings of Faith
Bindings of The Five Thunders
Bindings of the Windseeker
Bindings of the Windseeker
Bingles' Blastencapper
Bingles' Cog Inverter
Bingles' Flying Gloves
Bingles' Hammer
Bingles' Screwdriver
Bingles' Wrench
Bird Whistle
Bird Whistle
Bitter Baitling
Biznicks 247x128 Accurascope
BKP 2700 "Enforcer"
BKP 42 "Ultra"
Black Amnesty
Black Battlestrider
Black Blood of the Tormented
Black Claw Stout
Black Cord
Black Crystal Dagger
Black Diamond
Black Dragonflight Molt
Black Dragonscale
Black Dragonscale Boots
Black Dragonscale Breastplate
Black Dragonscale Helm
Black Dragonscale Leggings
Black Dragonscale Shoulders
Black Dragonspawn Eye
Black Drake's Heart
Black Dye
Black Feather Quill
Black Gloves
Black Grasp of the Destroyer
Black Handwraps
Black Kingsnake
Black Leather D02 Boots
Black Leather D02 Bracers
Black Leather D02 Breastplate
Black Lodestone
Black Lotus
Black Mageweave Boots
Black Mageweave Gloves
Black Mageweave Headband
Black Mageweave Leggings
Black Mageweave Robe
Black Mageweave Shoulders
Black Mageweave Vest
Black Moro'gai Gem
Black Night Elf Breastplate
Black Night Elf Gloves
Black Night Elf Helm
Black Pearl
Black Qiraji Resonating Crystal
Black Ram
Black Rose
Black Sandals
Black Silk Pack
Black Skeletal Horse
Black Slippers
Black Stallion Bridle
Black Stone
Black Swashbuckler's Shirt
Black Tome
Black Tuxedo
Black Tuxedo Pants
Black Vitriol
Black Waistcord
Black War Kodo
Black War Ram
Black War Steed Bridle
Black Water Hammer
Black Whelp Boots
Black Whelp Boots
Black Whelp Cloak
Black Whelp Gloves
Black Whelp Scale
Black Whelp Slippers
Black Whelp Tunic
Blackbone Wand
Blackened Iron Shield
Blackened Leather Belt
Blackened Skull
Blackfang
Blackfathom Sharpening Stone
Blackfury
Blackguard
Blackhand's Command
Blacklash's Bindings
Blackmaw Pouch
Blackmaw Ritual Totem
Blackmouth Oil
Blackrat's Note
Blackrock Bracer
Blackrock Leycryst
Blackrock Medallion
Blackrock Pauldrons
Blackrock Supplies
Blacksmith Hammer
Blacksmithing Certification
Blacksmithing Sign
Blackthorne Documents
Blackthorne Intelligence
Blackwater Cap
Blackwater Scimitar
Blackwater Tunic
Blackwood Fruit Sample
Blackwood Grain Sample
Blackwood Nut Sample
Blackwood Recurve Bow
Blade of Bandarion
Blade of Cunning
Blade of Eternal Justice
Blade of House Perenolde
Blade of the Magram Clan
Blade of Vaulted Secrets
Bladebane Armguards
Blademaster Hakama
Blademaster's Banner
Bladewind
Bland Bow of Steadiness
Bland Dagger
Blank Parchment
Blasted Boar Lung
Blasting Hackbut
Blazefury Medallion
Blazewind Breastplate
Blazing Rapier
Bleach
Bleached Scale Vest
Bleakwood Hew
Bleeding Crescent
Blemished Wooden Staff
Blended Bean Brew
Blessed Arcanite Barding
Blessed Band of Light
Blessed Claymore
Blessed Plate Belt
Blessed Plate Boots
Blessed Plate Bracers
Blessed Plate Chest
Blessed Plate Gauntlet
Blessed Plate Helm
Blessed Plate Leggings
Blessed Plate Pauldrons
Blessed Qiraji Acolyte Staff
Blessed Qiraji Augur Staff
Blessed Qiraji Bulwark
Blessed Qiraji Musket
Blessed Qiraji Pugio
Blessed Qiraji War Axe
Blessed Qiraji War Hammer
Blessed Relic
Blessed Sunfruit
Blessed Sunfruit Juice
Blessed Wizard Oil
Blight
Blight Leather Gloves
Blinding Powder
Blindweed
Blitzcleaver
Blizzard Stationery
Bloated Albacore
Bloated Brilliant Smallfish
Bloated Bristle Whisker Catfish
Bloated Firefin Snapper
Bloated Glossy Mightfish
Bloated Mackerel
Bloated Mithril Head Trout
Bloated Mud Snapper
Bloated Oily Blackmouth
Bloated Redgill
Bloated Rockscale Cod
Bloated Whitescale Salmon
Blocking Targe
Blood Amber
Blood and Battle
Blood Guard's Chain Boots
Blood Guard's Chain Gauntlets
Blood Guard's Chain Greaves
Blood Guard's Chain Vices
Blood Guard's Dragonhide Boots
Blood Guard's Dragonhide Gauntlets
Blood Guard's Dragonhide Grips
Blood Guard's Dragonhide Treads
Blood Guard's Dreadweave Boots
Blood Guard's Dreadweave Gloves
Blood Guard's Dreadweave Handwraps
Blood Guard's Dreadweave Walkers
Blood Guard's Leather Grips
Blood Guard's Leather Treads
Blood Guard's Leather Vices
Blood Guard's Leather Walkers
Blood Guard's Mail Greaves
Blood Guard's Mail Grips
Blood Guard's Mail Vices
Blood Guard's Mail Walkers
Blood Guard's Mount
Blood Guard's Plate Boots
Blood Guard's Plate Gauntlets
Blood Guard's Plate Gloves
Blood Guard's Plate Greaves
Blood Guard's Satin Boots
Blood Guard's Satin Gloves
Blood Guard's Satin Handwraps
Blood Guard's Satin Walkers
Blood Guard's Silk Footwraps
Blood Guard's Silk Gloves
Blood Guard's Silk Handwraps
Blood Guard's Silk Walkers
Blood Magic Essence
Blood of Anacondra
Blood of Cobrahn
Blood of Heroes
Blood of Immol'thar
Blood of Innocents
Blood of Morphaz
Blood of Pythas
Blood of Serpentis
Blood of the Black Dragon Champion
Blood of the Legion
Blood of the Lightbringer
Blood of the Lightbringer
Blood of the Mountain
Blood Opal
Blood Red Bandana
Blood Red Key
Blood Ruby Pendant
Blood Sausage
Blood Scythe
Blood Shard
Blood Stained Pike
Blood Talon
Blood Tiger Breastplate
Blood Tiger Shoulders
Blood-Stained Bandit Mask
Blood-Stained Letter
Blood-Stained Parchment
Blood-tinged Armor
Bloodband Bracers
Bloodbelly Fish
Bloodbone Band
Bloodcap
Blooded Pants
Bloodfeather Belt
Bloodfly Proboscis
Bloodfury Ripper's Remains
Bloodhoof Hand Axe
Bloodied Insignia
Bloodied Insignia
Bloodied Longmace
Bloodkelp
Bloodkelp Elixir of Dodging
Bloodkelp Elixir of Resistance
Bloodmaster's Ring
Bloodmaw's Basher
Bloodpetal
Bloodpetal Sprout
Bloodpetal Zapper
Bloodsail Admiral's Hat
Bloodsail Boots
Bloodsail Charts
Bloodsail Orders
Bloodsail Pants
Bloodsail Sash
Bloodsail Shirt
Bloodscalp Coin
Bloodscalp Ear
Bloodscalp Scalp
Bloodscalp Tusk
Bloodseeker
Bloodshot Spider Eye
Bloodsnout Striker
Bloodsoul Breastplate
Bloodsoul Gauntlets
Bloodsoul Shoulders
Bloodspattered Cloak
Bloodspattered Shoulder Pads
Bloodsport Band
Bloodstained Journal
Bloodstained Knife
Bloodstained Longbow
Bloodstone Amulet
Bloodstone Choker
Bloodstone Marble
Bloodstone Oval
Bloodstone Pendant
Bloodstone Shard
Bloodstone Wedge
Bloodtalon Matriarch Eggs
Bloodvenom Essence
Bloodvine
Bloodvine Boots
Bloodvine Goggles
Bloodvine Leggings
Bloodvine Lens
Bloodvine Vest
Bloodwoven Rod
Bloody Bat Fang
Bloody Bear Paw
Bloody Bone Necklace
Bloody Heirloom
Bloody Leather Boot
Bloody Map
Bloody Missive
Bloody Missive
Bloody Missive
Bloody Note
Bloody Parchment
Bloody Parchment
Bloody Tuft of Fur
Blooming Heart
Bludgeon of Betrayed Virtues
Bludgeoning Cudgel
Blue Dinner Suit
Blue Dragonscale
Blue Dragonscale Breastplate
Blue Dragonscale Helm
Blue Dragonscale Leggings
Blue Dragonscale Shoulders
Blue Dye
Blue Firework
Blue Firework
Blue Glittering Axe
Blue Hakkari Bijou
Blue Leather Bag
Blue Linen Robe
Blue Linen Shirt
Blue Linen Vest
Blue Mechanostrider
Blue Moro'gai Gem
Blue Murloc Egg
Blue Overalls
Blue Pearl
Blue Power Crystal
Blue Punch Card
Blue Qiraji Resonating Crystal
Blue Ribboned Gift
Blue Ribboned Holiday Gift
Blue Ribboned Wrapping Paper
Blue Ribboned Wrapping Paper
Blue Rocket Cluster
Blue Sack of Gems
Blue Sapphire
Blue Scepter Shard
Blue Skeletal Horse
Blue Sparkler
Blue Suede Armor
Blue Suede Belt
Blue Suede Bracers
Blue Suede Gloves
Blue Suede Hat
Blue Suede Pants
Blue Suede Shoes
Blue Suede Shoulders
Blue Voodoo Feather
Blue-feathered Amulet
Blue-feathered Necklace
Blueleaf Tuber
Blueprint: Alchemy Laboratory
Blueprint: Anarchist's Workbench
Blueprint: Anvil
Blueprint: Arcane Forge
Blueprint: Arcane Salvager
Blueprint: Cookie's Feast
Blueprint: Expert Campfire
Blueprint: Fermenter
Blueprint: Field Guide
Blueprint: Fishing Hut
Blueprint: Fishing Rack
Blueprint: Greenhouse
Blueprint: Iron Oven
Blueprint: Journeyman Campfire
Blueprint: Loom
Blueprint: Master Forge
Blueprint: Molten Foundry
Blueprint: Plague Doctor's Laboratory
Blueprint: Repair Bot
Blueprint: Rock Garden
Blueprint: Seed Hybridizer
Blueprint: Sewing Machine
Blueprint: Spinning Wheel
Blueprint: Tanning Rack
Blueprint: Toxin Study
Blueprint: Trapper's Workbench
Bluffwatcher's Card
Blump Family Fishing Pole
Blunderflame Bone Bow
Blunt Claymore
Blunting Mace
Blurred Axe
Boar Handler Gloves
Boar Hunter's Cape
Boar Intestines
Boar Ribs
Bobbing Apple
Bog Boots
Bogling Root
Boiled Clams
Bold Dirk
Bold Yellow Shirt
Bolt Charged Bramble
Bolt of Linen Cloth
Bolt of Mageweave
Bolt of Runecloth
Bolt of Silk Cloth
Bolt of Woolen Cloth
Bolvar's Decree
Bone Buckler
Bone Dust
Bone Fragments
Bone Fragments
Bone Scarab
Bone-studded Leather
Bonecaster Sash
Bonecaster's Star
Bonecracker
Bonegrinding Pestle
Bonegrip's Note
Bones of Dazka Shadowsleep
Bones of Frezzlie Popwhiz
Bones of Tyaeha Darkoath
Bonescythe Bracers
Bonescythe Breastplate
Bonescythe Gauntlets
Bonescythe Helmet
Bonescythe Legplates
Bonescythe Pauldrons
Bonescythe Ring
Bonescythe Sabatons
Bonescythe Waistguard
Book Bag
Book Bag
Book from Sven's Farm
Book of Abolish Magic
Book of Abolish Poison
Book of Aquor
Book of Cure Poison
Book of Deathstones: Failsafe Phylactery
Book of Deathstones: Fungal Spore Cluster
Book of Deathstones: Mask of Death
Book of Deathstones: Monstrous Spider Fang
Book of Deathstones: Orb of Corruption
Book of Deathstones: Ritual Dagger
Book of Deathstones: Rod of Necromancy
Book of Deathstones: Rune of Fortune
Book of Deathstones: Rune of Teleportation I
Book of Deathstones: Rune of Teleportation II
Book of Deathstones: Skeletal Artifact
Book of Deathstones: Skeletal Hitching Post
Book of Deathstones: Thaddius' Lightning Bolts
Book of Entangling Roots
Book of Entangling Roots II
Book of Entangling Roots III
Book of Entangling Roots IV
Book of Entangling Roots V
Book of Entangling Roots VI
Book of Faerie Fire
Book of Faerie Fire II
Book of Faerie Fire III
Book of Faerie Fire IV
Book of Ferocious Bite V
Book of Healing Touch
Book of Healing Touch II
Book of Healing Touch III
Book of Healing Touch IV
Book of Healing Touch IX
Book of Healing Touch V
Book of Healing Touch VI
Book of Healing Touch VII
Book of Healing Touch VIII
Book of Healing Touch X
Book of Healing Touch XI
Book of Incantations
Book of Mark of the Wild
Book of Mark of the Wild II
Book of Mark of the Wild III
Book of Mark of the Wild IV
Book of Mark of the Wild V
Book of Mark of the Wild VI
Book of Mark of the Wild VII
Book of Moonfire
Book of Moonfire II
Book of Moonfire III
Book of Moonfire IV
Book of Moonfire IX
Book of Moonfire V
Book of Moonfire VI
Book of Moonfire VII
Book of Moonfire VIII
Book of Moonfire X
Book of Regrowth
Book of Regrowth II
Book of Regrowth III
Book of Regrowth IV
Book of Regrowth IX
Book of Regrowth V
Book of Regrowth VI
Book of Regrowth VII
Book of Regrowth VIII
Book of Rejuvenation
Book of Rejuvenation II
Book of Rejuvenation III
Book of Rejuvenation IV
Book of Rejuvenation IX
Book of Rejuvenation V
Book of Rejuvenation VI
Book of Rejuvenation VII
Book of Rejuvenation VIII
Book of Rejuvenation X
Book of Rejuvenation XI
Book of Remove Curse
Book of Romantic Poems
Book of Soothe Animal
Book of Soothe Animal II
Book of Soothe Animal III
Book of Starfire
Book of Starfire II
Book of Starfire III
Book of Starfire IV
Book of Starfire V
Book of Starfire VI
Book of Starfire VII
Book of the Ancients
Book of Thorns
Book of Thorns II
Book of Thorns III
Book of Thorns IV
Book of Thorns V
Book of Thorns VI
Book of Tranquility
Book of Tranquility II
Book of Tranquility III
Book of Tranquility IV
Book of Wrath
Book of Wrath II
Book of Wrath III
Book of Wrath IV
Book of Wrath V
Book of Wrath VI
Book of Wrath VII
Book of Wrath VIII
Book: Gift of the Wild
Book: Gift of the Wild II
Book: Stresses of Iron
Book: The Powers Below
Bookmaker's Scepter
Boorguard Tunic
Boot Knife
Boots of Darkness
Boots of Epiphany
Boots of Heroism
Boots of the Enchanter
Boots of The Five Thunders
Boots of the Maharishi
Boots of the People's Militia
Boots of Thero-shan
Boots of Zua'tec
Booty Bay Bruiser's Buckshot
Bottle of Dalaran Noir
Bottle of Disease
Bottle of Moonshine
Bottle of Powderfuse Port
Bottle of Whispering Elixir
Bottle of Whispers
Bottle of Zombie Juice
Bottled Alterac Spring Water
Bottled Screams
Bottled Spirits
Bottled Winterspring Water
Bottom Half of Advanced Armorsmithing: Volume I
Bottom Half of Advanced Armorsmithing: Volume II
Bottom Half of Advanced Armorsmithing: Volume III
Bottom of Gelkak's Key
Bottom-Left Map Piece
Bottom-Left Map Piece
Bottom-Left Map Piece
Bottom-Left Map Piece
Bottom-Left Map Piece
Bottom-Right Map Piece
Bottom-Right Map Piece
Bottom-Right Map Piece
Bottom-Right Map Piece
Bottom-Right Map Piece
Bottomless Bag
Bottomless Reagent Bag
Bough of Altek
Boulderheart Band
Boulderskin Breastplate
Bound Harness
Bounty Hunter's Ring
Bounty of the Harvest
Bouquet of Auberdine Flowers
Bouquet of Black Roses
Bouquet of Red Roses
Bouquet of Scarlet Begonias
Bouquet of White Roses
Bow of Hours
Bow of Plunder
Box of Chocolates
Box of Empty Vials
Box of Fresh Pies
Box of Goodies
Box of Rations
Box of Scarlet Dye
Box of Souls
Box of Spells
Box of Supplies
Box of Woodcrafts
Box Shield
Braced Handguards
Bracelets of Royal Redemption
Bracers of Earth Binding
Bracers of Eternal Reckoning
Bracers of Heroism
Bracers of Hope
Bracers of Rock Binding
Bracers of Subterfuge
Bracers of the Fallen Son
Bracers of the People's Militia
Bracesteel Belt
Brackwater Bracers
Brackwater Cloak
Brackwater Gauntlets
Brackwater Girdle
Braidfur Gloves
Bramblebark Barrier
Bramblesnap's Panacea
Bramblewood Belt
Bramblewood Boots
Bramblewood Helm
Branch of Cenarius
Branding Rod
Brann Bronzebeard's Gold Coin
Brann Bronzebeard's Lost Letter
Brann Bronzebeard's Lost Letter
Brann's Trusty Pick
Brantwood Sash
Brass Collar
Brass Knuckles
Brass Scale Pants
Brass-Banded Bracers
Brass-fitted Flam-Tamp Flange
Brass-studded Bracers
Brave's Axe
Brawler's Boots
Brawler's Harness
Brawler's Leather Armor
Brawler's Leather Belt
Brawler's Leather Boots
Brawler's Leather Gloves
Brawler's Leather Helm
Brawler's Leather Hood
Brawler's Leather Legguards
Brawler's Leather Pants
Brawler's Leather Tunic
Brawler's Pants
Brawnhide Armor
Brazen Gauntlets
Brazier of Beckoning
Brazier of Beckoning
Brazier of Beckoning
Brazier of Beckoning
Brazier of Beckoning
Brazier of Invocation
Brazier of Invocation: User's Manual
Breaching Charge
Bread with Butter
Breaker's Gauntlets
Breakfast Omelette
Breakwater Girdle
Breastplate of Heroism
Breastplate of Salvation
Breastplate of the Chosen
Breath of Wind
Breezecloud Bracers
Brewer's Gloves
Brewing Rod
Briarsteel Shortsword
Briarthorn
Bricksteel Gauntlets
Bridgeworker's Gloves
Brigand's Pauldrons
Brigandine Belt
Brigandine Boots
Brigandine Bracers
Brigandine Gloves
Brigandine Helm
Brigandine Leggings
Brigandine Vest
Bright Baubles
Bright Eyeball
Bright Sphere
Bright Yellow Shirt
Bright-Eye Goggles
Brightcloth Cloak
Brightcloth Gloves
Brightcloth Pants
Brightcloth Robe
Brightscale Girdle
Brilliance of the Grand Arcanist
Brilliance of the Grand Crusader
Brilliance of the Grand Inquisitor
Brilliance of the Grand Sorcerer
Brilliant Chromatic Scale
Brilliant Cloak
Brilliant Gold Ring
Brilliant Mana Oil
Brilliant Red Cloak
Brilliant Scale
Brilliant Smallfish
Brilliant Sword of Zealotry
Brilliant Wand
Brilliant Wizard Oil
Brilliantly Polished Bangle
Brimstone
Brimstone Carving
Brimstone Icon
Brindlethorn Tunic
Brinescale Trident
Briny Seafood Stew
Bristle Hills Mystic Robe
Bristle Whisker Catfish
Bristleback Attack Plans
Bristleback Belt
Bristleback Quilboar Tusk
Bristlecone Cloak
Bristlepelt Vest
Bristly Whisker
Brittle Dragon Bone
Brittle Key
Brittle Molting
Brittle Trap
Broad Axe
Broad Bladed Knife
Broad Claymore
Broadsword
Brocade Belt
Brocade Bracers
Brocade Cloak
Brocade Gloves
Brocade Pants
Brocade Shoes
Brocade Shoulderpads
Brocade Vest
Brock's List
Brog's Friendship Bracelet
Broken and Battered Samophlange
Broken Antler
Broken Armor of Ana'thek
Broken Arrow
Broken Basilisk Teeth
Broken Bat Fang
Broken Binding Bracer
Broken Blade of Heroes
Broken Bloodstained Bow
Broken Boar Tusk
Broken Bone Trident
Broken Cog
Broken Cultist Gloves
Broken Dart Trap
Broken Dragonmaw Shinbone
Broken Electro-lantern
Broken Elemental Bracer
Broken Fang
Broken Frond of Celastrus
Broken Geode Hammer
Broken Hammer
Broken I.W.I.N. Button
Broken Lock
Broken Mirror
Broken Obsidian Club
Broken Samophlange
Broken Scorpid Leg
Broken Silithid Chitin
Broken Spear
Broken Sprite Darter Egg
Broken Staff
Broken Staff of Incinerator Gar'im
Broken Tears
Broken Tools
Broken Tooth
Broken Wand
Broken Wand
Broken Weapon
Broken Wine Bottle
Broken Wishbone
Broken Woodpaw Staff
Bronze Axe
Bronze Bar
Bronze Battle Axe
Bronze Dory
Bronze Feather
Bronze Framework
Bronze Greatsword
Bronze Hakkari Bijou
Bronze Lotterybox
Bronze Mace
Bronze Scarab
Bronze Shortsword
Bronze Tube
Bronze Warhammer
Bronzebeard Wedding Contract
Brooch of the Wardens
Broodling Essence
Broodwatcher's Belt
Broodwatcher's Clenchers
Broodwatcher's Treaders
Brother's Half-Key
Brown Ground Squirrel Whistle
Brown Horse Bridle
Brown Horse Summoning
Brown Kodo
Brown Leather Satchel
Brown Linen Pants
Brown Linen Robe
Brown Linen Shirt
Brown Linen Vest
Brown Ram
Brown Skeletal Horse
Brown Snake
Brownell's Blue Striped Racer
Bruiseweed
Brushwood Blade
Brushwood Blade
Brutal Gauntlets
Brutal Hauberk
Brutal Helm
Brutal Legguards
Brute Hammer
Brute Slayer Band
Bruuz's Dorsal Fin
Bubbling Green Ichor
Bubbling Water
Bubbly Beverage
Buccaneer's Mantle
Buccaneer's Matchbox
Buccaneer's Orb
Buccaneer's Uniform
Buckled Boots
Buckled Harness
Buckler of the Seas
Bug Eye
Bulky Bludgeon
Bulky Maul
Bullova
Bulwark Icon
Bundle of Akiris Reeds
Bundle of Atal'ai Artifacts
Bundle of Blacksmithing Materials
Bundle of Boar Meat
Bundle of Candles
Bundle of Cards
Bundle of Charred Oak
Bundle of Crocolisk Skins
Bundle of Dried Cedar Twigs
Bundle of Dried Cedar Twigs
Bundle of Furs
Bundle of Goods
Bundle of Hay
Bundle of Herbs
Bundle of Herbs
Bundle of Hides
Bundle of Hides
Bundle of I'lalai Findings
Bundle of Lion Pelts
Bundle of Relics
Bundle of Reports
Bundle of Scrolls
Bundle of Wood
Burning Blade Medallion
Burning Blood
Burning Blossom
Burning Charm
Burning Essence
Burning Eye
Burning Gem
Burning Key
Burning Keystone
Burning Obsidian Band
Burning Pitch
Burning Robes
Burning Rock
Burning Sliver
Burning Torch
Burning Totem
Burning Wand
Burnished Gold Key
Burnished Pauldrons
Burnside Rifle
Burnt Cloak
Burnt Hide Bracers
Burnt Leather Belt
Burnt Leather Boots
Burnt Leather Bracers
Burnt Leather Gloves
Burnt Out Torch
Burnt Page
Burrow Barricade
Burrow Beetle Bits
Burrower Bracers
Busted Gizmo
Buttermilk Delight
Buzzard Beak
Buzzard Feather
Buzzard Gizzard
Buzzard Talon
Buzzard Wing
Byltan Essence
Ca'zass's Head
Cabbage Kimchi
Cache of Mau'ari
Cache of Zanzil's Altered Mixture
Cactus Apple
Cactus Apple Surprise
Cadet Belt
Cadet Boots
Cadet Bracers
Cadet Cloak
Cadet Gauntlets
Cadet's Bow
Caged Worg Pup
Cairne's Hoofprint
Cairnstone Sliver
Calcified Excrement
Calcified Smoothie
Calico Belt
Calico Bracers
Calico Cloak
Calico Gloves
Calico Pants
Calico Shoes
Calico Tunic
Caliph Scorpidsting's Head
Call of the Raptor
Call to Arms Announcement
Callous Axe
Calor's Note
Camouflaged Tunic
Camp Chair
Camp Mojache Zukk'ash Report
Camp Narache Gift Voucher
Camp Tent
Camping Knife
Candied Fruit Sampler
Candle of Beckoning
Candy Bar
Candy Bar
Candy Cane
Candy Corn
Canopy Leggings
Cantation of Manifestation
Canvas Belt
Canvas Bracers
Canvas Cloak
Canvas Gloves
Canvas Latchbag
Canvas Pants
Canvas Scraps
Canvas Shoes
Canvas Shoulderpads
Canvas Vest
Cap of Harmony
Cape of Eternal Justice
Captain Aransas' Reward
Captain Nials' Correspondence
Captain Rackmore's Tiller
Captain Rackmore's Wheel
Captain Sander's Booty Bag
Captain Sander's Locker
Captain Sander's Lucky Shooter
Captain Sander's Sash
Captain Sander's Shirt
Captain Sander's Treasure Map
Captain's Documents
Captain's Key
Captain's Skeleton Key
Captured Flame
Carapace of the Old God
Care Package
Carefully Folded Note
Carefully Penned Note
Carefully Wrapped Present
Carefully Written Letter
Caretaker's Cape
Caretaker's Cape
Caretaker's Cape
Caretaker's Cape
Caretaker's Cape
Caretaker's Cord
Carnage Trousers
Carnage's Head
Carpenter's Mallet
Carrie's Cookbook
Carrion Surprise
Carrot Salad
Carton of Mystery Meat
Carved Centaur Totem
Carved Ivory Bone
Carved Ogre Idol
Carved Stone Idol
Carved Stone Trinket
Carved Stone Trinket
Carved Stone Urn
Case of Blood
Case of Elunite
Case of Fallrook Varietal
Case of Homebrew
Cask of Evershine
Cask of Merlot
Cask of Powderfuse Port
Cask of Scalder
Cask of Shimmer Stout
Cat Carrier (Black Tabby)
Cat Carrier (Bombay)
Cat Carrier (Cornish Rex)
Cat Carrier (Corrupted Kitten)
Cat Carrier (Orange Tabby)
Cat Carrier (Siamese)
Cat Carrier (Silver Tabby)
Cat Carrier (White Kitten)
Cat Figurine
Catelyn's Blade
Cats Eye Emerald
Catseye Draught
Catseye Ultra Goggles
Cauldron Stirrer
Caustic Smog Potion
Cauterizing Band
Cauterizing Band
Cavalier's Boots
Cedar Walking Stick
Celebrian Diamond
Celebrian Rod
Celestial Orb
Celestial Stave
Cenarion Beacon
Cenarion Circle Cache
Cenarion Combat Badge
Cenarion Herb Bag
Cenarion Logistics Badge
Cenarion Lunardust
Cenarion Moondust
Cenarion Plant Salve
Cenarion Reservist's Leggings
Cenarion Reservist's Leggings
Cenarion Reservist's Legguards
Cenarion Reservist's Legguards
Cenarion Reservist's Legplates
Cenarion Reservist's Legplates
Cenarion Reservist's Pants
Cenarion Reservist's Pants
Cenarion Reservist's Pants
Cenarion Tactical Badge
Centaur Banner Deployment Device
Centaur Bracers
Centaur Ear
Centaur Hoofwarmers
Centaur Spear
Centipaar Insect Parts
Centurion Legplates
Ceramic Jar
Ceranium Rod
Cerebral Cortex Compound
Ceremonial Centaur Blanket
Ceremonial Cloak
Ceremonial Elven Blade
Ceremonial Flint and Tinder
Ceremonial Flint and Tinder
Ceremonial Gown
Ceremonial Knife
Ceremonial Leather Ankleguards
Ceremonial Leather Belt
Ceremonial Leather Bracers
Ceremonial Mastic
Ceremonial Tomahawk
Cerise Drape
Certificate of Thievery
Cerulean Dye
Cerulean Prideclaw
Cerulean Ring
Cerulean Talisman
Chainlink Towel
Chainmail Armor
Chainmail Belt
Chainmail Boots
Chainmail Bracers
Chainmail Gloves
Chainmail Pants
Chains of Hematus
Chains of the Lich
Chakuyak's Pelt
Chambermaid Pillaclencher's Pillow
Champion's Chain Helm
Champion's Chain Pauldrons
Champion's Chain Shoulders
Champion's Dragonhide Headguard
Champion's Dragonhide Helm
Champion's Dragonhide Shoulders
Champion's Dragonhide Spaulders
Champion's Dreadweave Cowl
Champion's Dreadweave Hood
Champion's Dreadweave Shoulders
Champion's Dreadweave Spaulders
Champion's Leather Headguard
Champion's Leather Helm
Champion's Leather Mantle
Champion's Leather Shoulders
Champion's Legplates
Champion's Mail Headguard
Champion's Mail Helm
Champion's Mail Pauldrons
Champion's Mail Shoulders
Champion's Plate Headguard
Champion's Plate Helm
Champion's Plate Pauldrons
Champion's Plate Shoulders
Champion's Satin Cowl
Champion's Satin Hood
Champion's Satin Mantle
Champion's Satin Shoulderpads
Champion's Silk Cowl
Champion's Silk Hood
Champion's Silk Mantle
Champion's Silk Shoulderpads
Channeler's Head
Channeler's Ring
Charged Crystal
Charged Lightning Rod
Charged Mithril Battleaxe
Charged Rift Gem
Charged Scale
Charged Scorpid Belt
Charged Scorpid Boots
Charged Scorpid Bracers
Charged Scorpid Gauntlets
Charged Scorpid Helm
Charged Scorpid Leggings
Charged Scorpid Shoulders
Charged Scorpid Vest
Charged Soulstone
Charged Stone
Charged Thunder Lizard Organ
Charged Voidcore
Charger's Belt
Charger's Bindings
Charger's Boots
Charger's Cloak
Charger's Handwraps
Charger's Lost Soul
Charger's Lost Soul
Charger's Redeemed Soul
Charger's Shield
Charging Buckler
Charla's Field Report
Charm of the Shifting Sands
Charred Horn
Charred Leather Tunic
Charred Note
Charred Razormane Wand
Charred Spell Notes
Charred Wand
Charred Wolf Meat
Cheap Beer
Cheap Blunderbuss
Chef's Hat
Chef's Knife
Chelonian Cuffs
Chemist's Ring
Chemist's Smock
Chen's Empty Keg
Cherry Grog
Chest of Containment Coffers
Chest of Spoils
Chestnut Mare Bridle
Chestplate of Kor
Chew Toy
Chewed Spell Notes
Chicken Egg
Chief Sharptusk Thornmantle's Head
Chilled Basilisk Haunch
Chillnail Splinter
Chillwind Chimaera Fur
Chillwind E'ko
Chillwind Meat
Chilton Wand
Chimaera Wing Cape
Chimaeric Epiphany
Chimaerok Tenderloin
Chimera Leather
Chimeric Boots
Chimeric Gloves
Chimeric Leggings
Chimeric Vest
Chipped Bear Tooth
Chipped Boar Tusk
Chipped Cirrusfly Stinger
Chipped Claw
Chipped Gorilla Tooth
Chipped Ogre Teeth
Chipped Quarterstaff
Chipped Scale
Chipped Ursera Bone
Chocolate Square
Chogg's Head
Chok'sul's Head
Choker of the Fire Lord
Choker of the Fire Lord
Choker of the High Shaman
Choker of the Shifting Sands
Choking Band
Chol'aruk's Head
Chol'aruk's Trophy Sword
Chromatic Cloak
Chromatic Gauntlets
Chromatic Mantle of the Dawn
Chromatic Robe
Chronoboon Displacer
Chronoboon Displacer
CHU's QUEST ITEM
Chucky's Huge Ring
Chunk of Boar Meat
Chunk of Flesh
Cilice of Regret
Cinched Belt
Cinder Bracers
Cinder of Cynders
Cinder Wand
Cindercloth Boots
Cindercloth Cloak
Cindercloth Gloves
Cindercloth Gown
Cindercloth Leggings
Cindercloth Pants
Cindercloth Robe
Cindercloth Vest
Circle of Applied Force
Circlet of Faith
Citrine
Clacking Carapace Spaulders
Clam Chowder
Clam Linguine
Clam Meat
Clamlette Surprise
Clamshell Bracers
Clanking Cord
Clara's Fresh Apple
Clarice's Pendant
Clasped Belt
Classy Quill
Clastic Icon
Claw Key
Claw of Shalla'kal
Claws of the Great Bear
Clay Scarab
Claymore
Clayridge Helm
Claystone Shortsword
Clean Fishbones
Cleansed Infernal Orb
Cleansed Ritual Kris
Cleansed Timberling Heart
Cleansed Vilebranch Icon
Cleansed Vilebranch Medallion
Cleansing Water
Clear Crystal Rod
Clearcutter Key
Clearcutter Key
Cleaver
Clergy Ring
Cleric's Elixir
Clever Poultice
Cleverly Encrypted Letter
Cliff Runner Boots
Cliff Walker's Cinch
Cliffrunner's Aim
Cliffspring Key
Cliffspring River Sample
Cliffwatcher Longhorn Report
Clink Shield
Clinking Mail Legguards
Cloak of Blight
Cloak of Clarity
Cloak of Earth and Sky
Cloak of Fire
Cloak of the Cult
Cloak of the Divine Storm
Cloak of the Faith
Cloak of the Fallen God
Cloak of the Gathering Storm
Cloak of the Honor Guard
Cloak of the Honored Guest
Cloak of the People's Militia
Cloak of the Unseen Path
Cloak of Unending Life
Cloak of Veiled Shadows
Cloak of Warding
Clobrok's Block Rock
Cloth Request
Cloud Serpent Fang
Clouddrift Mantle
Clouded Water Globe
Cloudy Gustwoven Belt
Cloudy Gustwoven Boots
Cloudy Gustwoven Bracers
Cloudy Gustwoven Gloves
Cloudy Gustwoven Harness
Cloudy Gustwoven Hood
Cloudy Gustwoven Spaulders
Cloudy Gustwoven Trousers
Cloudy Skyforged Chain
Cloudy Skyforged Chainmail
Cloudy Skyforged Gauntlets
Cloudy Skyforged Greaves
Cloudy Skyforged Helm
Cloudy Skyforged Legguards
Cloudy Skyforged Pauldrons
Cloudy Skyforged Wristguards
Cloudy Stormsewn Cord
Cloudy Stormsewn Cowl
Cloudy Stormsewn Cuffs
Cloudy Stormsewn Epaulets
Cloudy Stormsewn Handwraps
Cloudy Stormsewn Leggings
Cloudy Stormsewn Shoes
Cloudy Stormsewn Vest
Cloudy Windraveled Armguards
Cloudy Windraveled Cover
Cloudy Windraveled Drapes
Cloudy Windraveled Footwraps
Cloudy Windraveled Jerkin
Cloudy Windraveled Mitts
Cloudy Windraveled Pants
Cloudy Windraveled Strap
Clout Mace
Cloven Hoof
Club
Cluster Launcher
Clutch of Foresight
Clutchlord's Grips
Clutchlord's Stompers
Clutchlord's Support
Coagulated Rot
Coal
Coalbeard's Rifle
Coalesced Mana Crystal
Coarse Blasting Powder
Coarse Dynamite
Coarse Gorilla Hair
Coarse Grinding Stone
Coarse Sharpening Stone
Coarse Snuff
Coarse Stone
Coarse Thread
Coarse Weightstone
Coated Cerulean Vial
Cobalt Buckler
Cobalt Legguards
Cockroach
Coded Warlock Notes
Codex of Abolish Disease
Codex of Cure Disease
Codex of Defense
Codex of Dispel Magic
Codex of Dispel Magic II
Codex of Divine Escape
Codex of Dominate
Codex of Fade
Codex of Fade II
Codex of Fade III
Codex of Fade IV
Codex of Fade V
Codex of Fade VI
Codex of Flash Heal
Codex of Flash Heal II
Codex of Flash Heal III
Codex of Flash Heal IV
Codex of Flash Heal V
Codex of Flash Heal VI
Codex of Flash Heal VII
Codex of Greater Heal
Codex of Greater Heal II
Codex of Greater Heal III
Codex of Greater Heal IV
Codex of Greater Heal V
Codex of Heal
Codex of Heal II
Codex of Heal III
Codex of Heal IV
Codex of Holy Protection
Codex of Holy Protection II
Codex of Holy Protection III
Codex of Holy Smite II
Codex of Holy Smite III
Codex of Holy Smite IV
Codex of Holy Smite V
Codex of Holy Smite VI
Codex of Holy Smite VII
Codex of Holy Smite VIII
Codex of Holy Word: Fortitude
Codex of Holy Word: Fortitude II
Codex of Holy Word: Fortitude III
Codex of Holy Word: Fortitude IV
Codex of Holy Word: Fortitude V
Codex of Holy Word: Fortitude VI
Codex of Holy Word: Shield
Codex of Holy Word: Shield II
Codex of Holy Word: Shield III
Codex of Holy Word: Shield IV
Codex of Holy Word: Shield IX
Codex of Holy Word: Shield V
Codex of Holy Word: Shield VI
Codex of Holy Word: Shield VII
Codex of Holy Word: Shield VIII
Codex of Holy Word: Shield X
Codex of Inner Fire
Codex of Inner Fire II
Codex of Inner Fire III
Codex of Inner Fire IV
Codex of Inner Fire V
Codex of Inner Fire VI
Codex of Lesser Heal II
Codex of Lesser Heal III
Codex of Levitate
Codex of Mana Burn
Codex of Mana Burn II
Codex of Mana Burn III
Codex of Mana Burn IV
Codex of Mana Burn V
Codex of Mind Blast
Codex of Mind Blast II
Codex of Mind Blast III
Codex of Mind Blast IV
Codex of Mind Blast IX
Codex of Mind Blast V
Codex of Mind Blast VI
Codex of Mind Blast VII
Codex of Mind Blast VIII
Codex of Mind Control
Codex of Mind Control II
Codex of Mind Control III
Codex of Mind Rot
Codex of Mind Soothe
Codex of Mind Soothe II
Codex of Mind Soothe III
Codex of Mind Vision
Codex of Mind Vision II
Codex of Nullify Disease
Codex of Nullify Disease II
Codex of Prayer of Healing
Codex of Prayer of Healing II
Codex of Prayer of Healing III
Codex of Prayer of Healing IV
Codex of Prayer of Healing V
Codex of Psychic Scream
Codex of Psychic Scream II
Codex of Psychic Scream III
Codex of Psychic Scream IV
Codex of Remove Curse
Codex of Remove Curse II
Codex of Renew
Codex of Renew II
Codex of Renew III
Codex of Renew IV
Codex of Renew IX
Codex of Renew V
Codex of Renew VI
Codex of Renew VII
Codex of Renew VIII
Codex of Renew X
Codex of Resurrection
Codex of Resurrection II
Codex of Resurrection III
Codex of Resurrection IV
Codex of Shackle Undead
Codex of Shackle Undead II
Codex of Shackle Undead III
Codex of Shadow Protection
Codex of Shadow Protection II
Codex of Shadow Protection III
Codex of Shadow Word: Befuddle
Codex of Shadow Word: Befuddle II
Codex of Shadow Word: Fumble
Codex of Shadow Word: Fumble II
Codex of Shadow Word: Pain
Codex of Shadow Word: Pain II
Codex of Shadow Word: Pain III
Codex of Shadow Word: Pain IV
Codex of Shadow Word: Pain V
Codex of Shadow Word: Pain VI
Codex of Shadow Word: Pain VII
Codex of Shadow Word: Pain VIII
Codex of Sleep
Codex of Sleep II
Codex of Sleep III
Codex: Prayer of Fortitude
Codex: Prayer of Fortitude II
Codex: Prayer of Shadow Protection
Cog #5
Coif of The Five Thunders
Coin of Ancestry
Coin Pouch
Coin Pouch
Coin Pouch
Coin Pouch
Cold Basilisk Eye
Cold Forged Hammer
Cold Iron Ore
Cold Steel Gauntlets
Coldmetal Guard
Coldridge Hammer
Coldridge Valley Gift Voucher
Coldtooth Supplies
Coldwater Ring
Collected Dragon Egg
Collecting Basket
Collecting Basket
Collection Plate
Collector's Edition Tabard
Collectronic Module
Cologne Bottle
Colorful Kilt
Colossal Bag of Loot
Colossal Parachute
Colossus of Ashi's Husk
Colossus of Regal's Husk
Colossus of Zora's Husk
Combat Assignment
Combat Healing Potion
Combat Mana Potion
Combat Task Briefing I
Combat Task Briefing I
Combat Task Briefing II
Combat Task Briefing II
Combat Task Briefing III
Combat Task Briefing IV
Combat Task Briefing IX
Combat Task Briefing V
Combat Task Briefing VI
Combat Task Briefing VII
Combat Task Briefing VIII
Combat Task Briefing X
Combat Task Briefing XI
Combat Task Briefing XII
Combustible Wand
Comfortable Leather Hat
Commander Cyclas's Head
Commander Haalien's Severed Head
Commander's Steed
Commendation - Elwynn Forest
Common Brown Shirt
Common Gray Shirt
Common White Shirt
Commoner's Sword
Commonplace Herb Seeds
Compact Critter Carrier
Compact Fighting Knife
Compact Hammer
Compact Harvest Reaper Kit
Compendium of the Fallen
Complimentary Beer Token
Compound Cage Key
Comprehension Charm
Comprehension Primer
Concoction of Cleansing
Condensed Elemental Fragment
Condensed Mana Fragment
Condor Bracers
Conductive Gauntlets
Conductive Shield Coating
Confidential Message
Conjured Bread
Conjured Cinnamon Roll
Conjured Crystal Water
Conjured Fresh Water
Conjured Mineral Water
Conjured Muffin
Conjured Pumpernickel
Conjured Purified Water
Conjured Rye
Conjured Sourdough
Conjured Sparkling Water
Conjured Spring Water
Conjured Sweet Roll
Conjured Water
Conjurer's Codex
Conjurer's Sphere
Conqueror's Breastplate
Conqueror's Crown
Conqueror's Greaves
Conqueror's Helm
Conqueror's Legguards
Conqueror's Spaulders
Consecrated Holy Salts
Consecrated Letter
Consecrated Relic Parchment
Consecrated Rune
Consecrated Scroll
Consecrated Sharpening Stone
Consecrated Wand
Conservator Helm
Console Key
Constable Buckler
Contest Winner's Tabard
Control Console Operating Manual
Cooked Crab Claw
Cooked Glossy Mightfish
Cookie's Feast
Cooking Sign
Cool Heat
Copper Axe
Copper Bar
Copper Battle Axe
Copper Bracers
Copper Chain Belt
Copper Chain Boots
Copper Chain Pants
Copper Chain Vest
Copper Claymore
Copper Dagger
Copper Mace
Copper Modulator
Copper Ore
Copper Plated Pipe
Copper Rod
Copper Shortsword
Copper Tube
Coral Band
Cord Bracers
Cord of The Five Thunders
Core Armor Kit
Core Felcloth Bag
Core Fragment
Core Leather
Core Marksman Rifle
Core of Earth
Core of Elements
Corehound Belt
Corehound Boots
Corma's Heart
Corpsefeeder's Carapace
Corpsefeeder's Shedding
Corroded Black Box
Corroded G-7 C.O.R.E. Processor
Corroded Shrapnel
Corrosive Sap
Corrupt Manifestation's Bracers
Corrupt Moonwell Water
Corrupt Tested Sample
Corrupted Amethrax Shard
Corrupted Blackwood Staff
Corrupted Blood of Eranikus
Corrupted Boots, Legs, and Shoulders Set
Corrupted Brain Stem
Corrupted Cat Figurine
Corrupted Chillhowl Shard
Corrupted Core
Corrupted Dreadspinner Shard
Corrupted Felbloom
Corrupted Felwood Sample
Corrupted Furbolg Totem
Corrupted Gemstone
Corrupted Gloves and Belt Set
Corrupted Grovewalker Sap
Corrupted Helm and Chestpiece Set
Corrupted Kor Gem
Corrupted Libram
Corrupted Riverglades Pendant
Corrupted Sorrowful Shard
Corrupted Soul Shard
Corrupted Tangleclaw Shard
Corrupted Totems
Corruption
Corruptor's Scourgestone
Cortello's Riddle
Cougar Cage Key
Cougar Claws
Councillor's Scepter
Courier's Shipment
Courier's Wristguards
Courser Eye
Covert Ops Pack
Covert Ops Plans: Alpha & Beta
Coyote Jawbone
Coyote Meat
Coyote Pelt
Coyote Steak
Cozy Sleeping Bag
Cozzle's Key
Crab Cake
Crab Treats
Cracked Arcane Focusing Crystal
Cracked Bill
Cracked Blacksmith Hammer
Cracked Buckler
Cracked Crab Pincer
Cracked Dragon Molting
Cracked Egg Shells
Cracked Leather Belt
Cracked Leather Boots
Cracked Leather Bracers
Cracked Leather Gloves
Cracked Leather Pants
Cracked Leather Vest
Cracked Necrotic Crystal
Cracked Pottery
Cracked Sentry Core
Cracked Shortbow
Cracked Silithid Carapace
Cracked Silithid Shell
Cracked Skull Mortar
Cracked Skull-Shaped Geode
Cracked Sledge
Cracked Windstone
Crackling Staff
Crafted Heavy Shot
Crafted Light Shot
Crafted Solid Shot
Craftsman's Dagger
Craftsman's Monocle
Craftsman's Writ - Baked Salmon
Craftsman's Writ - Brightcloth Pants
Craftsman's Writ - Dense Weightstone
Craftsman's Writ - Flask of Petrification
Craftsman's Writ - Gnomish Battle Chicken
Craftsman's Writ - Goblin Sapper Charge
Craftsman's Writ - Greater Arcane Protection Potion
Craftsman's Writ - Greater Frost Protection Potion
Craftsman's Writ - Huge Thorium Battleaxe
Craftsman's Writ - Imperial Plate Chest
Craftsman's Writ - Lightning Eel
Craftsman's Writ - Major Healing Potion
Craftsman's Writ - Major Mana Potion
Craftsman's Writ - Plated Armorfish
Craftsman's Writ - Radiant Circlet
Craftsman's Writ - Rugged Armor Kit
Craftsman's Writ - Runecloth Bag
Craftsman's Writ - Runecloth Boots
Craftsman's Writ - Runecloth Robe
Craftsman's Writ - Runic Leather Pants
Craftsman's Writ - Runn Tum Tuber Surprise
Craftsman's Writ - Stonescale Eel
Craftsman's Writ - Thorium Grenade
Craftsman's Writ - Thorium Tube
Craftsman's Writ - Volcanic Hammer
Craftsman's Writ - Wicked Leather Belt
Craftsman's Writ - Wicked Leather Headband
Craftsman's Writ: Advanced Target Dummy
Craftsman's Writ: Arcanite Skeleton Key
Craftsman's Writ: Azure Silk Hood
Craftsman's Writ: Barbaric Gloves
Craftsman's Writ: Big Bronze Bomb
Craftsman's Writ: Big Bronze Knife
Craftsman's Writ: Big Voodoo Mask
Craftsman's Writ: Big Voodoo Robe
Craftsman's Writ: Black Mageweave Vest
Craftsman's Writ: Blue Glittering Axe
Craftsman's Writ: Blue Overalls
Craftsman's Writ: Catseye Draught
Craftsman's Writ: Catseye Ultra Goggles
Craftsman's Writ: Cenarion Herb Bag
Craftsman's Writ: Chimeric Vest
Craftsman's Writ: Cindercloth Robe
Craftsman's Writ: Colorful Kilt
Craftsman's Writ: Comfortable Leather Hat
Craftsman's Writ: Crafted Solid Shot
Craftsman's Writ: Craftsman's Monocle
Craftsman's Writ: Crimson Silk Robe
Craftsman's Writ: Dark Iron Bomb
Craftsman's Writ: Dark Leather Shoulders
Craftsman's Writ: Dark Leather Tunic
Craftsman's Writ: Darkrune Gauntlets
Craftsman's Writ: Distilled Firewater
Craftsman's Writ: Draught of Detect Demon
Craftsman's Writ: Draught of Water Breathing
Craftsman's Writ: Dreamless Sleep Potion
Craftsman's Writ: Dusky Bracers
Craftsman's Writ: Earthen Silk Belt
Craftsman's Writ: Ebon Shiv
Craftsman's Writ: Elixir of Agility
Craftsman's Writ: Elixir of Defense
Craftsman's Writ: Elixir of Lesser Agility
Craftsman's Writ: Elixir of Ogre's Strength
Craftsman's Writ: Elixir of Wisdom
Craftsman's Writ: Enchanted Mageweave Pouch
Craftsman's Writ: Explosive Sheep
Craftsman's Writ: Felcloth Boots
Craftsman's Writ: Field Repair Bot 74A
Craftsman's Writ: Fine Leather Pants
Craftsman's Writ: Fire Goggles
Craftsman's Writ: Fire Protection Potion
Craftsman's Writ: Flash Bomb
Craftsman's Writ: Flask of Chromatic Resistance
Craftsman's Writ: Free Action Potion
Craftsman's Writ: Frost Protection Potion
Craftsman's Writ: Frostsaber Boots
Craftsman's Writ: Ghostweave Vest
Craftsman's Writ: Gift of Arthas
Craftsman's Writ: Gnomish Alarm-O-Bot
Craftsman's Writ: Gnomish Universal Remote
Craftsman's Writ: Goblin Jumper Cables XL
Craftsman's Writ: Goblin Land Mine
Craftsman's Writ: Goblin Rocket Fuel
Craftsman's Writ: Golden Rod
Craftsman's Writ: Golden Scale Coif
Craftsman's Writ: Golden Scale Gauntlets
Craftsman's Writ: Gordok Ogre Suit
Craftsman's Writ: Great Rage Potion
Craftsman's Writ: Greater Adept's Robe
Craftsman's Writ: Greater Fire Protection Potion
Craftsman's Writ: Green Iron Boots
Craftsman's Writ: Green Iron Gauntlets
Craftsman's Writ: Green Lens
Craftsman's Writ: Guardian Cloak
Craftsman's Writ: Gyromatic Micro-Adjuster
Craftsman's Writ: Heavy Bronze Mace
Craftsman's Writ: Heavy Leather Ball
Craftsman's Writ: Heavy Mithril Axe
Craftsman's Writ: Heavy Quiver
Craftsman's Writ: Heavy Scorpid Helm
Craftsman's Writ: Herbalist's Gloves
Craftsman's Writ: Huge Thorium Battleaxe
Craftsman's Writ: Imperial Plate Chest
Craftsman's Writ: Inlaid Mithril Cylinder
Craftsman's Writ: Iridescent Hammer
Craftsman's Writ: Lesser Invisibility Potion
Craftsman's Writ: Lesser Mana Potion
Craftsman's Writ: Lesser Stoneshield Potion
Craftsman's Writ: Lesser Troll's Blood Elixir
Craftsman's Writ: Lesser Wizard's Robe
Craftsman's Writ: Lifelike Mechanical Toad
Craftsman's Writ: Limited Invulnerability Potion
Craftsman's Writ: Mageweave Bag
Craftsman's Writ: Major Rejuvenation Potion
Craftsman's Writ: Mana Potion
Craftsman's Writ: Masterwork Target Dummy
Craftsman's Writ: Mechanical Dragonling
Craftsman's Writ: Mechanical Repair Kit
Craftsman's Writ: Minor Recombobulator
Craftsman's Writ: Mithril Frag Bomb
Craftsman's Writ: Mithril Spurs
Craftsman's Writ: Moonsight Rifle
Craftsman's Writ: Moonsteel Broadsword
Craftsman's Writ: Nature Protection Potion
Craftsman's Writ: Nightscape Shoulders
Craftsman's Writ: Orange Martial Shirt
Craftsman's Writ: Orcish War Leggings
Craftsman's Writ: Ornate Mithril Shoulders
Craftsman's Writ: Ornate Spyglass
Craftsman's Writ: Pearl-Handled Dagger
Craftsman's Writ: Phoenix Pants
Craftsman's Writ: Pilferer's Gloves
Craftsman's Writ: Potion of Demonslaying
Craftsman's Writ: Practice Lock
Craftsman's Writ: Quickdraw Quiver
Craftsman's Writ: Radiant Belt
Craftsman's Writ: Radiant Circlet
Craftsman's Writ: Red Mageweave Pants
Craftsman's Writ: Red Whelp Gloves
Craftsman's Writ: Red Woolen Boots
Craftsman's Writ: Rough Bronze Leggings
Craftsman's Writ: Runecloth Bag
Craftsman's Writ: Runecloth Boots
Craftsman's Writ: Runic Leather Bracers
Craftsman's Writ: Runic Leather Headband
Craftsman's Writ: Shadow Goggles
Craftsman's Writ: Shadow Oil
Craftsman's Writ: Shadow Protection Potion
Craftsman's Writ: Shadoweave Gloves
Craftsman's Writ: Shadoweave Mask
Craftsman's Writ: Shadoweave Robe
Craftsman's Writ: Silver Skeleton Key
Craftsman's Writ: Small Silk Pack
Craftsman's Writ: Sniper Scope
Craftsman's Writ: Solid Sharpening Stone
Craftsman's Writ: Soul Pouch
Craftsman's Writ: Spider Silk Slippers
Craftsman's Writ: Star Belt
Craftsman's Writ: Steel Plate Helm
Craftsman's Writ: Steel Weapon Chain
Craftsman's Writ: Swift Boots
Craftsman's Writ: Thick Leather Ammo Pouch
Craftsman's Writ: Tranquil Mechanical Yeti
Craftsman's Writ: Truesilver Rod
Craftsman's Writ: Truesilver Transformer
Craftsman's Writ: Turtle Scale Breastplate
Craftsman's Writ: Tuxedo Jacket
Craftsman's Writ: Unstable Trigger
Craftsman's Writ: Volcanic Breastplate
Craftsman's Writ: White Bandit Mask
Craftsman's Writ: Wicked Leather Bracers
Craftsman's Writ: Wicked Leather Pants
Craftsman's Writ: Wicked Mithril Blade
Craftsman's Writ: Wild Leather Helmet
Craftsman's Writ: Wild Leather Shoulders
Craftsman's Writ: Wildvine Potion
Craftsman's Writ: Wizardweave Turban
Crag Boar Rib
Crag Buckler
Crag Coyote Fang
Cragplate Greaves
Cragwood Maul
Crate of Candles
Crate of Crash Helmets
Crate of Exotic Parts
Crate of Foodstuffs
Crate of Ghost Magnets
Crate of Grimtotem Horns
Crate of Horseshoes
Crate of Inn Supplies
Crate of Lightforge Ingots
Crate of Power Stones
Crate of Radioactive Refuse
Crate of Tainted Gniodine Solution
Crate With Holes
Crawler Claw
Crawler Leg
Crawler Meat
Crawler Mucus
Crawler Spittle
Crawler's Clackers
Creased Letter
Creeper Ichor
Creeping Anguish
Creeping Pain
Creeping Torment
Creeping Vine Helm
Creepy Dalaran Relic
Cremation Longbow
Crescent Axe
Crescent Key
Crescent of Forlorn Spirits
Crest of Beckoning: Fire
Crest of Beckoning: Stone
Crest of Beckoning: Thunder
Crest of Beckoning: Water
Crest of Darkshire
Crest of Elucidation
Crest of Lordaeron
Crest of Lordaeron
Crested Buckler
Crested Heater Shield
Cresting Charm
Cresting Key
Crimes Against Anatomy
Criminal's Pauldrons
Crimson Bladeleaf
Crimson Crate
Crimson Dawnwoven Bag
Crimson Hammersmith's Apron
Crimson Lotus
Crimson Silk Belt
Crimson Silk Cloak
Crimson Silk Gloves
Crimson Silk Pantaloons
Crimson Silk Robe
Crimson Silk Shoulders
Crimson Silk Vest
Crimson Snake
Crippling Poison
Crippling Poison II
Crisp Spider Meat
Crisp Spring Water
Crispy Bat Wing
Crispy Lizard Tail
Croaky's Head
Crochet Belt
Crochet Boots
Crochet Bracers
Crochet Cloak
Crochet Gloves
Crochet Hat
Crochet Pants
Crochet Shoulderpads
Crochet Vest
Crocolisk Gumbo
Crocolisk Meat
Crocolisk Skin
Crocolisk Skin Gaiter
Crocolisk Steak
Crocolisk Tear
Crooked Staff
Cross-stitched Belt
Cross-stitched Bracers
Cross-stitched Cloak
Cross-Stitched Cord
Cross-stitched Gloves
Cross-stitched Pants
Cross-stitched Sandals
Cross-stitched Shoulderpads
Cross-stitched Vest
Crossroads' Supply Crates
Crowfeather Tunic
Crown Jewels of Eldre'Thalas
Crown of the Council
Crown of the Fire Festival
Crown of Will
Crude Bastard Sword
Crude Battle Axe
Crude Charm
Crude Flint
Crude Map
Crude Pocket Watch
Crude Scope
Crude Throwing Axe
Crude Wax Effigy
Crudely Dried Meat
Crudely Fashioned Report
Crudely-written Log
Crumbling Hearthstone
Crumpled Note
Crumpled Note
Crumpled Scroll Fragment
Crunchy Frog
Crusader Belt
Crusader's Boots
Crusader's Chain Belt
Crusader's Chain Helm
Crusader's Chain Leggings
Crusader's Chain Shirt
Crusader's Gloves
Crusader's Knapsack
Crusader's Silvered Chain Helm
Crusader's Silvered Chain Leggings
Crusader's Silvered Chain Shirt
Crusaders' Square Postbox Key
Crushed Elemental Bracer
Crushing Maul
Crustacean Boots
Crusted Bandages
Crusty Cuffs
Crypt Fiend Parts
Cryptstalker Boots
Cryptstalker Girdle
Cryptstalker Handguards
Cryptstalker Headpiece
Cryptstalker Legguards
Cryptstalker Spaulders
Cryptstalker Tunic
Cryptstalker Wristguards
Cryptwalker Boots
Crystal Basilisk Spine
Crystal Breeze Mantle
Crystal Catalyst
Crystal Charge
Crystal Encrusted Greaves
Crystal Force
Crystal Infused Bandage
Crystal Infused Scale
Crystal Kelp Frond
Crystal Lined Greaves
Crystal of Zin-Malor
Crystal Phial
Crystal Pylon User's Manual
Crystal Restore
Crystal Scarab
Crystal Spire
Crystal Thread Cloak
Crystal Unlocking Mechanism
Crystal Vial
Crystal Ward
Crystal Yield
Crystal-flecked Cord
Crystal-flecked Waistguard
Crystalized Honey
Crystalized Scales
Crystalline Axe
Crystalline Silk
Crystallized Azsharite
Crystallized Elemental Shard
Crystallized Lightning
Crystallized Mana Shard
Crystallized Note
Crystallized Note
Crystallized Shard
Crystallized Starlight
Cubic Draconia
Cubic Zirconia Ring
Cudgel
Cuely's Elixir
Cuergo's Gold
Cuergo's Gold with Worm
Cuergo's Hidden Treasure
Cuergo's Key
Cuergo's Treasure Map
Cuirboulli Belt
Cuirboulli Boots
Cuirboulli Bracers
Cuirboulli Gloves
Cuirboulli Pants
Cuirboulli Vest
Cult Hunter's Boots
Cultist Ear
Curative Animal Salve
Cured Ham Steak
Cured Heavy Hide
Cured Leather Armor
Cured Leather Belt
Cured Leather Boots
Cured Leather Bracers
Cured Leather Gloves
Cured Leather Pants
Cured Light Hide
Cured Medium Hide
Cured Rugged Hide
Cured Staghide Leggings
Cured Thick Hide
Curious Dalaran Relic
Curiously Tasty Omelet
Curl of Life
Curled Map Parchment
Curly's Chopper
Curmudgeon's Payoff
Currency Wallet
Cursed Eye of Paleth
Curved Basilisk Claw
Curved Orcish Dagger
Curved Raptor Talon
Curved Scimitar
Curved Yellow Bill
Curvewood Dagger
Cushioned Boots
Customer of the Month Coffer Key
Customer Service Care Package
Customer Service Package
Cutlass
Cutthroat's Signet
Cutty's Note
Cutty's Rune
Cycles of Morality
Cyrik's Head
D'Sak's Big Sack
D'Sak's Sack
D'Sak's Sacktastic
D'Sak's Small bag
Dacian Falx
Daewyn's Girdle
Daffodil Bouquet
Dagger of Deals
Dagger of Veiled Shadows
Daggerfang's Daggerfang
Daggerspine Scale
Dal Bloodclaw's Skull
Dalaran Mana Gem
Dalaran Pendant
Dalaran Sewer Key
Dalaran Sharp
Dalaran Status Report
Dalaran Wizard's Robe
Dalin's Heart
Dalson Cabinet Key
Dalson Family Wedding Ring
Dalson Outhouse Key
Dalson's Tears Cauldron Key
Damaged Blue Crystal
Damaged Elemental Bracer
Damaged Locket
Damaged Scimitar
Damaged Undermine Supply Crate
Damaged Undermine Supply Crate
Damaged Undermine Supply Crate
Damp Diary Page (Day 4)
Damp Diary Page (Day 512)
Damp Diary Page (Day 87)
Damp Note
Danath's Copper Coin
Danitha's Satchel
Dargol's Skull
Daring Dirk
Dark Desire
Dark Dwarven Lager
Dark Edge of Insanity
Dark Green Wedding Hanbok
Dark Hearted Hammer
Dark Insight
Dark Iron Ale Mug
Dark Iron Baby Booties
Dark Iron Bar
Dark Iron Bomb
Dark Iron Boots
Dark Iron Bracers
Dark Iron Delight
Dark Iron Destroyer
Dark Iron Fanny Pack
Dark Iron Gauntlets
Dark Iron Helm
Dark Iron Leather
Dark Iron Leggings
Dark Iron Lockbox
Dark Iron Mail
Dark Iron Map
Dark Iron Ordinance
Dark Iron Ore
Dark Iron Ore
Dark Iron Pillow
Dark Iron Plate
Dark Iron Pulverizer
Dark Iron Reaver
Dark Iron Residue
Dark Iron Rifle
Dark Iron Ring
Dark Iron Scraps
Dark Iron Script
Dark Iron Shoulders
Dark Iron Sunderer
Dark Keeper Key
Dark Leather Belt
Dark Leather Boots
Dark Leather Cloak
Dark Leather Gloves
Dark Leather Pants
Dark Leather Shoulders
Dark Leather Tunic
Dark Parchment
Dark Purple Berries
Dark Rune
Dark Silk Shirt
Dark Skeletal Horse
Dark Storm Gauntlets
Dark Whelpling
Darkblade
Darkclaw Bisque
Darkclaw Lobster
Darkhound Blood
Darkhound Hide
Darkmantle Belt
Darkmantle Boots
Darkmantle Bracers
Darkmantle Cap
Darkmantle Gloves
Darkmantle Pants
Darkmantle Spaulders
Darkmantle Tunic
Darkmist Orb
Darkmoon Card: Blue Dragon
Darkmoon Card: Heroism
Darkmoon Card: Maelstrom
Darkmoon Card: Twisting Nether
Darkmoon Dog
Darkmoon Faire Fortune
Darkmoon Flower
Darkmoon Necklace
Darkmoon Ring
Darkmoon Special Reserve
Darkmoon Storage Box
Darkreaver's Head
Darkrune Breastplate
Darkrune Gauntlets
Darkrune Helm
Darkshire Shoulderguards
Darkshore Grouper
Darksoul Breastplate
Darksoul Leggings
Darksoul Shackle
Darksoul Shoulders
Darkspear
Darkspear Advanced Care Package
Darkspear Armsplints
Darkspear Basic Care Package
Darkspear Battle Tabard
Darkspear Boots
Darkspear Cuffs
Darkspear Gumdrop
Darkspear Islands Enriched Ration
Darkspear Islands Field Ration
Darkspear Islands Iron Ration
Darkspear Islands Mageweave Bandage
Darkspear Islands Mark of Honor
Darkspear Islands Runecloth Bandage
Darkspear Islands Silk Bandage
Darkspear Pauldrons
Darkspear Shoes
Darkspear Signet
Darkspear Signet
Darkspear Signet
Darkspear Signet
Darkspear Standard Care Package
Darkspear Troll Mojo
Darkspear Voodoo Seal
Darkspear Voodoo Seal
Darkspear Warding Pendant
Darkspear Warding Pendant
Darkspear Warding Pendant
Darkspear Warding Pendant
Darkstalker Boots
Darkstone Tablet
Darktide Cape
Darkwater Robes
Darkwood Staff
Darnassian Bleu
Darnassus Gift Collection
Darnassus Kimchi Pie
Darnassus Marzipan
Darnassus Pledge Collection
Darthalia's Orders
Darthalia's Sealed Commendation
Dartol's Rod of Transformation
Daryl's Hunting Bow
Daryl's Hunting Rifle
Daryl's Shortsword
Dathrohan's Correspondence
Davil's Libram
Dawn Armor
Dawn Boots, Legs, and Shoulders Set
Dawn Gloves and Belt Set
Dawn Helm and Chestpiece Set
Dawn Treaders
Dawn's Edge
Dawn's Gambit
Dawn's Glow
Dawnbringer Shoulders
Dawnrider's Chestpiece
Dawnwoven Fabric
Dazzling Mithril Rapier
Dead-tooth's Key
Deadly Blunderbuss
Deadly Bronze Poniard
Deadly Poison
Deadly Poison II
Deadly Poison III
Deadly Poison IV
Deadly Poison V
Deadly Scope
Deadly Throwing Axe
Deadman Blade
Deadman Cleaver
Deadman Club
Deadman Dagger
Deadmire's Tooth
Deadskull Shield
Deadwind Cage "Key"
Deadwood Boomstick
Deadwood Headdress Feather
Deadwood Key
Deadwood Ritual Totem
Deadwood Tribal Beads
Death Cap
Death Capsule
Death Lotus
Death's Embrace
Death's Essence
Death's Sting
Deathcharger's Reins
Deathclasp's Pincer
Deathdealer's Boots
Deathdealer's Helm
Deathdealer's Leggings
Deathdealer's Spaulders
Deathdealer's Vest
Deathguard Buckler
Deathguard's Cloak
Deathknell Gift Voucher
Deathmist Belt
Deathmist Bracers
Deathmist Leggings
Deathmist Mantle
Deathmist Mask
Deathmist Robe
Deathmist Sandals
Deathmist Wraps
Deathstalker Report
Deathstalker Shortsword
Deathweed
Deciphered Troll Scroll
Deciphered Warlock Notes
Deckhand's Shirt
Deckswabber's Mitts
Decoded Tablet Transcription
Decoded True Believer Clippings
Decoded Twilight Text
Decoded Twilight Text
Decoded Twilight Text
Decoded Twilight Text
Decoded Twilight Text
Decoded Twilight Text
Decoded Twilight Text
Decomposed Boot
Decrepit Phylactery
Decrypted Letter
Deed to Thandol Span
Deep Fried Candybar
Deep Fried Plantains
Deep River Cloak
Deep Rooted Ring
Deep Woodlands Cloak
Deep-Sea Waders
Deepdive Helmet
Deepfury's Orders
Deepmoss Egg
Deeprock Bracers
Deeprock Salt
Deeprun Rat Kabob
Deepstrider Tumor
Deer Musk
Deerhide Pants
Default Stationery
Defective Samophlange
Defender Axe
Defender of the Barkskin
Defender of the Timbermaw
Defender Spaulders
Defender's Aegis
Defender's Bracers
Defender's Grip Stabilizer
Defender's Leather Armor
Defender's Leather Belt
Defender's Leather Boots
Defender's Leather Gloves
Defender's Leather Helm
Defender's Leather Hood
Defender's Leather Kilt
Defender's Leather Pants
Defender's Leather Tunic
Defensive Magics 101
Defiant Orc Head
Defias Docket
Defias Gunpowder
Defias Mage Ring
Defias Script
Defias Shipping Schedule
Defias Tower Key
Defiler's Advanced Care Package
Defiler's Basic Care Package
Defiler's Chain Girdle
Defiler's Chain Girdle
Defiler's Chain Girdle
Defiler's Chain Girdle
Defiler's Chain Greaves
Defiler's Chain Greaves
Defiler's Chain Greaves
Defiler's Chain Greaves
Defiler's Chain Pauldrons
Defiler's Cloth Boots
Defiler's Cloth Boots
Defiler's Cloth Boots
Defiler's Cloth Boots
Defiler's Cloth Girdle
Defiler's Cloth Girdle
Defiler's Cloth Girdle
Defiler's Cloth Girdle
Defiler's Enriched Ration
Defiler's Epaulets
Defiler's Field Ration
Defiler's Iron Ration
Defiler's Lamellar Girdle
Defiler's Lamellar Girdle
Defiler's Lamellar Girdle
Defiler's Lamellar Girdle
Defiler's Lamellar Greaves
Defiler's Lamellar Greaves
Defiler's Lamellar Greaves
Defiler's Lamellar Greaves
Defiler's Lamellar Spaulders
Defiler's Leather Boots
Defiler's Leather Boots
Defiler's Leather Boots
Defiler's Leather Boots
Defiler's Leather Girdle
Defiler's Leather Girdle
Defiler's Leather Girdle
Defiler's Leather Girdle
Defiler's Leather Shoulders
Defiler's Lizardhide Boots
Defiler's Lizardhide Boots
Defiler's Lizardhide Boots
Defiler's Lizardhide Boots
Defiler's Lizardhide Girdle
Defiler's Lizardhide Girdle
Defiler's Lizardhide Girdle
Defiler's Lizardhide Girdle
Defiler's Lizardhide Shoulders
Defiler's Mageweave Bandage
Defiler's Mail Girdle
Defiler's Mail Girdle
Defiler's Mail Girdle
Defiler's Mail Girdle
Defiler's Mail Greaves
Defiler's Mail Greaves
Defiler's Mail Greaves
Defiler's Mail Greaves
Defiler's Mail Pauldrons
Defiler's Plate Girdle
Defiler's Plate Girdle
Defiler's Plate Girdle
Defiler's Plate Girdle
Defiler's Plate Greaves
Defiler's Plate Greaves
Defiler's Plate Greaves
Defiler's Plate Greaves
Defiler's Plate Spaulders
Defiler's Runecloth Bandage
Defiler's Silk Bandage
Defiler's Standard Care Package
Defiler's Talisman
Defiler's Talisman
Defiler's Talisman
Defiler's Talisman
Deflecting Tower
Deft Stiletto
Deftkin Belt
Deino's Flask
Deliah's Ring
Delicate Arcanite Converter
Delicate Car Parts
Delicate Feather
Delicate Insect Wing
Delicate Ribcage
Delicious Cave Mold
Delivery to Mathias
Demolition Explosives
Demolition Hammer
Demon Box
Demon Dust
Demon Hide Sack
Demon Hunter Blindfold
Demon Kissed Sack
Demon Pick
Demon Scarred Cloak
Demon Summoning Torch
Demon's Blood
Demonbane Blade
Demonhide Bracers
Demonic Energy Crystal Shard
Demonic Figurine
Demonic Gauntlet
Demonic Rune
Demons and You
Demonsage
Denric's Dog Tags
Dense Blasting Powder
Dense Dynamite
Dense Grinding Stone
Dense Runecloth Bandage
Dense Sharpening Stone
Dense Shortbow
Dense Stone
Dense Weightstone
Dented Buckler
Dented Buckler
Dented Crate
Dented Goggles
Dentrium Power Stone
Depleted Crystal Heart
Depleted Crystal Heart
Depleted Essence of Fire
Depleted Essence of Frost
Depleted Eye of Influence
Depleted Ritual Band
Depleted Scythe of Chaos (Devouring)
Depleted Scythe of Chaos (Enthralling)
Depleted Scythe of Chaos (Mischief)
Depleted Scythe of Chaos (Void)
Depleted Thorium Sabatons
Depleted Windstone
Depricated Razor Arrow
Depricated Sharp Arrow
Depricated Whipwood Arrow
Deptecated White Stallion Summoning (Mount)
Deputization Authorization: Ashenvale Mission I
Deputization Authorization: Ashenvale Mission II
Deputization Authorization: Ashenvale Mission III
Deputization Authorization: Ashenvale Mission IV
Deputization Authorization: Ashenvale Mission IX
Deputization Authorization: Ashenvale Mission V
Deputization Authorization: Ashenvale Mission VI
Deputization Authorization: Ashenvale Mission VII
Deputization Authorization: Ashenvale Mission VIII
Deputization Authorization: Ashenvale Mission X
Deputization Authorization: Ashenvale Mission XI
Deputization Authorization: Ashenvale Mission XII
Deputization Authorization: Ashenvale Mission XIII
Deputization Authorization: Ashenvale Mission XIV
Deputization Authorization: Ashenvale Mission XV
Deputization Authorization: Ashenvale Mission XVI
Deputization Authorization: Ashenvale Mission XVII
Deputization Authorization: Ashenvale Mission XVIII
Deputization Authorization: Duskwood Mission I
Deputization Authorization: Duskwood Mission II
Deputization Authorization: Duskwood Mission III
Deputization Authorization: Duskwood Mission IV
Deputization Authorization: Duskwood Mission IX
Deputization Authorization: Duskwood Mission V
Deputization Authorization: Duskwood Mission VI
Deputization Authorization: Duskwood Mission VII
Deputization Authorization: Duskwood Mission VIII
Deputization Authorization: Duskwood Mission X
Deputization Authorization: Duskwood Mission XI
Deputization Authorization: Duskwood Mission XII
Deputization Authorization: Duskwood Mission XIII
Deputization Authorization: Duskwood Mission XIV
Deputization Authorization: Duskwood Mission XV
Deputization Authorization: Duskwood Mission XVI
Deputization Authorization: Duskwood Mission XVII
Deputization Authorization: Duskwood Mission XVIII
Deputization Authorization: Feralas Mission I
Deputization Authorization: Feralas Mission II
Deputization Authorization: Feralas Mission III
Deputization Authorization: Feralas Mission IV
Deputization Authorization: Feralas Mission IX
Deputization Authorization: Feralas Mission V
Deputization Authorization: Feralas Mission VI
Deputization Authorization: Feralas Mission VII
Deputization Authorization: Feralas Mission VIII
Deputization Authorization: Feralas Mission X
Deputization Authorization: Feralas Mission XI
Deputization Authorization: Feralas Mission XII
Deputization Authorization: Feralas Mission XIII
Deputization Authorization: Feralas Mission XIV
Deputization Authorization: Feralas Mission XV
Deputization Authorization: Feralas Mission XVI
Deputization Authorization: Feralas Mission XVII
Deputization Authorization: Feralas Mission XVIII
Deputization Authorization: Hinterlands Mission I
Deputization Authorization: Hinterlands Mission II
Deputization Authorization: Hinterlands Mission III
Deputization Authorization: Hinterlands Mission IV
Deputization Authorization: Hinterlands Mission IX
Deputization Authorization: Hinterlands Mission V
Deputization Authorization: Hinterlands Mission VI
Deputization Authorization: Hinterlands Mission VII
Deputization Authorization: Hinterlands Mission VIII
Deputization Authorization: Hinterlands Mission X
Deputization Authorization: Hinterlands Mission XI
Deputization Authorization: Hinterlands Mission XII
Deputization Authorization: Hinterlands Mission XIII
Deputization Authorization: Hinterlands Mission XIV
Deputization Authorization: Hinterlands Mission XV
Deputization Authorization: Hinterlands Mission XVI
Deputization Authorization: Hinterlands Mission XVII
Deputization Authorization: Hinterlands Mission XVIII
Deputy Chain Coat
Dereks Radish Bag
Desecrated Belt
Desecrated Bindings
Desecrated Boots
Desecrated Bracers
Desecrated Breastplate
Desecrated Circlet
Desecrated Gauntlets
Desecrated Girdle
Desecrated Gloves
Desecrated Handguards
Desecrated Headpiece
Desecrated Helmet
Desecrated Leggings
Desecrated Legguards
Desecrated Legplates
Desecrated Pauldrons
Desecrated Robe
Desecrated Sabatons
Desecrated Sandals
Desecrated Shoulderpads
Desecrated Spaulders
Desecrated Tunic
Desecrated Waistguard
Desecrated Wristguards
Desert Bloom Gloves
Desert Crawler's Claw
Desert Debris
Desert Shoulders
Desert Sonar
Desert Wind Gauntlets
Desertstalkers's Gauntlets
Desolate Band
Desperate Barrier
Destroyed Red Scepter Shard
Detailed Parchment
Determined Band
Deviate Fish
Deviate Hide
Deviate Hide Pack
Deviate Scale
Deviate Scale Belt
Deviate Scale Cloak
Deviate Scale Gloves
Devilsaur Barb
Devilsaur Claws
Devilsaur Claws
Devilsaur Gauntlets
Devilsaur Leather
Devilsaur Leggings
Devlin's Remains
Dewy Lasher Frond
Dezian Queenfish
Diablo Stone
Diablo Stone
Diabolist's Blade
Diamond Hammer
Diamond Runestone
Diary of Weavil
Diemetradon Meat
Diet McWeaksauce
Dig Rat
Dig Rat Stew
Digging Claw
Dillinger's Report
Dim Necrotic Stone
Dim Torch
Dimensional Ripper - Everlook
Dimensional Transporter - Mt. Hyjal
Dinosaur Bone
Diplomatic Satchel
Dire Wolf Fang
Dire Wolf Paw
Direhorn Matriarch's Heart
Dirge's Kickin' Chimaerok Chops
Dirk
Dirt-caked Pendant
Dirt-Heavy Bracers
Dirt-stained Map
Dirt-trodden Boots
Dirtwalker Pendant
Dirtwood Belt
Dirty Blunderbuss
Dirty Knucklebones
Dirty Kodo Scale
Dirty Leather Belt
Dirty Leather Boots
Dirty Leather Bracers
Dirty Leather Gloves
Dirty Leather Pants
Dirty Leather Vest
Dirty Trogg Cloth
Disarming Colloid
Disarming Mixture
Discarded Circlet
Discarded Doll
Discarded Knife
Disciple's Boots
Disciple's Bracers
Disciple's Cloak
Disciple's Gloves
Disciple's Sash
Disciple's Stein
Discolored Beast Heart
Discolored Fang
Discolored Healing Potion
Discolored Worg Heart
Discombobulator Ray
Discordant Bracers
Discreet Envelope
Disease Ward - Fel Ash Experimentation Notes
Diseased Nature Staff
Disengagement Ring
Disgusting Oozeling
Disjointed Shoes
Distant Communication Device
Distilled Demonic Essence
Distilled Firewater
Divination Scryer
Divine Will Boots, Legs, and Shoulders Set
Divine Will Gloves and Belt Set
Divine Will Helm and Chestpiece Set
Divined Scroll
Divining Scroll
Divino-matic Rod
Dizzy's Eye
Document Box
Document Chest
Document from Boomstick Imports
Dogran's Pendant
Dolanaar Delivery
Don Julio's Band
Don Rigoberto's Lost Hat
Don Rodrigo's Band
Doom Weed
Doomcaller's Circlet
Doomcaller's Footwraps
Doomcaller's Mantle
Doomcaller's Robes
Doomcaller's Trousers
Doomrigger's Clasp
Doomsday Flare
Doomulus Prime
Doomwarder Blood
Dormant Heart of the Mountain
Dormant Holy Rune
Dormant Runestone
Dormant Wind Kissed Blade
Double Axe
Double Mail Belt
Double Mail Boots
Double Mail Bracers
Double Mail Coif
Double Mail Gloves
Double Mail Pants
Double Mail Shoulderpads
Double Mail Vest
Double-bladed Axe
Double-layered Gloves
Double-Plated Legplates
Double-Stitched Cloak
Double-Stitched Robes
Double-Stitched Woolen Shoulders
Dowsing Rod
Draco-Incarcinatrix 900
Draconic for Dummies
Draconic for Dummies
Draconic for Dummies
Draconic for Dummies
Draconic for Dummies
Draconic for Dummies
Draconic for Dummies
Draconic for Dummies
Draconic For Dummies: Volume II
Draenethyst Crystal
Draenethyst Crystal
Draenethyst Shard
Draftsman Boots
Dragonbreath Chili
Dragonfire Potion
Dragonflight Leggings
Dragonheart Necklace
Dragonmaw Armaments
Dragonmaw Buckler
Dragonmaw Dispatch
Dragonmaw Shinbone
Dragonmaw War Banner
Dragonscale Breastplate
Dragonscale Gauntlets
Dragonscale Pants
Dragonslayer's Helm
Dragonslayer's Lance
Dragonslayer's Shield
Dragonslayer's Signet
Dragonspine Key
Dragontooth Blade
Drained Crystal Fragment
Drained Vessel
Drake Fang Talisman
Drake Tooth Necklace
Drakefire Amulet
Drakefire Headguard
Dran's Ripple Delivery
Drape of Recovery
Drape of Unyielding Strength
Drape of Vaulted Secrets
Draped Cloak
Draught of Detect Demon
Draught of Detect Lesser Invisibility
Draught of Detect Undead
Draught of Dream Vision
Draught of Greater Water Breathing
Draught of Water Breathing
Draught of Water Walking
Drawing Kit
Dread Mage Hat
Dreadnaught Bracers
Dreadnaught Breastplate
Dreadnaught Gauntlets
Dreadnaught Helmet
Dreadnaught Legplates
Dreadnaught Pauldrons
Dreadnaught Sabatons
Dreadnaught Waistguard
Dream Dust
Dream Emerald
Dream Emerald
Dream Journal
Dream-Infused Dragonscale
Dream-Touched Dragon Egg
Dream-Touched Dragonscale
Dreambough Wand
Dreamengine
Dreamer's Belt
Dreamfoil
Dreamhunter Fang
Dreamjuice
Dreamless Sleep Potion
Dreampearl
Dreampyre Fire
Dreamroot
Dreamscale
Dreamscale Breastplate
Dreamstaff
Dreamstone
Dreamsworn Horn
Dreamwalker Boots
Dreamwalker Girdle
Dreamwalker Handguards
Dreamwalker Headpiece
Dreamwalker Legguards
Dreamwalker Spaulders
Dreamwalker Tunic
Dreamwalker Wristguards
Dreamwatcher Staff
Dreamweave Circlet
Dreamweave Gloves
Dreamweave Vest
Dredge Boots
Dress Shoes
Dried Bat Blood
Dried King Bolete
Dried Scorpid Carapace
Dried Seeds
Driftmire Shield
Driftwood Branch
Driftwood Smasher
Drinking Water Sample
Dripping Spider Mandible
Driving Gloves
Drop of Stolen Life
Drudge Boots
Druidic Amulet
Druidical Remains
Drum of Crude Oil
Dry Branch
Dry Hardened Barnacle
Dry Moss Tunic
Dry Pork Ribs
Dry Salt Lick
Dry Scorpid Eye
Dryad's Wrist Bindings
Dryad's Wrist Bindings
Dryad's Wrist Bindings
Dryleaf Pants
Dryweed Belt
Dudd's Second-Favorite Wand
Dudd's Thinkin' Cap
Duke's Seal
Dull Blade
Dull Drakefire Amulet
Dull Elemental Bracer
Dull Frenzy Scale
Dull Heater Shield
Dull Iron Key
Dull Kodo Tooth
Dull Storm Orb
Dun Morogh Pig Meat
Dun Morogh Treasure Map
Dunes Deck
Dunestalker's Boots
Durability Belt
Durability Boots
Durability Bow
Durability Bracers
Durability Chestpiece
Durability Cloak
Durability Gloves
Durability Hat
Durability Leggings
Durability Shield
Durability Shoulderpads
Durability Staff
Durability Sword
Durable Chain Shoulders
Durable Rod
Durgen Dirgehammer's Head
Durnan's Scalding Mornbrew
Durotar Pig Meat
Durotar Supply and Logistics Tabard
Durotar Tiger Fur
Durotar Treasure Map
Durtfeet Stompers
Dusk Wand
Duskbat Pelt
Duskbat Wing
Duskbat Wing Membrane
Dusksteel Throwing Knife
Duskweed Petal
Duskwing Gloves
Duskwing Mantle
Duskwoven Branch
Dusky Belt
Dusky Boots
Dusky Bracers
Dusky Crab Cakes
Dusky Leather Armor
Dusky Leather Leggings
Dust Devil Debris
Dust of Decay
Dust of Deterioration
Dust-covered Leggings
Dustfall Robes
Dusty Bag
Dusty Mining Gloves
Dwarf Captain's Sword
Dwarf Spine
Dwarven Cloth Britches
Dwarven Defender
Dwarven Fishing Pole
Dwarven Flamestick
Dwarven Guard Cloak
Dwarven Heirloom
Dwarven Homebrew
Dwarven Kite Shield
Dwarven Leather Pants
Dwarven Mild
Dwarven Plate
Dwarven Skull
Dwarven Tinder
Dwarven Tradeskill Signpost
Dwarven Tree Chopper
Dyadic Icon
E.C.A.C.
Eagle Eye
Eagle Owl
Ear of Balgaras
Earth Sapta
Earth Totem
Earth Warder's Gloves
Earth Warder's Vest
Earthcalm Orb
Earthclasp Barrier
Earthen Leather Shoulders
Earthen Leggings
Earthen Rune
Earthen Sigil
Earthen Silk Belt
Earthen Silk Cuffs
Earthen Silk Gloves
Earthen Silk Hood
Earthen Silk Shoulders
Earthen Silk Slippers
Earthen Vest
Earthenweave Boots
Earthenweave Cord
Earthenweave Crown
Earthenweave Cuffs
Earthenweave Gloves
Earthenweave Leggings
Earthenweave Mantle
Earthenweave Vest
Earthpower Vest
Earthroot
Earthshaker
Earthshaker
Earthshatter Boots
Earthshatter Girdle
Earthshatter Handguards
Earthshatter Headpiece
Earthshatter Legguards
Earthshatter Spaulders
Earthshatter Tunic
Earthshatter Wristguards
Earthstone Diamond Pinky Ring
Earthstrike
Earthweave Cloak
Easter Dress
Eastsea Powder Keg
Eau de Mixilpixil
Ebon Hand
Ebon Shiv
Ebonlocke's Response to Solomon
Echeyakee's Hide
Echo of Anastari
Echo of Barthilas
Echo of Dathrohan
Echo of Maleki
Echo of Nerub'enkan
Echo of Ramstein
Echo of Rivendare
Echo of the Alpha
Echo of the Ancestors
Echo of Willey
Ecks'av's Tribal Guardian
Ectoplasmic Distiller
Ectoplasmic Resonator
Edana's Dark Heart
Edge of Oblivion
Edge of the People's Militia
Edge of Winter
Edward's Knife
Efflorescent Robe
Egalin's Grimoire
Egan's Blaster
Egg Crate
Egg Nog
Egg of Hakkar
Eggscilloscope
Eggscilloscope Prototype
Eight of Beasts
Eight of Dunes
Eight of Elementals
Eight of Nightmares
Eight of Plagues
Eight of Portals
Eight of Warlords
Eight of Wilds
Elaadrin Evengale's Silver Coin
Elaborate Parchment
Elastic Wristguards
Eldarath Relic
Eldarathian Tome of Summoning Vol. 1
Elder Crocolisk Skin
Elder Raptor Feathers
Elder's Amber Stave
Elder's Cane
Elder's Moonstone
Elder's Tunic
Elderberry Pie
Elders' Square Postbox Key
Elderwild Construction Hammer
Elderwild Pants
Elderwild Waistcord
Eldritch Shackles
Electrified Dagger
Electropeller
Elegant Cuffs
Elegant Letter
Elegant Scepter
Elegant Shortsword
Elegant Writing Tool
Elemental Air
Elemental Attractor
Elemental Core
Elemental Earth
Elemental Essence
Elemental Fire
Elemental Flux
Elemental Focus Band
Elemental Salve
Elemental Shard Sample
Elemental Sharpening Stone
Elemental Sharpening Stone
Elemental Water
Elementalist's Guard
Elementals Deck
Elementals Deck
Elementium Bar
Elementium Ore
Elite Peacekeeper's Leggings
Elite Shoulders
Elixir of Agility
Elixir of Brute Force
Elixir of Coalesced Regret
Elixir of Cunning
Elixir of Defense
Elixir of Ferocity
Elixir of Fire Power
Elixir of Fortitude
Elixir of Frost Power
Elixir of Giant Growth
Elixir of Greater Agility
Elixir of Greater Defense
Elixir of Greater Fortitude
Elixir of Greater Intellect
Elixir of Greater Spirit
Elixir of Greater Strength
Elixir of Holy Power
Elixir of Insight
Elixir of Intellect
Elixir of Lesser Agility
Elixir of Lesser Defense
Elixir of Lesser Fortitude
Elixir of Lesser Intellect
Elixir of Lesser Spirit
Elixir of Minor Agility
Elixir of Minor Defense
Elixir of Minor Force
Elixir of Minor Fortitude
Elixir of Minor Spirit
Elixir of Minor Strength
Elixir of Nature Power
Elixir of Ogre Strength
Elixir of Pain
Elixir of Sages
Elixir of Shadow Power
Elixir of Spirit
Elixir of Strength
Elixir of Suffering
Elixir of the Grizzly
Elixir of the Mongoose
Elixir of the Owl
Elixir of the Phalanx
Elixir of the Sages
Elixir of the Whale
Elixir of Wicked Regeneration
Elixir of Wisdom
Elling Trias' Copper Coin
Elmpaw's Head
Elunar Belt
Elunar Relic
Elunarian Sphere
Elune Stone
Elune's Candle
Elune's Lantern
Elune's Tear
Elunite Axe
Elunite Cord
Elunite Dagger
Elunite Hammer
Elunite Ore
Elunite Sword
Elura's Medallion
Elven Chain Wristguards
Elven Cup Relic
Elven Gem
Elven Gems
Elven Wand
Elwynn Treasure Map
Embalming Ichor
Ember of Emberseer
Embersilk Stave
Emblem of Blood Magic
Emblem of Dishonor
Emblem of the Violet Eye
Emblem of the Wild Gods
Emblem of the Worldcore
Embossed Leather Boots
Embossed Leather Cloak
Embossed Leather Gloves
Embossed Leather Pants
Embossed Leather Vest
Embroidered Armor
Embroidered Belt
Embroidered Boots
Embroidered Bracers
Embroidered Gloves
Embroidered Hat
Embroidered Leggings
Embroidered Pants
Embroidered Scabbard
Emerald Chip
Emerald Circle
Emerald Dreamcatcher
Emerald Encrusted Chest
Emerald Mist Gauntlets
Emerald Peak Spaulders
Emerald Wardens Chest
Emergency Cache
Emergency Field Cloak
Emil's Brand
Empty Barrel
Empty Blue Waterskin
Empty Brown Waterskin
Empty Canteen
Empty Cleansing Bowl
Empty Cliffspring Falls Sampler
Empty Cursed Ooze Jar
Empty Dalson's Tears Bottle
Empty Dew Gland
Empty Dreadmist Peak Sampler
Empty Felstone Field Bottle
Empty Festive Mug
Empty Festive Mug
Empty Firewater Flask
Empty Fish Bucket
Empty Gahrron's Withering Bottle
Empty Greater Bloodstone
Empty Hip Flask
Empty Leaden Collection Phial
Empty Mana Gem
Empty Mana Jewel
Empty Minor Bloodstone
Empty Phial
Empty Powder Keg
Empty Pure Sample Jar
Empty Red Waterskin
Empty Reliquary
Empty Sampling Tube
Empty Sea Snail Shell
Empty Tainted Ooze Jar
Empty Termite Jar
Empty Thaumaturgy Vessel
Empty Venom Sac
Empty Vial
Empty Vial Labeled #1
Empty Vial Labeled #2
Empty Vial Labeled #3
Empty Vial Labeled #4
Empty Wallet
Empty Water Tube
Empty Water Vial
Empty Waterskin
Empty Worg Pup Cage
Empty Wrapper
Empty Writhing Haunt Bottle
Empyrean Galestrider
Empyrean Greatsword
Empyrean Shoes
Empyrean Treads
Enamelled Broadsword
Encarmine Boots
Encased Corrupt Ooze
Encased Fiery Essence
Enchant 2H Weapon - Agility
Enchant 2H Weapon - Grand Arcanist
Enchant 2H Weapon - Grand Inquisitor
Enchant 2H Weapon - Greater Impact
Enchant 2H Weapon - Impact
Enchant 2H Weapon - Lesser Agility
Enchant 2H Weapon - Lesser Impact
Enchant 2H Weapon - Lesser Intellect
Enchant 2H Weapon - Lesser Spirit
Enchant 2H Weapon - Lesser Strength
Enchant 2H Weapon - Major Intellect
Enchant 2H Weapon - Major Spirit
Enchant 2H Weapon - Mighty Healing Power
Enchant 2H Weapon - Mighty Spell Power
Enchant 2H Weapon - Minor Impact
Enchant 2H Weapon - Spellblasting
Enchant 2H Weapon - Superior Impact
Enchant Boots - Agility
Enchant Boots - Greater Agility
Enchant Boots - Greater Stamina
Enchant Boots - Lesser Agility
Enchant Boots - Lesser Spirit
Enchant Boots - Lesser Stamina
Enchant Boots - Minor Agility
Enchant Boots - Minor Speed
Enchant Boots - Minor Stamina
Enchant Boots - Speed
Enchant Boots - Spirit
Enchant Boots - Stamina
Enchant Bracer - Agility
Enchant Bracer - Agility
Enchant Bracer - Deflection
Enchant Bracer - Greater Agility
Enchant Bracer - Greater Intellect
Enchant Bracer - Greater Spellpower
Enchant Bracer - Greater Spirit
Enchant Bracer - Greater Stamina
Enchant Bracer - Greater Strength
Enchant Bracer - Healing Power
Enchant Bracer - Inferior Stamina
Enchant Bracer - Intellect
Enchant Bracer - Lesser Agility
Enchant Bracer - Lesser Deflection
Enchant Bracer - Lesser Healing Power
Enchant Bracer - Lesser Intellect
Enchant Bracer - Lesser Spirit
Enchant Bracer - Lesser Stamina
Enchant Bracer - Lesser Strength
Enchant Bracer - Mana Regeneration
Enchant Bracer - Minor Agility
Enchant Bracer - Minor Deflect
Enchant Bracer - Minor Healing Power
Enchant Bracer - Minor Intellect
Enchant Bracer - Minor Spirit
Enchant Bracer - Minor Stamina
Enchant Bracer - Minor Strength
Enchant Bracer - Spell Power
Enchant Bracer - Spirit
Enchant Bracer - Stamina
Enchant Bracer - Strength
Enchant Bracer - Superior Agility
Enchant Bracer - Superior Deflection
Enchant Bracer - Superior Intellect
Enchant Bracer - Superior Spirit
Enchant Bracer - Superior Stamina
Enchant Bracer - Superior Strength
Enchant Chest - Absorption
Enchant Chest - Greater Intellect
Enchant Chest - Greater Stamina
Enchant Chest - Greater Stats
Enchant Chest - Inferior Stamina
Enchant Chest - Intellect
Enchant Chest - Lesser Absorption
Enchant Chest - Lesser Intellect
Enchant Chest - Lesser Stamina
Enchant Chest - Lesser Stats
Enchant Chest - Living Stats
Enchant Chest - Major Intellect
Enchant Chest - Major Stamina
Enchant Chest - Minor Absorption
Enchant Chest - Minor Intellect
Enchant Chest - Minor Stats
Enchant Chest - Retricutioner
Enchant Chest - Stamina
Enchant Chest - Stats
Enchant Chest - Superior Intellect
Enchant Chest - Superior Stamina
Enchant Cloak - Agility
Enchant Cloak - Defense
Enchant Cloak - Dodge
Enchant Cloak - Fire Resistance
Enchant Cloak - Greater Defense
Enchant Cloak - Greater Fire Resistance
Enchant Cloak - Greater Nature Resistance
Enchant Cloak - Greater Resistance
Enchant Cloak - Lesser Agility
Enchant Cloak - Lesser Fire Resistance
Enchant Cloak - Lesser Protection
Enchant Cloak - Lesser Shadow Resistance
Enchant Cloak - Minor Agility
Enchant Cloak - Minor Protection
Enchant Cloak - Minor Resistance
Enchant Cloak - Resistance
Enchant Cloak - Stealth
Enchant Cloak - Subtlety
Enchant Cloak - Superior Defense
Enchant Gloves - Advanced Herbalism
Enchant Gloves - Advanced Mining
Enchant Gloves - Advanced Skinning
Enchant Gloves - Agility
Enchant Gloves - Arcane Power
Enchant Gloves - Fire Power
Enchant Gloves - Fishing
Enchant Gloves - Frost Power
Enchant Gloves - Greater Agility
Enchant Gloves - Greater Strength
Enchant Gloves - Healing Power
Enchant Gloves - Herbalism
Enchant Gloves - Holy Power
Enchant Gloves - Lotus Claw
Enchant Gloves - Mining
Enchant Gloves - Minor Haste
Enchant Gloves - Natural Power
Enchant Gloves - Riding Skill
Enchant Gloves - Shadow Power
Enchant Gloves - Skinning
Enchant Gloves - Strength
Enchant Gloves - Superior Agility
Enchant Gloves - Superior Strength
Enchant Gloves - Threat
Enchant Necklace - Agility
Enchant Necklace - Deflection
Enchant Necklace - Healing Power
Enchant Necklace - Spell Power
Enchant Necklace - Strength
Enchant Off-Hand - Excellent Spirit
Enchant Off-Hand - Superior Intellect
Enchant Off-Hand - Wisdom
Enchant Shield - Critical Strike
Enchant Shield - Excellent Stamina
Enchant Shield - Frost Resistance
Enchant Shield - Greater Spirit
Enchant Shield - Greater Stamina
Enchant Shield - Law of Nature
Enchant Shield - Lesser Block
Enchant Shield - Lesser Protection
Enchant Shield - Lesser Spirit
Enchant Shield - Lesser Stamina
Enchant Shield - Minor Stamina
Enchant Shield - Spirit
Enchant Shield - Stamina
Enchant Shield - Superior Spirit
Enchant Weapon - Agility
Enchant Weapon - Crusader
Enchant Weapon - Demonslaying
Enchant Weapon - Dismantle
Enchant Weapon - Fiery Weapon
Enchant Weapon - Grand Crusader
Enchant Weapon - Grand Sorcerer
Enchant Weapon - Greater Striking
Enchant Weapon - Healing Power
Enchant Weapon - Icy Chill
Enchant Weapon - Insight
Enchant Weapon - Lesser Beastslayer
Enchant Weapon - Lesser Elemental Slayer
Enchant Weapon - Lesser Striking
Enchant Weapon - Lifestealing
Enchant Weapon - Mighty Intellect
Enchant Weapon - Mighty Spirit
Enchant Weapon - Minor Beastslayer
Enchant Weapon - Minor Striking
Enchant Weapon - Recovery
Enchant Weapon - Revelation
Enchant Weapon - Spell Power
Enchant Weapon - Strength
Enchant Weapon - Striking
Enchant Weapon - Superior Striking
Enchant Weapon - Unholy Weapon
Enchant Weapon - Winter's Might
Enchanted Agate
Enchanted Azsharite Felbane Dagger
Enchanted Azsharite Felbane Staff
Enchanted Azsharite Felbane Sword
Enchanted Battlehammer
Enchanted Black Dragon Sinew
Enchanted Branch
Enchanted Coral
Enchanted Firebrand
Enchanted Gaea Seeds
Enchanted Gold Bloodrobe
Enchanted Gyrozephyr
Enchanted Harpy Amulet
Enchanted Leather
Enchanted Lute
Enchanted Mageweave Pouch
Enchanted Resonite Crystal
Enchanted Runecloth Bag
Enchanted Scarlet Thread
Enchanted Sea Kelp
Enchanted Sigil: Flowing Waters
Enchanted Sigil: Flowing Waters
Enchanted Sigil: Innovation
Enchanted Sigil: Innovation
Enchanted Silver Ingot
Enchanted South Seas Kelp
Enchanted South Seas Kelp
Enchanted South Seas Kelp
Enchanted Stonecloth Bracers
Enchanted Thorium Bar
Enchanted Thorium Breastplate
Enchanted Thorium Helm
Enchanted Thorium Leggings
Enchanted Thorium Platemail
Enchanted Thorium Platemail
Enchanted Thorium Platemail
Enchanted Water
Enchanter's Cowl
Enchanting Certification
Enchanting Sign
Enclosed Message
Enclosed Message
Enclosed Message
Encoded Fragment
Encroacher's Claim
Encrusted Crystal Fragment
Encrusted Minerals
Encrusted Silithid Object
Encrusted Tail Fin
Encrypted Letter
Encrypted Memorandum
Encrypted Parchment
Encrypted Rune
Encrypted Scroll
Encrypted Sigil
Encrypted Tablet
Encrypted Twilight Text
Enduring Chain Vest
Energized Sparkplug
Enforcer Pauldrons
Engineer's Cloak
Engineer's Hammer
Engineer's Ink
Engineer's Shield 1
Engineer's Shield 2
Engineer's Shield 3
Engineering Certification
Engineering Exchange Ticket
Engineering Sign
Engraved Gold Ring
Engraved Silver Ring
Enhanced Necromancy Staff
Enigma Boots
Enigma Circlet
Enigma Leggings
Enigma Robes
Enigma Shoulderpads
Enormous Ogre Boots
Enraged Idol
Enriched Manna Biscuit
Enriched Seal
Enriched Seal
Enriched Thorium Breastplate
Enriched Thorium Helm
Enriched Thorium Leggings
Ensemble: Al'Aketh Zealot's Garb
Ensemble: Shen'dorei Magister's Garb
Ensemble: Shen'dorei Peacekeeper's Garb
Ensemble: Shen'dorei Skyseer's Garb
Ensemble: Veteran Adventurer's Outdoor Wear
Ensign Cloak
Ensorcelled Parchment
Enthusiastic Wisp
Entomology Starter Kit
Ephemeral Essence
Equipment Stash Key
Eridan's Supplies
Eridan's Vial
Erudite's Amulet
Eruption's Boots, Legs, and Shoulders Set
Eruption's Gloves and Belt Set
Eruption's Helm and Chestpiece Set
Eschewal Greaves
Espadon
Especially Delicious Berries
Essence Bottle
Essence Mango
Essence of Agony
Essence of Air
Essence of Anarchy
Essence of Earth
Essence of Fire
Essence of Hakkar
Essence of Innovation
Essence of Nightlash
Essence of Pain
Essence of the Elements
Essence of the Exile
Essence of the Firelord
Essence of the Pure Flame
Essence of Undeath
Essence of Water
Essence of Xandivious
Essene's Hope
Essene's Necklace
Essene's Note
Essene's Spellbook
Essene's Waterskin
Essential Artificial
Etched Note
Etched Parchment
Etched Phial
Etched Rune
Etched Sigil
Etched Tablet
Eternal Eye
Eternal Quintessence
Eternal Rod
Eternity Cloth
Eternity Pauldrons
Eternium Lockbox
Ethereal Mantle
Ethereal Mist Cape
Ethereal Talisman
Everburning Flame Core
Everfrost Sample
Everglow Lantern
Everglowing Robe
Evergreen Gloves
Evergreen Herb Casing
Evergreen Pouch
Evergreen Shield
Everlasting Silvermoon Shimmerwine
Everlook Delivery Bot
Everlook Pathcarver
Everlook Report
Evermurky
Everwarm Handwraps
Everyday Etiquette
Evil Bat Eye
Evonice's Landin' Pilla
Evoroot
Ex-Commander's Gauntlets
Example Collar
Excavation Cloak
Excavation Rod
Excavation Tools
Excavation Tools
Excavator's Utility Belt
Excelsior Boots
Excitable Slime
Executioner's Key
Executioner's Mace
Executioner's Sword
Executor Staff
Executor's Motivator
Exorcism Censer
Exotic Silk Dress
Expended Apothecary Vial
Expert Campfire Kit
Expert Cookbook
Expert First Aid - Under Wraps
Expert Fishing - The Bass and You
Expired Poison
Expiring Crab Cake
Expiring Crocolisk Steak
Exploding Shot
Explorer's Knapsack
Explorer's Knapsack
Explorer's Knapsack
Explorer's League Dustcover
Explorer's Soul
Explorer's Vest
Explorers' League Cartographer's Kit
Explorers' League Mining Helmet
Explosive Arrow
Explosive Rocket
Explosive Runeshard
Explosive Sheep
Explosive Shell
Explosive Stick of Gann
Exquisite Spices
Extended Annals of Darrowshire
Exterminator's Vest
Extinguished Torch
Extra-Destructive Explosives
Extra-Dimensional Ghost Revealer
Extraordinary Egg
Extravagant Extravaganza Coin
Eye of Bhossca
Eye of Blackhand
Eye of Burning Shadow
Eye of C'Thun
Eye of Diminution
Eye of Drakkisath
Eye of Endless Influence
Eye of Kajal
Eye of Moam
Eye of Mugg
Eye of Paleth
Eye of Sulfuras
Eye of the Dead
Eye of the Emberseer
Eye of the Tempest
Eyepoker
EZ and SAF Field Transporter: Mt. Hyjal
EZ-Splode Blasting Charge
EZ-Thro Bronze Mortar
EZ-Thro Copper Bomb XL
EZ-Thro Dark Bomb
Ez-Thro Dynamite
Ez-Thro Dynamite II
EZ-Thro Field Transporter: Gadgetzan
EZ-Thro Fireproof Fuse
EZ-Thro Grenade
EZ-Thro Magnetic Displacer
EZ-Thro Mana Bomb
EZ-Thro Shell
EZ-Thro Thorium Grenade
EZ-Thro Tru-Trigger
EZ-Thro Wrap
Ezra Grimm's Advertisement
Ezra Grimm's Postbox Key
Fabled Steed
Faction Banner
Faction Banner
Faded Hakkari Cloak
Faded Photograph
Faded Shadowhide Pendant
Fadeleaf
Fading Echo
Faerie Dragon Muisek
Faerie Dragon Muisek Vessel
Faerie Mantle
Faerleia's Shield
Fahrad's Reloading Repeater
Failed Flying Experiment
Failsafe Phylactery
Faint Necrotic Crystal
Faintly Glowing Bone
Faintly Glowing Leather
Faintly Glowing Skull
Faintly Glowing Staff
Faladiel's Heart
Falchion
Falcon's Call
Falconcrest's Head
Fall/Winter Afternoon
Fall/Winter Evening
Fall/Winter Morning
Fall/Winter Night
Fallen Adventurer's Femur
Fallen Dragon's Scepter
Fallen Moonstone
Fallia's Field Report
Falorne's Homemade Tart
False Documents
Falstad Wildhammer's Copper Coin
Familiar Claw
Familiar Fang
Familiar Hide
Familiar Horn
Family Heirloom
Family Records
Fandral Staghelm's Silver Coin
Fandral's Message
Fang of Bhag'thera
Fang of Githyiss
Fang of Korialstrasz
Fang of Vagash
Fangore's Paw
Fantastic Inventions
Faranell's Parcel
Fardel's Head
Farholde Bastion
Farholde Keep Tabard
Farholde Scouting Report
Farmer Dalson's Shotgun
Farmer's Boots
Farmer's Broom
Farmer's Field Boots
Farmers' Mementos
Farraki Papyrus
Farren's Report
Farseer's Forgotten Shield
Fast-growing Flower
Fat Sack of Coins
Fate of Ramaladni
Father Flame
Fathom Core
Faustin's Truth Serum
Feardred's Amulet
Feardred's Cleansed Amulet
Feather Charm
Feather of Jai'vhanel
Feathered Armor
Feathered Arrow
Feathered Boots
Feathered Bracers
Feathered Breastplate
Feathered Charm Necklace
Feathered Leggings
Feathered Mantle
Feathery Wing
Feeble Shortbow
Feeble Sword
Feed Satchel
Fel Ash
Fel Ash Experimentation Notes
Fel Ash Sample
Fel Cape
Fel Cone
Fel Creep
Fel Crystal
Fel Crystal Shard
Fel Elemental Rod
Fel Fire
Fel Hide
Fel Infused Blossom
Fel Iron
Fel Leather
Fel Lifeblood
Fel Moss
Fel Mote
Fel Orb
Fel Salve
Fel Tainted Journal
Fel Tracker Owner's Manual
Fel-Powered Artifact
Fel-Slime Crystal
Fel-Slime Ooze
Fel-Tainted Bear Heart
Fel-Tainted Branch
Fel-Tainted Flesh
Fel-Tainted Giblets
Fel-Tainted Remains
Fel-Tainted Rock
Fel-Touched Flower
Felblood Soul Bag
Felcloth
Felcloth Bag
Felcloth Boots
Felcloth Gloves
Felcloth Hood
Felcloth Pants
Felcloth Robe
Felcloth Shoulders
Felflick's Fire Flicker
Felhas Ruby
Felhound Brain
Felhound Spike
Felhound Tracker Kit
Felhunter Summoning Scroll
Feline Boots, Legs, and Shoulders Set
Feline Gloves and Belt Set
Feline Helm and Chestpiece Set
Felix's Box
Felix's Bucket of Bolts
Felix's Chest
Felnok's Package
Felstalker Hoof
Felstone Field Cauldron Key
Felstone Good Luck Charm
Felvine Seed
Felvine Shard
Felwood Slime Sample
Fen Keeper Robe
Fenris Isle Key
Fenwick's Head
Feral Blade
Feral Bracers
Feral Shoulder Pads
Feral Staff
Feralas Ahi
Feralas Leycryst
Feralas: A History
Feralheart Belt
Feralheart Boots
Feralheart Bracers
Feralheart Cowl
Feralheart Gloves
Feralheart Kilt
Feralheart Spaulders
Feralheart Vest
Fermented Restoration Potion
Fermenter
Fernpulse Jerkin
Ferocious Idol
Ferra's Collar
Fertile Bulb
Fertile Soil Sample
Festival Dress
Festival Dumplings
Festival Firecracker
Festival Lane Postbox Key
Festival Lantern
Festival of Nian Firework
Festival Suit
Festive Black Pant Suit
Festive Blue Pant Suit
Festive Gift
Festive Green Dress
Festive Pink Dress
Festive Purple Dress
Festive Teal Pant Suit
Fetid Skull
Fetish of Chitinous Spikes
Fetish of Hakkar
Fetish of the Sand Reaver
Fey Dragon Scale
Field Accounts of Horde Razings
Field Agent Beverage
Field Guide
Field Guide
Field Marshal's Chain Breastplate
Field Marshal's Chain Helm
Field Marshal's Chain Spaulders
Field Marshal's Coronal
Field Marshal's Coronet
Field Marshal's Dragonhide Breastplate
Field Marshal's Dragonhide Helmet
Field Marshal's Dragonhide Spaulders
Field Marshal's Dreadweave Robe
Field Marshal's Dreadweave Shoulders
Field Marshal's Headdress
Field Marshal's Lamellar Chestplate
Field Marshal's Lamellar Faceguard
Field Marshal's Lamellar Pauldrons
Field Marshal's Leather Chestpiece
Field Marshal's Leather Epaulets
Field Marshal's Leather Mask
Field Marshal's Log
Field Marshal's Log
Field Marshal's Plate Armor
Field Marshal's Plate Helm
Field Marshal's Plate Shoulderguards
Field Marshal's Satin Mantle
Field Marshal's Satin Vestments
Field Marshal's Silk Spaulders
Field Marshal's Silk Vestments
Field Medicine Kit
Field Repair Bot 74A
Field Researcher's Loop
Field Testing Kit
Fiendish Skiv
Fiery Blaze Enchantment
Fiery Chain Girdle
Fiery Chain Shoulders
Fiery Cloak
Fiery Cord
Fiery Core
Fiery Crystal
Fiery Festival Brew
Fiery Flux
Fiery Gland
Fiery Gloves
Fiery Handwraps
Fiery Infernal Core
Fiery Plate Gauntlets
Fiery Sandals
Fiery Slippers
Fiery Waistcord
Fifth Mosh'aru Tablet
Filet o' Flank
Filet of Redgill
Filigreed Flame Circlet
Filigreed Flame Gown
Filigreed Flame Leggings
Filigreed Pearly Circlet
Filigreed Pearly Gown
Filigreed Pearly Leggings
Filigreed Pristine Circlet
Filigreed Pristine Gown
Filigreed Pristine Leggings
Filigreed Shadow Circlet
Filigreed Shadow Gown
Filigreed Shadow Leggings
Filigreed Shining Circlet
Filigreed Shining Gown
Filigreed Shining Leggings
Filigreed Silky Circlet
Filigreed Silky Gown
Filigreed Silky Leggings
Filled Amethyst Phial
Filled Blue Waterskin
Filled Brown Waterskin
Filled Cerulean Vial
Filled Cleansing Bowl
Filled Cliffspring Falls Sampler
Filled Containment Coffer
Filled Crystal Catalyst
Filled Crystal Phial
Filled Cursed Ooze Jar
Filled Dalson's Tears Bottle
Filled Dreadmist Peak Sampler
Filled Egg of Hakkar
Filled Etched Phial
Filled Felstone Field Bottle
Filled Festive Mug
Filled Flasket
Filled Freshwater Phial
Filled Gahrron's Withering Bottle
Filled Hyjal Waterskin
Filled Jade Phial
Filled Pure Sample Jar
Filled Red Waterskin
Filled Soul Gem
Filled Tainted Ooze Jar
Filled Tourmaline Phial
Filled Vessel
Filled Vial Labeled #1
Filled Vial Labeled #2
Filled Vial Labeled #3
Filled Vial Labeled #4
Filled Writhing Haunt Bottle
Fillet of Frenzy
Final Clue to Sander's Treasure
Final Message to the Wildhammer
Fine Aged Cheddar
Fine Cloth Shirt
Fine Crab Chunks
Fine Egg
Fine Gold Thread
Fine Leather Belt
Fine Leather Boots
Fine Leather Cloak
Fine Leather Gloves
Fine Leather Pants
Fine Leather Tunic
Fine Light Crossbow
Fine Longbow
Fine Longsword
Fine Loose Hair
Fine Moonstalker Pelt
Fine Parchment
Fine Pointed Dagger
Fine Sand
Fine Sand
Fine Scimitar
Fine Shortbow
Fine Thread
Finely Crafted Bust
Finely Woven Cloak
Fingerless Gloves
Finscale Soles
Fire Goggles
Fire Hardened Buckler
Fire Hardened Coif
Fire Hardened Gauntlets
Fire Hardened Hauberk
Fire Hardened Leggings
Fire Oil
Fire Opal Necklace
Fire Protection Potion
Fire Resist Leather Gear
Fire Resist Plate Gear
Fire Resist Plate Gear
Fire Sapta
Fire Sword of Crippling
Fire Tar
Fire Totem
Fire-toasted Bun
Firebeard's Head
Firebloom
Firefin Snapper
Firelands Ember
Fireproof Orb
Firestarter Fir
Firestone
Firestorm Totem
Firewalker Boots
Firework Launcher
First Aid Kit
First Mate's Armguards
First Mosh'aru Tablet
First Relic Fragment
First Sergeant's Dragonhide Armguards
First Sergeant's Dragonhide Armguards
First Sergeant's Leather Armguards
First Sergeant's Leather Armguards
First Sergeant's Mail Wristguards
First Sergeant's Mail Wristguards
First Sergeant's Mail Wristguards
First Sergeant's Plate Bracers
First Sergeant's Plate Bracers
First Sergeant's Plate Bracers
First Sergeant's Silk Cuffs
First Sergeant's Silk Cuffs
First Sigil Fragment
Firwillow Wristbands
Fish Bowl
Fish Chunks
Fish Gutter
Fish Oil
Fishbone Toothpick
Fisherman Knife
Fishing Harpoon
Fishing Hut
Fishing Pole
Fishing Rack
Fishing Tournament!
Fishing Tournament!
Fishing Trip
Fishliver Oil
Fishy Bonemeal
Fissure Plant
Fist of Cenarius
Fist of Stone
Fist of the People's Militia
Fist-sized Spinneret
Five of Beasts
Five of Dunes
Five of Elementals
Five of Nightmares
Five of Plagues
Five of Portals
Five of Warlords
Five of Wilds
Fizsprocket's Clipboard
Fizzbolt's Fashionable Fedora
Fizzgrimble's Mysterious Crate
Fizzle Brassbolts' Letter
Fizzle's Claw
Fizzle's Zippy Lighter
Fizzlefuse's Shopping List
Fizzule's Whistle
Fizzy Energy Drink
Fizzy Faire Drink
Flagon of Dwarven Honeymead
Flagongut's Fossil
Flail
Flamberge
Flame Boots
Flame Circlet
Flame Deflector
Flame Gloves
Flame Gown
Flame in a Bottle
Flame Leggings
Flame Mantle of the Dawn
Flame of Darnassus
Flame of Ironforge
Flame of Life
Flame of Orgrimmar
Flame of Stormwind
Flame of the Undercity
Flame of Thunder Bluff
Flame Sash
Flame Seared Signet
Flamescarred Spellbook
Flamestone Cluster
Flanged Mace
Flank au Poivre
Flank of Meat
Flare Gun
Flarecore Gloves
Flarecore Leggings
Flarecore Mantle
Flarecore Robe
Flarecore Wraps
Flaring Baton
Flash Bomb
Flash Bundle
Flash Pellet
Flash Powder
Flash Rifle
Flash Wand
Flask of Big Mojo
Flask of Chromatic Resistance
Flask of Distilled Wisdom
Flask of Forest Mojo
Flask of Mojo
Flask of Mystery Goo
Flask of Natural Accuracy
Flask of Natural Aggression
Flask of Natural Precision
Flask of Natural Swiftness
Flask of Oil
Flask of Petrification
Flask of Stormwind Tawny
Flask of Supreme Power
Flask of the Titans
Flatland Cougar Femur
Flatland Prowler Claw
Flawed Power Stone
Flawless Arcanite Rifle
Flawless Black Dragonscale
Flawless Diamond Solitaire
Flawless Draenethyst Sphere
Flawless Fel Essence (Azshara)
Flawless Fel Essence (Dark Portal)
Flawless Fel Essence (Jaedenar)
Flawless Ivory Tusk
Flax Belt
Flax Boots
Flax Bracers
Flax Gloves
Flax Vest
Flayed Demon Skin
Flayed Demon Skin (old2)
Flecked Raptor Scale
Flesh Eating Worm
Fletcher's Gloves
Flight Log
Flimsy Chain Belt
Flimsy Chain Boots
Flimsy Chain Bracers
Flimsy Chain Cloak
Flimsy Chain Gloves
Flimsy Chain Pants
Flimsy Chain Vest
Flimsy Female Dwarf Mask
Flimsy Female Gnome Mask
Flimsy Female Human Mask
Flimsy Female Night Elf Mask
Flimsy Female Orc Mask
Flimsy Female Tauren Mask
Flimsy Female Troll Mask
Flimsy Female Undead Mask
Flimsy Male Dwarf Mask
Flimsy Male Gnome Mask
Flimsy Male Human Mask
Flimsy Male Night Elf Mask
Flimsy Male Orc Mask
Flimsy Male Tauren Mask
Flimsy Male Troll Mask
Flimsy Male Undead Mask
Flint and Tinder
Flintfire's Shipment
Floppy Goggles
Flowery Lashling Bud
Flowing Tunic
Fluffy Wolf Fur
Fluorescent Green Mechanostrider
Flute of the Ancients
Flute of Xavaric
Flutterfly Dust
Flutterfly Swatter
Flutterfly Swatter
Flying Tiger Goggles
Folded Handkerchief
Folded Parchment
Followup Combat Assignment
Followup Logistics Assignment
Followup Logistics Assignment
Followup Tactical Assignment
Fool's Gold Dust
Fool's Stout
Fool's Stout Report
Footman Tunic
Footpad's Pants
Footpad's Shirt
Footpad's Shoes
Footwraps of the Oracle
For the Light!
Force of the Hippogryph
Force Reactive Disk
Forceful Heavy Armor Kit
Forceful Medium Armor Kit
Forceful Rugged Armor Kit
Forceful Thick Armor Kit
Forcestone Buckler
Foreboding Plans
Foreman Belt
Foreman's Blackjack
Foreman's Crate
Forest Chain
Forest Defender's Axe
Forest Mushroom Cap
Forest Oracle's Cloak
Forest Spider Webbing
Forest Stalker's Bracers
Forest Stalker's Bracers
Forest Stalker's Bracers
Forest Troll Leggings
Forever-Lovely Rose
Forged Delivery Receipt
Forged Scarlet Memorandum
Forged Seal of Ascension
Forged Steel Bars
Forger's Quill
Forgewright's Notes
Forgotten Ashes
Forgotten Loa Idol
Forgotten Trompers
Forked Mudrock Tongue
Forked Tongue
Forlorn Necklace
Formal Dangui
Formal White Shirt
Formula: Brilliant Mana Oil
Formula: Brilliant Wand
Formula: Brilliant Wizard Oil
Formula: Conductive Shield Coating
Formula: Dormant Heart of the Mountain
Formula: Dreambough Wand
Formula: Dreamstaff
Formula: Enchant 2H Weapon - Agility
Formula: Enchant 2H Weapon - Grand Arcanist
Formula: Enchant 2H Weapon - Grand Inquisitor
Formula: Enchant 2H Weapon - Lesser Agility
Formula: Enchant 2H Weapon - Lesser Intellect
Formula: Enchant 2H Weapon - Lesser Spirit
Formula: Enchant 2H Weapon - Lesser Strength
Formula: Enchant 2H Weapon - Major Intellect
Formula: Enchant 2H Weapon - Major Spirit
Formula: Enchant 2H Weapon - Mighty Healing Power
Formula: Enchant 2H Weapon - Mighty Spell Power
Formula: Enchant 2H Weapon - Spellblasting
Formula: Enchant 2H Weapon - Strength
Formula: Enchant 2H Weapon - Superior Impact
Formula: Enchant Boots - Greater Agility
Formula: Enchant Boots - Greater Stamina
Formula: Enchant Boots - Lesser Spirit
Formula: Enchant Boots - Minor Agility
Formula: Enchant Boots - Minor Stamina
Formula: Enchant Boots - Speed
Formula: Enchant Boots - Spirit
Formula: Enchant Bracer - Agility
Formula: Enchant Bracer - Deflection
Formula: Enchant Bracer - Greater Agility
Formula: Enchant Bracer - Greater Intellect
Formula: Enchant Bracer - Greater Spellpower
Formula: Enchant Bracer - Greater Spirit
Formula: Enchant Bracer - Greater Stamina
Formula: Enchant Bracer - Healing
Formula: Enchant Bracer - Lesser Agility
Formula: Enchant Bracer - Lesser Deflection
Formula: Enchant Bracer - Lesser Healing Power
Formula: Enchant Bracer - Lesser Spirit
Formula: Enchant Bracer - Lesser Strength
Formula: Enchant Bracer - Mana Regeneration
Formula: Enchant Bracer - Minor Healing Power
Formula: Enchant Bracer - Minor Intellect
Formula: Enchant Bracer - Minor Spirit
Formula: Enchant Bracer - Minor Strength
Formula: Enchant Bracer - Superior Agility
Formula: Enchant Bracer - Superior Deflection
Formula: Enchant Bracer - Superior Intellect
Formula: Enchant Bracer - Superior Spirit
Formula: Enchant Bracer - Superior Stamina
Formula: Enchant Bracer - Superior Strength
Formula: Enchant Chest - Absorption
Formula: Enchant Chest - Greater Stats
Formula: Enchant Chest - Lesser Intellect
Formula: Enchant Chest - Major Intellect
Formula: Enchant Chest - Major Stamina
Formula: Enchant Chest - Minor Intellect
Formula: Enchant Chest - Retricutioner
Formula: Enchant Cloak - Agility
Formula: Enchant Cloak - Dodge
Formula: Enchant Cloak - Greater Fire Resistance
Formula: Enchant Cloak - Greater Fire Resistance
Formula: Enchant Cloak - Greater Nature Resistance
Formula: Enchant Cloak - Greater Nature Resistance
Formula: Enchant Cloak - Greater Resistance
Formula: Enchant Cloak - Lesser Agility
Formula: Enchant Cloak - Lesser Shadow Resistance
Formula: Enchant Cloak - Minor Agility
Formula: Enchant Cloak - Stealth
Formula: Enchant Cloak - Subtlety
Formula: Enchant Cloak - Superior Defense
Formula: Enchant Gloves - Advanced Herbalism
Formula: Enchant Gloves - Advanced Mining
Formula: Enchant Gloves - Advanced Skinning
Formula: Enchant Gloves - Arcane Power
Formula: Enchant Gloves - Fire Power
Formula: Enchant Gloves - Fishing
Formula: Enchant Gloves - Frost Power
Formula: Enchant Gloves - Greater Agility
Formula: Enchant Gloves - Greater Strength
Formula: Enchant Gloves - Healing Power
Formula: Enchant Gloves - Herbalism
Formula: Enchant Gloves - Holy Power
Formula: Enchant Gloves - Lotus Claw
Formula: Enchant Gloves - Mining
Formula: Enchant Gloves - Natural Power
Formula: Enchant Gloves - Riding Skill
Formula: Enchant Gloves - Shadow Power
Formula: Enchant Gloves - Skinning
Formula: Enchant Gloves - Superior Agility
Formula: Enchant Gloves - Superior Strength
Formula: Enchant Gloves - Threat
Formula: Enchant Necklace - Agility
Formula: Enchant Necklace - Deflection
Formula: Enchant Necklace - Healing Power
Formula: Enchant Necklace - Spell Power
Formula: Enchant Necklace - Strength
Formula: Enchant Off Hand - Excellent Spirit
Formula: Enchant Off Hand - Superior Intellect
Formula: Enchant Off Hand - Wisdom
Formula: Enchant Shield - Critical Strike
Formula: Enchant Shield - Excellent Stamina
Formula: Enchant Shield - Frost Resistance
Formula: Enchant Shield - Greater Stamina
Formula: Enchant Shield - Law of Nature
Formula: Enchant Shield - Lesser Block
Formula: Enchant Shield - Lesser Protection
Formula: Enchant Shield - Stamina
Formula: Enchant Shield - Superior Spirit
Formula: Enchant Weapon - Agility
Formula: Enchant Weapon - Crusader
Formula: Enchant Weapon - Demonslaying
Formula: Enchant Weapon - Dismantle
Formula: Enchant Weapon - Fiery Weapon
Formula: Enchant Weapon - Grand Crusader
Formula: Enchant Weapon - Grand Sorcerer
Formula: Enchant Weapon - Healing Power
Formula: Enchant Weapon - Icy Chill
Formula: Enchant Weapon - Insight
Formula: Enchant Weapon - Lesser Beastslayer
Formula: Enchant Weapon - Lesser Elemental Slayer
Formula: Enchant Weapon - Lifestealing
Formula: Enchant Weapon - Mighty Intellect
Formula: Enchant Weapon - Mighty Spirit
Formula: Enchant Weapon - Minor Beastslayer
Formula: Enchant Weapon - Recovery
Formula: Enchant Weapon - Revelation
Formula: Enchant Weapon - Spell Power
Formula: Enchant Weapon - Strength
Formula: Enchant Weapon - Superior Striking
Formula: Enchant Weapon - Unholy Weapon
Formula: Enchant Weapon - Winter's Might
Formula: Frozen Heart of the Mountain
Formula: Glimmering Staff
Formula: Greater Eternal Wand
Formula: Idol of Swiftness
Formula: Idol of the Dream
Formula: Idol of the Ursine Twins
Formula: Imbue Chest - Minor Spirit
Formula: Imbue Chest - Spirit
Formula: Imbue Cloak - Protection
Formula: Lesser Eternal Wand
Formula: Lesser Mana Oil
Formula: Lesser Wizard Oil
Formula: Libram of Holy Alacrity
Formula: Libram of Infusion
Formula: Libram of Invocation
Formula: Magnificent Trollshine
Formula: Minor Mana Oil
Formula: Minor Wizard Oil
Formula: Molten Heart of the Mountain
Formula: Mystic Mushroom
Formula: Orb of Mystic Insight
Formula: Orb of Souls
Formula: Polished Driftwood Icon
Formula: Powerful Anti-Venom
Formula: Powerful Smelling Salts
Formula: Radiant Staff
Formula: Runed Arcanite Rod
Formula: Scroll of Spatial Mending
Formula: Smoking Heart of the Mountain
Formula: Soulstaff
Formula: Steadfast Libram
Formula: Talons of Wrath
Formula: Tenets of the Silver Hand
Formula: Torch of Light
Formula: Totem of Ancestral Protection
Formula: Totem of Thunder
Formula: Totem of Urgency
Formula: Truesilver Conduit
Formula: Twisted Nether Wand
Formula: Twisting Essence Jar
Formula: Wizard Oil
Forsaken Bastard Sword
Forsaken Dagger
Forsaken Heart
Forsaken Maul
Forsaken Shortsword
Forsaken Stink Bomb Cluster
Fortified Bindings
Fortitude of the Scourge
Fossilized Insect
Foulfur Gloves
Four of Beasts
Four of Dunes
Four of Elementals
Four of Nightmares
Four of Plagues
Four of Portals
Four of Warlords
Four of Wilds
Fourth Mosh'aru Tablet
Fourth Relic Fragment
Fox-Catching Net
Foxtail Ward
Fractured Canine
Fractured Elemental Bracer
Fractured Elemental Shard
Fractured Insignia
Fragile Sprite Darter Egg
Fragment of Air
Fragment of Earth
Fragment of Fire
Fragment of the Dragon's Eye
Fragment of the Firelands
Fragment of the Nightmare's Corruption
Fragment of the Nightmare's Corruption
Fragment of the Nightmare's Corruption
Fragment of the Nightmare's Corruption
Fragment of Water
Fragments of Rok'Alim
Frame of Atiesh
Francisca
Frayed Abomination Stitching
Frayed Aranasi Silk
Frayed Belt
Frayed Bracers
Frayed Cloak
Frayed Gloves
Frayed Pants
Frayed Robe
Frayed Shoes
Frayed Wire
Frazzlespark's Crate
Fredd's Head
Free Action Potion
Free Action Potion
Free Ticket Voucher
Freebooter's Armband
Freedom Walkers
Frenzied Dragonflight Molt
Frenzy Potion
Fresh Apple
Fresh Carcass
Fresh Chum
Fresh Gustberry Bread
Fresh Holly
Fresh Manure
Fresh Pine Needles
Fresh Zhevra Carcass
Freshly Baked Bread
Freshly Baked Pie
Freshly Picked Flowers
Freshly-Squeezed Lemonade
Freshwater Snapper Bait
Freya's Sigil
Friar's Robes of the Light
Friendship Bracelet
Friendship Bread
Frightmaw Hide
Frilled Lichen
Friz's Secret Stash
Frog Leg Stew
From Arcanist to Archmage
From the Desk of Lord Victor Nefarius
Frontier Britches
Frost Leather Cloak
Frost Mantle of the Dawn
Frost Metal Pauldrons
Frost Oil
Frost Protection Potion
Frost Ram
Frost Shock and You
Frost Tiger Blade
Frost Vial
Frost's Whisper Pendant
Frostbit Staff
Frostbite
Frostfall
Frostfire Belt
Frostfire Bindings
Frostfire Circlet
Frostfire Gloves
Frostfire Leggings
Frostfire Ring
Frostfire Robe
Frostfire Sandals
Frostfire Shoulderpads
Frostguard
Frosthowl's Footwarmers
Frostmane Chain Vest
Frostmane Club
Frostmane Hand Axe
Frostmane Leather Vest
Frostmane Shortsword
Frostmane Staff
Frostmaul E'ko
Frostmaul Shards
Frostmaw's Mane
Frostsaber Boots
Frostsaber E'ko
Frostsaber Gloves
Frostsaber Leather
Frostsaber Leggings
Frostsaber Tunic
Frostweave Gloves
Frostweave Pants
Frostweave Robe
Frostweave Tunic
Frostwhisper's Embalming Fluid
Frostwolf Advisor's Cloak
Frostwolf Advisor's Pendant
Frostwolf Assault Orders
Frostwolf Banner
Frostwolf Battle Standard
Frostwolf Battle Tabard
Frostwolf Cloth Belt
Frostwolf Commander's Medal
Frostwolf Hide
Frostwolf Insignia Rank 1
Frostwolf Insignia Rank 2
Frostwolf Insignia Rank 3
Frostwolf Insignia Rank 4
Frostwolf Insignia Rank 5
Frostwolf Insignia Rank 6
Frostwolf Leather Belt
Frostwolf Legionnaire's Cloak
Frostwolf Legionnaire's Pendant
Frostwolf Lieutenant's Medal
Frostwolf Mail Belt
Frostwolf Maps
Frostwolf Muzzle
Frostwolf Plate Belt
Frostwolf Soldier's Medal
Frosty Lashling Bud
Frothing Cord
Frothing Gloves
Frothing Handwraps
Frothing Mug
Frothing Sandals
Frothing Slippers
Frothing Waistcord
Frozen Ectoplasm
Frozen Eggs
Frozen Heart of the Mountain
Frozen Rune
Fruit Platter
Frying Pan
Fuel Regulator Blueprints
Full Blue Waterskin
Full Brown Waterskin
Full Leaden Collection Phial
Full Moonshine
Full Red Waterskin
Fungal Spore Cluster
Fungal Spores
Fur-Lined Shoes
Furbolg Medicine Pouch
Furbolg Medicine Totem
Furen's Favor
Furen's Instructions
Furen's Notes
Furlbrow's Deed
Furlbrow's Pocket Watch
Furred Belt
Furs of the Earthen Ring
Fury of the Forgotten Swarm
Fury of the Land
Fury Ring
Fused Wiring
Gadgetzan Water Co. Care Package
Gadrin's Parchment
Gaea Seed
Gaea's Embrace
Gaea's Scepter
Gaffer Jack
Gahrron's Withering Cauldron Key
Gahz'ridian Detector
Gahz'ridian Ornament
Gahz'rilla's Electrified Scale
Gaily Wrapped Present
Galen's Journal
Galestrider Chick
Galestrider Jerky
Galeswept Forestshroom
Gallan Cuffs
Gallywix's Head
Galvanic Icon
Galvanized Horn
Galvinquam's Belongings
Galvinquam's Drinking Gourd
Gamemaster Hood
Gamemaster's Robe
Gamemaster's Slippers
Gan'zulah's Head
Gandling's Signet Ring
Gardening Gloves
Gardening Pants
Gargantuan Tumor
Garnished Rice Cake
Garona: A Study on Stealth and Treachery
Garrett Family Treasure
Garrick's Head
Garrison Cloak
Gatehouse Shipment
Gatehouse Shipment
Gatekeeper's Key
Gauntlet of Gordok Might
Gauntlets of Annihilation
Gauntlets of Heroism
Gauntlets of Kalimdor
Gauntlets of Steadfast Determination
Gauntlets of The Five Thunders
Gauntlets of the Righteous Champion
Gauntlets of the Sea
Gauntlets of Undead Slaying
Gavel of Infinite Wisdom
Gazlowe's Ledger
Gearforge Girdle
Gelatinous Goo
Gelkis Necromantic Garb
Gem of Anacondra
Gem of Cobrahn
Gem of Pythas
Gem of Serpentis
Gem of the Fifth Khan
Gem of the First Khan
Gem of the Fourth Khan
Gem of the Second Khan
Gem of the Serpent
Gem of the Third Khan
Gem of Trapped Innocents
Gem-studded Leather Belt
Gemeron's Field Report
Gemmed Copper Boots
Gemmed Copper Gauntlets
Gemmed Gloves
Gemstone of Bloodaxe
Gemstone of Smolderthorn
Gemstone of Spirestone
General Drakkisath's Command
General's Ceremonial Plate
General's Chain Girdle
General's Chain Gloves
General's Chain Legguards
General's Chain Sabatons
General's Chain Wristguards
General's Dragonhide Belt
General's Dragonhide Boots
General's Dragonhide Bracers
General's Dragonhide Gloves
General's Dragonhide Leggings
General's Dreadweave Belt
General's Dreadweave Boots
General's Dreadweave Bracers
General's Dreadweave Gloves
General's Dreadweave Pants
General's Leather Armsplints
General's Leather Girdle
General's Leather Legguards
General's Leather Mitts
General's Leather Treads
General's Mail Boots
General's Mail Bracers
General's Mail Gauntlets
General's Mail Leggings
General's Mail Waistband
General's Plate Armguards
General's Plate Boots
General's Plate Gauntlets
General's Plate Girdle
General's Plate Leggings
General's Satin Boots
General's Satin Bracers
General's Satin Cinch
General's Satin Gloves
General's Satin Leggings
General's Silk Boots
General's Silk Cuffs
General's Silk Handguards
General's Silk Sash
General's Silk Trousers
Genesis Boots
Genesis Helm
Genesis Shoulderpads
Genesis Trousers
Genesis Vest
Gently Cursed Bone
Gently Plagued Meat
Gently Shaken Gift
Geologist's Transcription Kit
Geomancer's Rod
Geomancy for Curious Young Wizards
Geomancy: The Stone-Cold Truth
Gerenzo's Mechanical Arm
GG12-082 Cartridge Fuse
Ghansurok Hide Tunic
Ghastly Bow
Ghastly Cloth
Ghost Dye
Ghost Hair Comb
Ghost Hair Thread
Ghost Mushroom
Ghost-o-plasm
Ghostly Bracers
Ghostmaw's Fang
Ghostweave Belt
Ghostweave Boots
Ghostweave Cord
Ghostweave Gloves
Ghostweave Hood
Ghostweave Mantle
Ghostweave Pants
Ghostweave Vest
Ghoul Fang
Ghoul Rib
Giant Clam Meat
Giant Clam Scorcho
Giant Club
Giant Crocolisk Skin
Giant Egg
Giant Mace
Giant Scrambled Eggs
Giant Silver Vein
Giantstone Medallion
Gift of Adoration: Darnassus
Gift of Adoration: Ironforge
Gift of Adoration: Orgrimmar
Gift of Adoration: Stormwind
Gift of Adoration: Thunder Bluff
Gift of Adoration: Undercity
Gift of Arthas
Gift of Friendship: Darnassus
Gift of Friendship: Ironforge
Gift of Friendship: Orgrimmar
Gift of Friendship: Stormwind
Gift of Friendship: Thunder Bluff
Gift of Friendship: Undercity
Gift of Galloping
Gift of Gob
Gilded Cord
Gilded Gloves
Gilded Handwraps
Gilded Plate Belt
Gilded Sandals
Gilded Slippers
Gilded Waistcord
Gimashi's Findings
Gingerbread Cookie
Girdle of Insight
Girdle of Reprisal
Girdle of the Dawn
Girdle of Thero-shan
Gizmo Girdle
Gizzard Gum
Glacial Blade
Glacial Cloak
Glacial Gloves
Glacial Headdress
Glacial Leggings
Glacial Mantle
Glacial Stone
Glacial Vest
Glacial Wrists
Glade Crown
Glade Flower
Glade Viper Venom
Gladius
Glaive
Glaive Thrower Muffler
Gleaming Crescent Necklace
Gleaming Throwing Axe
Glimmer
Glimmerchain Trousers
Glimmering Mithril Insignia
Glimmering Staff
Glinting Steel Dagger
Glistening Frenzy Scale
Glistening Stompers
Glittering Dalaran Relic
Glittering Dust
Glittering Sunstone
Globe of Water
Glommus's Head
Gloom Wand
Gloom Weed
Gloomrise Toxin Sample
Glorious Shoulders
Gloves of Brawn
Gloves of Earthen Power
Gloves of Enforcement
Gloves of Faith
Gloves of Insight
Gloves of Kapelan
Gloves of Meditation
Gloves of Spell Mastery
Gloves of the Dawn
Gloves of the Fallen Prophet
Gloves of the Greatfather
Gloves of the Hidden Temple
Gloves of the Immortal
Gloves of the Messiah
Gloves of the Moon
Gloves of the Pathfinder
Gloves of Undead Cleansing
Glowing Cat Figurine
Glowing Copper Boots
Glowing Crystal
Glowing Crystal Fragment
Glowing Crystal Prison
Glowing Crystal Ring
Glowing Ember
Glowing Eye
Glowing Fragment of Air
Glowing Fragment of Earth
Glowing Fragment of Fire
Glowing Fragment of Water
Glowing Fruit
Glowing Gem
Glowing Hunk of the Beast's Flesh
Glowing Kaleidoscope
Glowing Recall Crystal
Glowing Scorpid Blood
Glowing Scroll of Spatial Mending
Glowing Shadowhide Pendant
Glowing Shard
Glowing Soul Gem
Glowing Wax Stick
Gluth's Missing Collar
Glutton Shackle
Glyph of Azora
Glyph of Deflection
Glyphed Crystal Prism
Glyphed Oaken Branch
Glyphic Letter
Glyphic Memorandum
Glyphic Parchment
Glyphic Scroll
Glyphic Tablet
Glyphs of Calling
Glyphs of Summoning
Gnarled Harpoon
Gnarled Short Staff
Gnarled Staff
Gnarled Wand of Wild Magic
Gnarlpine Fang
Gnarlpine Necklace
Gnarlpine Stash Key
Gnarlpine Totem
Gnawed Bone
Gnawed Horse Skull
Gnawed Skull
Gni'kiv Medallion
Gnoam Sprecklesprocket
Gnoll Blood
Gnoll Crusher Leggings
Gnoll Hide Sack
Gnoll Kindred Bracers
Gnoll Paw
Gnoll Shackles
Gnoll Skin Bandolier
Gnoll Spittle
Gnollblood Robe
Gnollhide Pants
Gnollhide Tunic
Gnome Camera Key
Gnome Engineer Membership Card
Gnome Head on a Stick
Gnome Prize Box
Gnome Race Ticket
Gnome Skull
Gnomeregan Amulet
Gnomeregan Archival Data
Gnomeregan Band
Gnomeregan Fallout
Gnomeregan Gumdrop
Gnomish Alarm-O-Bot
Gnomish Army Knife
Gnomish Battle Chicken
Gnomish Cloaking Device
Gnomish Death Ray
Gnomish Floatation Device
Gnomish Goggles
Gnomish Harm Prevention Belt
Gnomish Inventor Boots
Gnomish Mechanic's Gloves
Gnomish Mind Control Cap
Gnomish Net-o-Matic Projector
Gnomish Poultryizer
Gnomish Rocket Boots
Gnomish Shrink Ray
Gnomish Tools
Gnomish Turban of Psychic Might
Gnomish Universal Remote
Gnomish Water Sinking Device
Gnomish Zapper
Goat Fur Cloak
Goaz Scrolls
Goaz Stone
Goaz Stone
Gobbler's Head
Goblin Bomb Dispenser
Goblin Camera Key
Goblin Construction Helmet
Goblin Degreaser
Goblin Deviled Clams
Goblin Dragon Gun
Goblin Engineer Membership Card
Goblin Fishing Pole
Goblin Igniter
Goblin Jumper Cables
Goblin Jumper Cables XL
Goblin Land Mine
Goblin Mining Helmet
Goblin Mortar
Goblin Prize Box
Goblin Race Ticket
Goblin Rocket Boots
Goblin Rocket Fuel
Goblin Rocket Helmet
Goblin Rumors
Goblin Sapper Charge
Goblin Smasher
Goblin Transponder
Goggles of Gem Hunting
Gold Bar
Gold Coast Water Sample
Gold Dust
Gold Hakkari Bijou
Gold Link Belt
Gold Lion Shield
Gold Militia Boots
Gold Moro'gai Gem
Gold Nugget
Gold Ore
Gold Pickup Schedule
Gold Pirate Earring
Gold Power Core
Gold Ring
Gold Scarab
Gold Slaughter Coin
Gold-capped Troll Tusk
Golden Banana
Golden Cord
Golden Flame
Golden Gloves
Golden Handwraps
Golden Iron Destroyer
Golden Mantle of the Dawn
Golden Pearl
Golden Rod
Golden Sandals
Golden Sansam
Golden Scale Boots
Golden Scale Bracers
Golden Scale Coif
Golden Scale Cuirass
Golden Scale Gauntlets
Golden Scale Gauntlets
Golden Scale Leggings
Golden Scale Shoulders
Golden Skeleton Key
Golden Slippers
Golden Statue
Golden Waistcord
Goldenbark Apple
Goldthorn
Goldthorn Tea
Golem Fitted Pauldrons
Golem Heart
Golem Isospring
Golem Oil
Golem War Cloak
Goliath's Wristguards
Golm Fragment
Gong of Dethmoora
Goo-Covered Demonic Gauntlet
Good Luck Charm
Good Luck Half-Charm
Good Luck Other-Half-Charm
Good Rock
Goodsteel Ledger
Goodsteel's Balanced Flameberge
Gooey Spider Cake
Gooey Spider Leg
Gor'tesh's Lopped Off Head
Gor'tesh's Lopped Off Head
Gordo's Report
Gordok Chew Toy
Gordok Courtyard Key
Gordok Green Grog
Gordok Inner Door Key
Gordok Inner Door Key
Gordok Ogre Suit
Gordok Shackle Key
Gordon's Crate
Gordunni Cobalt
Gordunni Orb
Gordunni Scroll
Goregasher Grips
Goregasher Stompers
Goregasher Support
Goretusk Haunch
Goretusk Liver
Goretusk Liver Pie
Goretusk Snout
Gorewood Bow
Gorilla Fang
Gorishi Queen Brain
Gorishi Queen Lure
Gorishi Scent Gland
Gorishi Sting
Gouging Pick
Gozwin's Mechanic's Log
Graccu's Homemade Meat Pie
Graccu's Mince Meat Fruitcake
Grace of Earth
Grain Shipment Records
Gramma Stonefield's Note
Grand Hippogryph Feather
Grand Lobster Banquet
Grand Marshal's Aegis
Grand Marshal's Battle Hammer
Grand Marshal's Bullseye
Grand Marshal's Claymore
Grand Marshal's Demolisher
Grand Marshal's Dirk
Grand Marshal's Glaive
Grand Marshal's Hand Cannon
Grand Marshal's Handaxe
Grand Marshal's Left Hand Blade
Grand Marshal's Longsword
Grand Marshal's Mageblade
Grand Marshal's Punisher
Grand Marshal's Repeater
Grand Marshal's Right Hand Blade
Grand Marshal's Stave
Grand Marshal's Sunderer
Grand Marshal's Swiftblade
Grand Marshal's Tome of Power
Grand Marshal's Tome of Restoration
Grand Marshal's Warhammer
Granite Grips
Grant's Shield
Grape Manifest
Grappler's Belt
Grasp of the Fallen Emperor
Grasp of the Old God
Grass Clippings
Grassland Sash
Grave Moss
Grave Scepter
Graveyard Echo
Gray Bear Tongue
Gray Dye
Gray Fur Booties
Gray Kodo
Gray Leather Boots
Gray Leather D02 Boots
Gray Leather D02 Bracers
Gray Leather D02 Breastplate
Gray Ram
Gray Sack of Gems
Gray Woolen Robe
Gray Woolen Shirt
Grayscale Bracers
Grayson's Torch
Graystone Bracers
Greasy Tinker's Pants
Great Axe
Great Brown Kodo
Great Goretusk Snout
Great Gray Kodo
Great Horned Owl
Great Rage Potion
Great White Kodo
Greater Adept's Robe
Greater Arcane Elixir
Greater Arcane Protection Potion
Greater Astral Essence
Greater Cleric's Elixir
Greater Darkmoon Prize
Greater Deathstone
Greater Discolored Healing Potion
Greater Dreamless Sleep Potion
Greater Eternal Essence
Greater Eternal Wand
Greater Fire Protection Potion
Greater Firestone
Greater Frenzy Potion
Greater Frost Protection Potion
Greater Healing Potion
Greater Healing Potion
Greater Healing Potion
Greater Healthstone
Greater Healthstone
Greater Healthstone
Greater Holy Protection Potion
Greater Insignia of the Alliance
Greater Insignia of the Horde
Greater Mageblood Elixir
Greater Magic Essence
Greater Magic Wand
Greater Mana Potion
Greater Mark of the Dawn
Greater Mender's Potion
Greater Moonstone
Greater Mystic Essence
Greater Mystic Wand
Greater Nature Protection Potion
Greater Nether Essence
Greater Scarab Coffer Key
Greater Shadow Protection Potion
Greater Soulstone
Greater Spellblasting Potion
Greater Spellstone
Greater Stoneshield Potion
Greatfather's Winter Ale
Greatflank Flayer
Greatstaff of the Necrokhans
Greatsword of Great Pasts
Greaves of Mourning
Greaves of the People's Militia
Green Dragon Orb
Green Dragonscale
Green Dragonscale Breastplate
Green Dragonscale Gauntlets
Green Dragonscale Leggings
Green Dye
Green Firework
Green Firework
Green Garden Tea
Green Hakkari Bijou
Green Helper Box
Green Hills of Stranglethorn
Green Hills of Stranglethorn - Chapter I
Green Hills of Stranglethorn - Chapter II
Green Hills of Stranglethorn - Chapter III
Green Hills of Stranglethorn - Chapter IV
Green Hills of Stranglethorn - Page 1
Green Hills of Stranglethorn - Page 10
Green Hills of Stranglethorn - Page 11
Green Hills of Stranglethorn - Page 14
Green Hills of Stranglethorn - Page 16
Green Hills of Stranglethorn - Page 18
Green Hills of Stranglethorn - Page 20
Green Hills of Stranglethorn - Page 21
Green Hills of Stranglethorn - Page 24
Green Hills of Stranglethorn - Page 25
Green Hills of Stranglethorn - Page 26
Green Hills of Stranglethorn - Page 27
Green Hills of Stranglethorn - Page 4
Green Hills of Stranglethorn - Page 6
Green Hills of Stranglethorn - Page 8
Green Holiday Shirt
Green Iron Boots
Green Iron Bracers
Green Iron Gauntlets
Green Iron Hauberk
Green Iron Helm
Green Iron Leggings
Green Iron Shoulders
Green Kodo
Green Leather Armor
Green Leather Bag
Green Leather Belt
Green Leather Bracers
Green Lens
Green Linen Bracers
Green Linen Shirt
Green Mechanostrider
Green Moro'gai Gem
Green Power Crystal
Green Qiraji Resonating Crystal
Green Ribboned Holiday Gift
Green Ribboned Wrapping Paper
Green Rocket Cluster
Green Sack of Gems
Green Scepter Shard
Green Silk Armor
Green Silk Pack
Green Silken Shoulders
Green Skeletal Horse
Green Skeletal Warhorse
Green Tea Leaf
Green Tinted Goggles
Green Voodoo Feather
Green Wedding Hanbok
Green Whelp Armor
Green Whelp Bracers
Green Whelp Scale
Green Winter Clothes
Green Woolen Bag
Green Woolen Robe
Green Woolen Vest
Greenhammer
Greenhouse
Greenleaf Handwraps
Greenweave Branch
Gregor's Remains
Grelin Whitebeard's Journal
Grelin's Report
Grell Earring
Grenka's Claw
Gri'lek's Blood
Gri'lek's Charm of Might
Gri'lek's Charm of Valor
Grilled King Crawler Legs
Grilled Squid
Grilled Squid
Grim Guzzler Boar
Grim Guzzler Key
Grim Pauldrons
Grime-Encrusted Object
Grime-Encrusted Ring
Grime-Encrusted Salvage
Grimesilt Outhouse Key
Grimm's Premium Tobacco
Grimoire of Blood Boil
Grimoire of Blood Boil II
Grimoire of Blood Boil III
Grimoire of Blood Pact (Rank 1)
Grimoire of Blood Pact (Rank 2)
Grimoire of Blood Pact (Rank 3)
Grimoire of Blood Pact (Rank 4)
Grimoire of Blood Pact (Rank 5)
Grimoire of Burning Spirit
Grimoire of Burning Spirit II
Grimoire of Burning Spirit III
Grimoire of Burning Spirit IV
Grimoire of Consume Shadows (Rank 1)
Grimoire of Consume Shadows (Rank 2)
Grimoire of Consume Shadows (Rank 3)
Grimoire of Consume Shadows (Rank 4)
Grimoire of Consume Shadows (Rank 5)
Grimoire of Consume Shadows (Rank 6)
Grimoire of Corruption
Grimoire of Corruption II
Grimoire of Corruption III
Grimoire of Corruption IV
Grimoire of Corruption VII
Grimoire of Create Bloodstone
Grimoire of Create Bloodstone II
Grimoire of Create Bloodstone III
Grimoire of Create Greater Bloodstone
Grimoire of Create Lesser Bloodstone
Grimoire of Create Soulstone
Grimoire of Create Spellstone
Grimoire of Cripple
Grimoire of Curse of Agony
Grimoire of Curse of Agony II
Grimoire of Curse of Agony III
Grimoire of Curse of Archimonde
Grimoire of Curse of Mannoroth
Grimoire of Curse of Mannoroth II
Grimoire of Curse of Mannoroth III
Grimoire of Curse of Recklessness
Grimoire of Curse of Recklessness II
Grimoire of Curse of Recklessness III
Grimoire of Curse of Sargeras
Grimoire of Curse of Sargeras II
Grimoire of Curse of Sargeras III
Grimoire of Curse of the Elements
Grimoire of Curse of Tongues
Grimoire of Curse of Weakness
Grimoire of Curse of Weakness II
Grimoire of Curse of Weakness III
Grimoire of Curse of Weakness IV
Grimoire of Demon Armor
Grimoire of Demon Armor II
Grimoire of Demon Breath
Grimoire of Demon Skin II
Grimoire of Detect Invisibility
Grimoire of Detect Lesser Invisibility
Grimoire of Devour Magic (Rank 2)
Grimoire of Devour Magic (Rank 3)
Grimoire of Devour Magic (Rank 4)
Grimoire of Doom
Grimoire of Drain Soul
Grimoire of Drain Soul II
Grimoire of Drain Soul III
Grimoire of Enslave Demon
Grimoire of Eye of Kilrogg
Grimoire of Fear
Grimoire of Fear II
Grimoire of Fear III
Grimoire of Fire Shield (Rank 1)
Grimoire of Fire Shield (Rank 2)
Grimoire of Fire Shield (Rank 3)
Grimoire of Fire Shield (Rank 4)
Grimoire of Fire Shield (Rank 5)
Grimoire of Firebolt (Rank 2)
Grimoire of Firebolt (Rank 3)
Grimoire of Firebolt (Rank 4)
Grimoire of Firebolt (Rank 5)
Grimoire of Firebolt (Rank 6)
Grimoire of Firebolt (Rank 7)
Grimoire of Health Funnel
Grimoire of Health Funnel II
Grimoire of Health Funnel III
Grimoire of Health Funnel IV
Grimoire of Hellfire
Grimoire of Holy Ward
Grimoire of Immolate
Grimoire of Immolate II
Grimoire of Immolate III
Grimoire of Immolate IV
Grimoire of Immolate VIII
Grimoire of Inferno
Grimoire of Lash of Pain (Rank 2)
Grimoire of Lash of Pain (Rank 3)
Grimoire of Lash of Pain (Rank 4)
Grimoire of Lash of Pain (Rank 5)
Grimoire of Lash of Pain (Rank 6)
Grimoire of Lesser Invisibility
Grimoire of Life Drain
Grimoire of Life Drain II
Grimoire of Life Drain III
Grimoire of Life Drain IV
Grimoire of Life Tap
Grimoire of Life Tap II
Grimoire of Life Tap III
Grimoire of Mana Funnel
Grimoire of Mind Bomb
Grimoire of Paranoia
Grimoire of Pestilence
Grimoire of Pestilence II
Grimoire of Pestilence III
Grimoire of Phase Shift
Grimoire of Portal of Summoning
Grimoire of Rain of Fire
Grimoire of Rain of Fire II
Grimoire of Ritual of Summoning
Grimoire of Sacrifice (Rank 1)
Grimoire of Sacrifice (Rank 2)
Grimoire of Sacrifice (Rank 3)
Grimoire of Sacrifice (Rank 4)
Grimoire of Sacrifice (Rank 5)
Grimoire of Sacrifice (Rank 6)
Grimoire of Seduction
Grimoire of Sense Demons
Grimoire of Shadow Bolt II
Grimoire of Shadow Bolt III
Grimoire of Shadow Bolt IV
Grimoire of Shadow Bolt V
Grimoire of Shadow Bolt VI
Grimoire of Shadow Bolt X
Grimoire of Shadow Ward
Grimoire of Shadow Ward IV
Grimoire of Siphon Mana
Grimoire of Siphon Mana II
Grimoire of Soothing Kiss (Rank 1)
Grimoire of Soothing Kiss (Rank 2)
Grimoire of Soothing Kiss (Rank 3)
Grimoire of Soothing Kiss (Rank 4)
Grimoire of Soul Funnel
Grimoire of Soul Funnel II
Grimoire of Soul Funnel III
Grimoire of Soul Funnel IV
Grimoire of Spell Lock (Rank 1)
Grimoire of Spell Lock (Rank 2)
Grimoire of Suffering (Rank 1)
Grimoire of Suffering (Rank 2)
Grimoire of Suffering (Rank 3)
Grimoire of Suffering (Rank 4)
Grimoire of Tainted Blood (Rank 1)
Grimoire of Tainted Blood (Rank 2)
Grimoire of Tainted Blood (Rank 3)
Grimoire of Tainted Blood (Rank 4)
Grimoire of Torment (Rank 2)
Grimoire of Torment (Rank 3)
Grimoire of Torment (Rank 4)
Grimoire of Torment (Rank 5)
Grimoire of Torment (Rank 6)
Grimtoll Wristguards
Grimtotem Horn
Grimtotem Naturalist's Tunic
Grimtotem Necklace
Grimtotem Satchel
Grimy Key
Gripsteel Wristguards
Gritroot Staff
Grizzled Bear Heart
Grizzled Mane
Grizzled Scalp
Grizzly Belt
Grizzly Bracers
Grizzly Cape
Grizzly Gloves
Grizzly Slippers
Grizzly Tunic
Grizzwerks Defense Industries Founder's Certificate
Groddoc Liver
Grom'gol Buckler
Grom's Tribute
Gromsblood
Gronok's Key
Grotslab Gloves
Ground Scorpok Assay
Grove Scoundrel's Boots
Grove Scoundrel's Pants
Grove Scoundrel's Shirt
Grunt Axe
Grunt Vest
Grunt's Card
Grunt's Harness
Gryphon Feather Quill
Gryphon Rider's Crop
Gryphon Rider's Leggings
Gryphon Rider's Stormhammer
Gryshka's Letter
Guard's Boots
Guard's Chain Belt
Guard's Chain Helm
Guard's Chain Leggings
Guard's Chain Shirt
Guard's Gloves
Guard's Silvered Chain Helm
Guard's Silvered Chain Leggings
Guard's Silvered Chain Shirt
Guardian Armor
Guardian Belt
Guardian Buckler
Guardian Cloak
Guardian Gloves
Guardian Leather Bracers
Guardian Pants
Guardian Stone
Guardian's Boots, Legs, and Shoulders Set
Guardian's Gloves and Belt Set
Guardian's Helm and Chestpiece Set
Guardian's Maulers
Guardian's Moldy Card
Guardians of Hyjal Tabard
Guerrilla Cleaver
Guide: Aspect of the Hawk VII
Guide: Multi-Shot V
Guide: Serpent Sting IX
Guided Buoyancy Accelerant
Guild Charter
Guild Charter
Guild Tabard
Guild Tabard
Guise of the Devourer
Gunnysack of the Night Watch
Gunther's Spellbook
Gurubashi Coin
Gurubashi Head Collection
Gurubashi Mojo Madness
Guse's Beacon
Gustberry Juice
Gustberry Pie
Guststorm Legguards
Gustweald Cloak
Gutterblade
Gyrochronatom
Gyrofreeze Ice Reflector
Gyromast's Key
Gyromatic Micro-Adjustor
Gyromechanic Gear
Haggard's Axe
Haggard's Dagger
Haggard's Hammer
Haggard's Sword
Hailgiant's Fists
Hailspite Frostmoss
Hailstone Band
Hakkari Blood
Hakkari Coin
Hakkari Summoning Token
Hakkari Urn
Half Pendant of Aquatic Agility
Half Pendant of Aquatic Endurance
Half-Eaten Fish
Halikor's Hoof
Hallow's End Medallion
Hallow's End Pumpkin Treat
Hallowed Brazier
Hallowed Letter
Hallowed Memorandum
Hallowed Relic Charm
Hallowed Rune
Hallowed Scroll
Hallowed Sigil
Hallowed Tablet
Hallowed Wand - Bat
Hallowed Wand - Ghost
Hallowed Wand - Leper Gnome
Hallowed Wand - Ninja
Hallowed Wand - Pirate
Hallowed Wand - Random
Hallowed Wand - Skeleton
Hallowed Wand - Wisp
Hameya's Cloak
Hameya's Key
Hameya's Slayer
Hammer
Hammer of Bestial Fury
Hammer of Expertise
Hammer of the Gathering Storm
Hammer of the Northern Wind
Hammer of the Titans
Hammerfist Gloves
Hammertoe's Amulet
Hand Axe
Hand of Dagun
Hand of Dextren Ward
Hand of Gehennas
Hand of Iruxos
Hand of Lucifron
Hand of Shazzrah
Hand of Sulfuron
Hand-Hewn Buckler
Handbook of Backstab IX
Handbook of Deadly Poison V
Handbook of Feint V
Handcrafted Staff
Handful of Cattails
Handful of Coins
Handful of Complicated Parts
Handful of Copper Bolts
Handful of Dirt
Handful of Oats
Handful of Rose Petals
Handful of Shifting Scales
Handful of Stardust
Handguards of Undead Slaying
Handmade Leather Bag
Handmade Leather Bag
Handmade Woodcraft
Hands of Darkness
Hands of Thero-shan
Handsewn Cloak
Handstitched Leather Belt
Handstitched Leather Boots
Handstitched Leather Bracers
Handstitched Leather Cloak
Handstitched Leather Pants
Handstitched Leather Vest
Handstitched Linen Britches
Handwraps of Undead Slaying
Happy Fun Rock
Hard Boiled Eggs
Hard Gold Boots
Hard Gold Bracers
Hard Gold Coif
Hard Gold Cuirass
Hard Gold Gauntlet
Hard Gold Leggings
Hard Gold Pauldrons
Hard Spider Leg Tip
Hardened Cloak
Hardened Flasket
Hardened Iron Shortsword
Hardened Leather Belt
Hardened Leather Boots
Hardened Leather Bracers
Hardened Leather Gloves
Hardened Leather Helm
Hardened Leather Pants
Hardened Leather Shoulderpads
Hardened Leather Tunic
Hardened Tortoise Shell
Hardened Tumor
Hardpacked Snowball
Hardwood Cudgel
Harlequin Robes
Harmonious Epiphany
Harness: Black Ram
Harness: Blue Ram
Harnessing Shadows
Harpy Bangles
Harpy Claw Ring
Harpy Hide Quiver
Harpy Lieutenant Ring
Harpy Screed
Harpy Skinner
Harpy Wing Clipper
Harvest Boar
Harvest Bread
Harvest Fish
Harvest Fruit
Harvest Nectar
Harvester Gyrostabilizer
Harvester Override Signalcaster
Harvester's Head
Harvester's Pants
Harvester's Pestslayer
Harvester's Robe
Hatched Egg Sac
Hatchet
Hatecrest Naga Scale
Hatefury Claw
Hatefury Horn
Hatescreech's Amulet
Haughty Fellow's Monocle
Haunch of Meat
Haute Club Membership Card
Hawk Owl
Hazecover Boots
Hazza'rah's Charm of Destruction
Hazza'rah's Charm of Healing
Hazza'rah's Charm of Magic
Hazza'rah's Dream Thread
Head of Alexi Barov
Head of Argelmach
Head of Arugal
Head of Balnazzar
Head of Bangalash
Head of Baron Rivendare
Head of Baron Vardus
Head of Bazil Thredd
Head of Deepfury
Head of Gath'Ilzogg
Head of Grimson
Head of Instructor Razuvious
Head of Instructor Razuvious DEP
Head of Jammal'an
Head of Kelris
Head of Krom'zar
Head of Lathoric the Black
Head of Magus Rimtori
Head of Nagaz
Head of Nefarian
Head of Nefarian
Head of Onyxia
Head of Onyxia
Head of Ossirian the Unscarred
Head of Overseer Maltorius
Head of Ramstein the Gorger
Head of Rend Blackhand
Head of Rend Blackhand
Head of Rend Blackhand
Head of Scaldaron
Head of Scaldaron
Head of Targorr
Head of the Baron
Head of the Broodlord Lashlayer
Head of the Obliterator
Head of Urs'anah
Head of VanCleef
Head of Varrox Bleakhoof
Head of Weldon Barov
Head of Zarmok
Head Scratcher's Scratchers
Headdress of the Damned
Headhunter's Head
Headmaster's Records
Healer's Staff
Healing Herb
Healing Potion
Healing Stream Totem Scroll
Healthstone
Healthstone
Healthstone
Healthy Courser Gland
Healthy Dragon Scale
Heart Candy
Heart Candy
Heart Candy
Heart Candy
Heart Candy
Heart Candy
Heart Candy
Heart Candy
Heart of Ados
Heart of Anub'Rekhan
Heart of Fire
Heart of Flame
Heart of Golm
Heart of Hakkar
Heart of Isha Awak
Heart of Modr
Heart of Mokk
Heart of Neru
Heart of Obsidion
Heart of the Obliterator
Heart of the Scale
Heart of the Wild
Heart of Vek'zol
Heart of Zeal
Hearthstone
Heartseeker
Heartswood
Heartswood Core
Hearty Stew
Heated Ancient Blade
Heated Ancient Blade
Heathen's Brand
Heathen's Brand
Heathen's Brand
Heavehammer
Heaven Peach
Heavy Armor Kit
Heavy Blasting Powder
Heavy Bronze Lockbox
Heavy Bronze Lotterybox
Heavy Bronze Mace
Heavy Brown Bag
Heavy Copper Broadsword
Heavy Copper Maul
Heavy Cord Bracers
Heavy Crate
Heavy Crate
Heavy Crocolisk Stew
Heavy Crossbow
Heavy Dalaran Relic
Heavy Dark Iron Ring
Heavy Dark Iron Ring
Heavy Dynamite
Heavy Earthen Gloves
Heavy Flint Axe
Heavy Grinding Stone
Heavy Hammer
Heavy Hide
Heavy Iron Lotterybox
Heavy Junkbox
Heavy Kodo Meat
Heavy Kodo Stew
Heavy Leaden Collection Phial
Heavy Leather
Heavy Leather Ammo Pouch
Heavy Leather Ball
Heavy Linen Bandage
Heavy Linen Gloves
Heavy Mageweave Bandage
Heavy Mithril Axe
Heavy Mithril Boots
Heavy Mithril Breastplate
Heavy Mithril Gauntlet
Heavy Mithril Helm
Heavy Mithril Lotterybox
Heavy Mithril Pants
Heavy Mithril Shoulder
Heavy Notched Belt
Heavy Obsidian Belt
Heavy Parchment
Heavy Pavise
Heavy Quiver
Heavy Recurve Bow
Heavy Runecloth Bandage
Heavy Runed Cloak
Heavy Scorpid Belt
Heavy Scorpid Boots
Heavy Scorpid Bracers
Heavy Scorpid Gauntlet
Heavy Scorpid Helm
Heavy Scorpid Leg
Heavy Scorpid Leggings
Heavy Scorpid Scale
Heavy Scorpid Shoulders
Heavy Scorpid Vest
Heavy Sharpening Stone
Heavy Shot
Heavy Silithid Carapace
Heavy Silithid Husk
Heavy Silk Bandage
Heavy Silken Thread
Heavy Spear
Heavy Spiked Mace
Heavy Stock
Heavy Stone
Heavy Thorium Bar
Heavy Thorium Gauntlets
Heavy Thorium Ore
Heavy Throwing Dagger
Heavy Timbermaw Belt
Heavy Timbermaw Boots
Heavy War Staff
Heavy Weave Armor
Heavy Weave Belt
Heavy Weave Bracers
Heavy Weave Gloves
Heavy Weave Pants
Heavy Weave Shoes
Heavy Weightstone
Heavy Wool Bandage
Heavy Woolen Cloak
Heavy Woolen Gloves
Heavy Woolen Pants
Hedgeseed Gauntlets
Hefty Sack of Coins
Hefty War Axe
Heirloom Axe
Heirloom Dagger
Heirloom Hammer
Heirloom Sword
Helcular's Rod
Helendis Riverhorn's Letter
Hellion Boots
Helm of Fire
Helm of Heroism
Helm of Latent Power
Helm of the Great Chief
Helm of the Pathfinder
Helping Hand
Helping Hand
Henrig Lonebrow's Journal
Herak's Head
Herb Baked Egg
Herb Pouch
Herbal Soil Poultice
Herbalist's Gloves
Hermit's Pauldron
Hero's Brand
Heroic Commendation Medal
Hetaera's Beaten Head
Hetaera's Blood
Hetaera's Bloodied Head
Hetaera's Bruised Head
Hexed Bracers
Hexed Pendant
Hexx's Key
Hezrul's Head
Hi-Explosive Bomb
Hi-Impact Mithril Slugs
Hibernal Sphere
Hibernation Crystal
Hickory Pipe
Hickory Shortbow
Hidden Bundle
Hide of the Wild
High Apothecary Cloak
High Councillor's Robe
High Councillor's Scepter
High Order Pendant
High Potency Radioactive Fallout
High Robe of the Adjudicator
High Test Eternium Fishing Line
High Tinker Mekkatorque's Silver Coin
High Warlord's Battle Axe
High Warlord's Battle Mace
High Warlord's Blade
High Warlord's Bludgeon
High Warlord's Cleaver
High Warlord's Crossbow
High Warlord's Destroyer
High Warlord's Greatsword
High Warlord's Left Claw
High Warlord's Pig Sticker
High Warlord's Pulverizer
High Warlord's Quickblade
High Warlord's Razor
High Warlord's Recurve
High Warlord's Right Claw
High Warlord's Shield Wall
High Warlord's Spellblade
High Warlord's Street Sweeper
High Warlord's Tome of Destruction
High Warlord's Tome of Mending
High Warlord's War Staff
Highborne Memory Crystal
Highborne Relic
Highborne Research Tablet
Highborne Star
Highborne Treasure Fragment
Highfeather Bangle
Highland Bow
Highland Raptor Eye
Highlander Gloves
Highlander's Chain Girdle
Highlander's Chain Girdle
Highlander's Chain Girdle
Highlander's Chain Girdle
Highlander's Chain Greaves
Highlander's Chain Greaves
Highlander's Chain Greaves
Highlander's Chain Greaves
Highlander's Chain Pauldrons
Highlander's Chain Vest
Highlander's Cloth Boots
Highlander's Cloth Boots
Highlander's Cloth Boots
Highlander's Cloth Boots
Highlander's Cloth Girdle
Highlander's Cloth Girdle
Highlander's Cloth Girdle
Highlander's Cloth Girdle
Highlander's Enriched Ration
Highlander's Epaulets
Highlander's Field Ration
Highlander's Iron Ration
Highlander's Lamellar Girdle
Highlander's Lamellar Girdle
Highlander's Lamellar Girdle
Highlander's Lamellar Girdle
Highlander's Lamellar Greaves
Highlander's Lamellar Greaves
Highlander's Lamellar Greaves
Highlander's Lamellar Greaves
Highlander's Lamellar Spaulders
Highlander's Leather Boots
Highlander's Leather Boots
Highlander's Leather Boots
Highlander's Leather Boots
Highlander's Leather Girdle
Highlander's Leather Girdle
Highlander's Leather Girdle
Highlander's Leather Girdle
Highlander's Leather Shoulders
Highlander's Lizardhide Boots
Highlander's Lizardhide Boots
Highlander's Lizardhide Boots
Highlander's Lizardhide Boots
Highlander's Lizardhide Girdle
Highlander's Lizardhide Girdle
Highlander's Lizardhide Girdle
Highlander's Lizardhide Girdle
Highlander's Lizardhide Shoulders
Highlander's Mageweave Bandage
Highlander's Mail Girdle
Highlander's Mail Girdle
Highlander's Mail Girdle
Highlander's Mail Girdle
Highlander's Mail Greaves
Highlander's Mail Greaves
Highlander's Mail Greaves
Highlander's Mail Greaves
Highlander's Mail Pauldrons
Highlander's Plate Girdle
Highlander's Plate Girdle
Highlander's Plate Girdle
Highlander's Plate Girdle
Highlander's Plate Greaves
Highlander's Plate Greaves
Highlander's Plate Greaves
Highlander's Plate Greaves
Highlander's Plate Spaulders
Highlander's Runecloth Bandage
Highlander's Silk Bandage
Highlands Defender's Shield
Highlands Mail Legguards
Highly Toxic Strain
Highperch Venom Sac
Highperch Wyvern Egg
Hiking Boots
Hilary's Necklace
Hildelve's Journal
Hillman's Belt
Hillman's Cloak
Hillman's Leather Boots
Hillman's Leather Gloves
Hillman's Leather Vest
Hillman's Shoulders
Hillsbrad Human Bones
Hillsbrad Human Skull
Hillsbrad Town Registry
Hillsbrad Treasure Map
Hinott's Oil
Hinterlands Honey Ripple
Hinterlands Leycryst
Hippogryph Down
Hippogryph Egg
Hippogryph Flank
Hippogryph Hatchling
Hippogryph Hide Boots
Hippogryph Muisek
Hippogryph Muisek Vessel
Hirzek's Staff
Hive Defiler Wristguards
Hive Thistle
Hive Tunneler's Boots
Hive Wall Sample
Hive'Ashi Dossier
Hive'Ashi Rubbing
Hive'Ashi Scout Report
Hive'Ashi Silithid Brain
Hive'Regal Dossier
Hive'Regal Rubbing
Hive'Regal Scout Report
Hive'Regal Silithid Brain
Hive'Zora Dossier
Hive'Zora Rubbing
Hive'Zora Scout Orders
Hive'Zora Scout Report
Hive'Zora Silithid Brain
Hivethrasher's Boots
Hivethrasher's Claws
Hivethrasher's Girdle
Hoard of the Black Dragonflight
Hoarder's Foot
Hol'anyee's Big Book of Big Lizards
Holiday Cheesewheel
Holiday Spices
Holiday Spirits
Hollee's Note
Hollow Emblem
Hollow Vulture Bone
Hollow Wing Bone
Holstered Replica Ironforge Air Rifle
Holy Arrow
Holy Bologna: What the Light Won't Tell You
Holy Candle
Holy Hand Grenade of Alterac
Holy Mightstone
Holy Protection Potion
Holy Relic Shard
Holy Relic Water
Holy Salts
Holy Spring Water
Homemade Bread
Homemade Cherry Pie
Homestitched Robe
Honed Greathammer
Honor Guard's Plate
Honorary Picks
Honorbound Cloak
Honorguard Chestpiece
Hooded Cowl
Hoodoo Hex
Hoof of Lakota'mani
Hoof-Holstered Blade
Hoof-Shaped Foot Pedal
Hook Dagger
Hook of the Master Angler
Hoop Earring
Hops
Horde Battle Standard
Horde Commendation Signet
Horde Flag
Horde Gift Collection
Horde Warbanner
Horn of Arra'chea
Horn of Awakening
Horn of Echeyakee
Horn of Hatetalon
Horn of the Arctic Wolf
Horn of the Black War Wolf
Horn of the Black Wolf
Horn of the Brown Wolf
Horn of the Dire Wolf
Horn of the Frostwolf Howler
Horn of the Gray Wolf
Horn of the Red Wolf
Horn of the Red Wolf
Horn of the Skeletal Mount
Horn of the Swift Brown Wolf
Horn of the Swift Gray Wolf
Horn of the Swift Timber Wolf
Horn of the Timber Wolf
Horn of the Winter Wolf
Horn of Ve'han
Horn of Vorlus
Horn of Xelthos
Horn Ring
Hornbeam Heft
Hornbeam Seed
Horns of Nez'ra
Hornwood Recurve Bow
Horrible Rootcore
Hot Lion Chops
Hot Smoked Bass
Hot Spices
Hot Tip
Hot Wolf Ribs
Hound Jawbone
Hourglass Sand
House Prop
How to Make Friend
Howin's Missive
Howlhide Vest
Howling Idol
Huge Brown Sack
Huge Emerald
Huge Feather
Huge Gnoll Claw
Huge Quartz Gem
Huge Thorium Battleaxe
Huge Venom Sac
Huhuran's Stinger
Human Bone Chip
Human Head of Ras Frostwhisper
Human Orphan Whistle
Humbert's Sword
Humming Recall Crystal
Humongous Crystal
Humongous Crystal
Hunt Tracker Blade
Hunter's Boomstick
Hunter's Cord
Hunter's Insignia Medal
Hunter's Simple Cloak
Hunting Ammo Sack
Hunting Belt
Hunting Boots
Hunting Bracers
Hunting Cloak
Hunting Gear
Hunting Knife
Hunting Net
Hunting Quiver
Hunting Rifle
Hunting Satchel
Huntress' Kite Shield
Huntsman Malkhor's Bones
Huntsman Malkhor's Skull
Hurley's Felling Axe
Husk Fragment
Husk of the Old God
Hyacinth Mushroom
Hybrid Haunch
Hydraulic Truesilver Strut
Hydrospawn Essence
Hyjal Berries
Hyjal Nectar
Hyjal Owl Egg
Hyjal Owl Feather
Hyjal Postal Satchel
Hyjal Silphium
Hyjal Summit Trash Weapon
Hyjal Venison Cut
Hyjal's Wisdom
Hyper Deluxe Sniper Rifle Mk XVII
Hyper-Radiant Flame Reflector
Hypercapacitor Gizmo
Hyperconductive Arcano-Filament
Hyperion Armor
Hypnotic Crystal
I'lalai Fetish
Ice Barbed Spear
Ice Cold Milk
Ice Deflector
Ice Guard
Ice Thistle E'ko
Ice Threaded Arrow
Ice Threaded Bullet
Ice-covered Bracers
Icebane Bracers
Icebane Breastplate
Icebane Gauntlets
Icebane Helmet
Icebane Leggings
Icebane Pauldrons
Icecap
Iceclaw Bear Pendant
Icefury Wand
Ichman's Beacon
Ichor of Undeath
Ichor Spitter
Ichthyan Icon
Icicle Rod
Icy Blue Mechanostrider Mod A
Icy Cloak
Icy Scale Bracers
Icy Scale Breastplate
Icy Scale Coif
Icy Scale Gauntlets
Icy Scale Leggings
Icy Scale Spaulders
Idol of Death
Idol of Health
Idol of Life
Idol of Longevity
Idol of Night
Idol of Rebirth
Idol of Shifting Tides
Idol of Strife
Idol of Swiftness
Idol of Synthesis
Idol of the Dream
Idol of the Heckler
Idol of the Huntress
Idol of the Moon
Idol of the Raging Shambler
Idol of the Sage
Idol of the Sun
Idol of the Ursine Twins
Idol of the Wild
Idol of Ursine Rage
Idol of War
If You Give a Crusader an Enchant
Ignition Key
Ilkrud Magthrull's Tome
Illegible Dogtags
Illusion Dust
Imbel Essence
Imbued Essence of Fire
Imbued Essence of Frost
Imbued Skeletal Fragments
Imbued Tears
Imbued Vial
Immaculate Letter
Immature Venom Sac
Immoveable Boots, Legs, and Shoulders Set
Immoveable Gloves and Belt Set
Immoveable Helm and Chestpiece Set
Imp in a Jar
Imp Summoning Scroll
Impact's Boots, Legs, and Shoulders Set
Impact's Gloves and Belt Set
Impact's Helm and Chestpiece Set
Imperfect Draenethyst Fragment
Imperial Plate Belt
Imperial Plate Boots
Imperial Plate Bracers
Imperial Plate Chest
Imperial Plate Gauntlets
Imperial Plate Helm
Imperial Plate Leggings
Imperial Plate Shoulders
Imperial Qiraji Armaments
Imperial Qiraji Regalia
Imperial Red Scepter
Important Blackrock Documents
Impounded Goods
Impractical Headwarmer
Imprisoned Doomguard
Imprisoned Felhound Spirit
Imprisoned Infernal Spirit
Improved Concoction of Cleansing
Incantations from the Nether
Incendia Agave
Incendia Powder
Incendicite of Incendius
Incendicite Ore
Incendosaur Scale
Incendrites
Incense Candle
Incinerator's Boots
Incomplete Banner of Provocation
Indari's Offering
Index Esoteria
Indurium Flake
Indurium Ore
Inert Phylactery
Inert Potion
Inert Scourgestone
Infantry Belt
Infantry Boots
Infantry Bracers
Infantry Cloak
Infantry Gauntlets
Inferior Tomahawk
Infernal Chain Link
Infernal Lasso
Infernal Lasso
Infernal Orb
Infernal Stone
Inferno Cloak
Inferno Gloves
Inferno Robe
Infus Emerald
Infused Burning Gem
Ingenious Toy
Ingenious Toy
Inigo's Copper Coin
Initiate's Seal of the Dawn
Initiate's Seal of the Dawn
Initiate's Seal of the Dawn
Initiate's Signet of Brilliance
Initiate's Signet of Ferocity
Initiate's Signet of Resolve
Initiate's Signet of Vigilance
Inlaid Mithril Cylinder
Inlaid Thorium Hammer
Insane Scribbles
Inscribed Bark
Inscribed Kodo Leather
Inscribed Kodo Leather
Inscribed Kodo Leather
Inscribed Kodo Leather
Inscribed Leather Spaulders
Insect Analysis Report
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Alliance
Insignia of the Black Guard
Insignia of the Crusade
Insignia of the Dawn
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Insignia of the Horde
Inspiring Chestplate
Instant Poison
Instant Poison II
Instant Poison III
Instant Poison IV
Instant Poison V
Instant Poison VI
Instant Toxin
Insulated Sage Gloves
Insurgent's Band
Insurgent's Band
Insurgent's Band
Insurgent's Band
Intact Basilisk Spine
Intact Elemental Bracer
Intact Elemental Core
Intact Limbs
Intact Makrura Eye
Intact Owl Body
Intact Raptor Hide
Intact Raptor Horn
Intact Silithid Carapace
Intact Tallstrider Beak
Intelligence Report: Agol'watha
Intelligence Report: Forest Song
Intelligence Report: Oneiros
Intelligence Report: Rotting Orchard
Intelligence Report: Ruins of Ravenwind
Intelligence Report: Satyrnaar
Intelligence Report: Shaol'watha
Intelligence Report: Skulk Rock
Intelligence Report: Twin Colossals
Intelligence Report: Vul'gol Ogre Mound
Intelligence Report: Warsong Lumber Camp
Intelligence Report: Yorgen Farmstead
Intercepted Shipment
Interlaced Belt
Interlaced Boots
Interlaced Bracers
Interlaced Cloak
Interlaced Cowl
Interlaced Gloves
Interlaced Pants
Interlaced Shoulderpads
Interlaced Vest
Internal Warrior Equipment Kit L25
Internal Warrior Equipment Kit L30
Intrepid Shortsword
Intrepid Strongbox Key
Intricate Bauble
Intricate Filigree
Invader's Mace
Invader's Scourgestone
Inventor's League Ring
Invisibility Liquor
Invisibility Potion
Invisibility Potion
Invoker's Cord
Invoker's Mantle
Invulnerable Mail
Ira's Dagger
Iridescent Hammer
Iridescent Insect Carapace
Iridescent Pearl
Iridescent Sprite Darter Wing
Iron Bar
Iron Bound Trunk
Iron Buckle
Iron Counterweight
Iron Fists
Iron Grenade
Iron Lockbox
Iron Lotterybox
Iron Morningstar
Iron Ore
Iron Oven
Iron Pike
Iron Pommel
Iron Rivet
Iron Shaft
Iron Shield Spike
Iron Star
Iron Strut
Ironband's Progress Report
Ironbark Shield
Ironbark Staff
Ironbark Staff
Ironbound Locked Chest
Irondeep Supplies
Ironfeather
Ironfeather Breastplate
Ironfeather Leggings
Ironfeather Shoulders
Ironfel
Ironforge Agent's Gloves
Ironforge Breastplate
Ironforge Chain
Ironforge Gauntlets
Ironforge Gift Collection
Ironforge Guard's Card
Ironforge Memorial Ring
Ironforge Mint
Ironforge Pledge Collection
Ironfur Liver
Ironheart Chain
Ironheel Boots
Ironpatch Blade
Ironplate Buckler
Irontree Heart
Ironweb Spider Silk
Ironwood Blade
Ironwood Destroyer
Ironwood Maul
Ironwood Seed
Ironwrought Bracers
Irradiated Leather Scraps
Isaac's Heart
Ishamuhale's Fang
Ivar's Head
Iverron's Antidote
Ivory Band
Ivory Boar Tusk
Ivory Scarab
Ivy Cuffs
Ivy Orb
Ivy-weave Bracers
J'eevee's Jar
Jackseed Belt
Jade
Jade Phial
Jade Serpentblade
Jadefinger Baton
Jadefire Belt
Jadefire Felbind
Jademoon Orb
Jadespine Basilisk Scale
Jael'marin's Studies of the Arcane
Jagged Arrow
Jagged Axe
Jagged Chain Vest
Jagged Dagger
Jagged Obsidian Shield
Jagged Orcish Sword
Jagged Piece of Stone
Jailer's Discarded Chain
Jaina's Autograph
Jaina's Signet Ring
Jambiya
James' Key
Jameson's Backup Sword
Jameson's Training Sword
Jang'thraze the Protector
Jangdor's Handcrafted Boots
Jangdor's Handcrafted Gloves
Jangdor's Handcrafted Tunic
Jangdor's Letter
Jangolode Water Sample
Janice's Parcel
Jannok's Rose
Jansen Stead Water Sample
Jar of Snow
Jaron's Pick
Jaron's Supplies
Jasper Idol
Jeering Spectre's Essence
Jennea's Flask
Jer'kai's Signet Ring
Jereman's Bauble
Jes'rimon's Note
Jet Black Feather
Jewel of Kajaro
Jewel of the Guard Captain
Jewelcrafting Chisel
Jeweled Pendant
Jewelry Box
Jeztor's Beacon
Jhordy's Misplaced Screwdriver
Jin'do's Judgement
Jingling Bell
Jitters' Completed Journal
Johaan's Findings
Johaan's Special Drink
Jom Gabbar
Jon-Jon's Golden Spyglass
Jordan's Ore Shipment
Jordan's Refined Ore Shipment
Jordan's Smithing Hammer
Jordan's Weapon Notes
Jorin's List
Joseph's Key
Joseph's Wedding Ring
Journal Page
Journeyman Campfire Kit
Journeyman's Backpack
Journeyman's Belt
Journeyman's Boots
Journeyman's Bracers
Journeyman's Cloak
Journeyman's Gloves
Journeyman's Stave
Jubilant Epiphany
Jug of Badlands Bourbon
Juggernaut Leggings
Juicy Apple
Juju Chill
Juju Ember
Juju Escape
Juju Flurry
Juju Guile
Juju Hex Robes
Juju Might
Juju Power
Jumbo Crawfish Shell
Jungle Boa
Jungle Boots
Jungle Remedy
Jungle Stalker Feather
Jungle Stew
Junglevine Wine
Junglewalker Sandals
Junior's Hunting Bow
Justicar's Belt
Justicar's Boots
Justicar's Gauntlet
Justicar's Gloves
Justicar's Pauldrons
Justicar's Sabatons
Justicar's Waistguard
Justicar's Wristguards
Jutebraid Gloves
Ka-Boom!
Kadrak's Flag
Kajaric Icon
Kajind's Blade
Kaldorei Spider Kabob
Kamuro's Head
Kanai's Knife
Karang's Banner
Karazhan Curio
Karnitol's Satchel
Katoom's Best Lure
Kaylari Shoulders
Kearnen's Journal
Keefer's Angelfish
Keen Axe
Keen Raptor Tooth
Keen Skinning Knife
Keen Throwing Knife
Keeper's Cord
Keepsake of Remembrance
Keg of Shindigger Stout
Keg of Thunderbrew
Kel'Thuzad's Gold Coin
Keldara's Log
Ken'zigla's Draught
Kenata's Head
Ketharas' Empty Vial
Ketharas' Filled Vial
Ketharas' Hyjal Stew
Ketharas' Linked Belt
Ketharas' Note
Key to Salem's Chest
Key to Searing Gorge
Key to the City
Keystone Fragment
Keystone Fragment
Keystone Fragment
Kezan's Taint
Kezan's Taint
Kezan's Taint
Kezan's Unstoppable Taint
Khadgar's Essays on Dimensional Convergence
Khadgar's Silver Coin
Khadgar's Whisker
Khan Dez'hepah's Head
Khan Hratha's Head
Khan Jehn's Head
Khan Shaka's Head
Khaz Modan Iron
Khaz Modan Timber
Khazgorm's Journal
Kidnapper's Coin Purse
Kilgar's Head
Kilt of The Five Thunders
Kim'Jael's Compass
Kim'Jael's Scope
Kim'Jael's Stuffed Chicken
Kim'Jael's Wizzlegoober
Kimbra Boots
King Terenas Menethil's Silver Coin
King's Square Postbox Key
Kingsblood
Kirin Tor Tabard
Kiss of the Spider
Kite Shield
Klaven Mortwake's Journal
Klinfran's Head
Knife Set
Knife-Polishing Rag
Knight's Colors
Knight's Colors
Knight's Lance
Knight's Seal of the Dawn
Knight's Seal of the Dawn
Knight's Seal of the Dawn
Knight-Captain's Chain Armguards
Knight-Captain's Chain Girdle
Knight-Captain's Chain Hauberk
Knight-Captain's Chain Hauberk
Knight-Captain's Chain Leggings
Knight-Captain's Chain Legguards
Knight-Captain's Dragonhide Armsplints
Knight-Captain's Dragonhide Chestpiece
Knight-Captain's Dragonhide Girdle
Knight-Captain's Dragonhide Leggings
Knight-Captain's Dragonhide Leggings
Knight-Captain's Dragonhide Tunic
Knight-Captain's Dreadweave Belt
Knight-Captain's Dreadweave Bracers
Knight-Captain's Dreadweave Leggings
Knight-Captain's Dreadweave Legguards
Knight-Captain's Dreadweave Robe
Knight-Captain's Dreadweave Tunic
Knight-Captain's Lamellar Armsplints
Knight-Captain's Lamellar Breastplate
Knight-Captain's Lamellar Breastplate
Knight-Captain's Lamellar Cinch
Knight-Captain's Lamellar Leggings
Knight-Captain's Lamellar Leggings
Knight-Captain's Leather Armor
Knight-Captain's Leather Belt
Knight-Captain's Leather Bracers
Knight-Captain's Leather Chestpiece
Knight-Captain's Leather Legguards
Knight-Captain's Leather Legguards
Knight-Captain's Plate Chestguard
Knight-Captain's Plate Girdle
Knight-Captain's Plate Hauberk
Knight-Captain's Plate Leggings
Knight-Captain's Plate Leggings
Knight-Captain's Plate Wristguards
Knight-Captain's Satin Cord
Knight-Captain's Satin Cuffs
Knight-Captain's Satin Leggings
Knight-Captain's Satin Legguards
Knight-Captain's Satin Robes
Knight-Captain's Satin Tunic
Knight-Captain's Silk Cuffs
Knight-Captain's Silk Leggings
Knight-Captain's Silk Legguards
Knight-Captain's Silk Raiment
Knight-Captain's Silk Sash
Knight-Captain's Silk Tunic
Knight-Lieutenant's Chain Boots
Knight-Lieutenant's Chain Gauntlets
Knight-Lieutenant's Chain Greaves
Knight-Lieutenant's Chain Vices
Knight-Lieutenant's Dragonhide Footwraps
Knight-Lieutenant's Dragonhide Gloves
Knight-Lieutenant's Dragonhide Grips
Knight-Lieutenant's Dragonhide Treads
Knight-Lieutenant's Dreadweave Boots
Knight-Lieutenant's Dreadweave Gloves
Knight-Lieutenant's Dreadweave Handwraps
Knight-Lieutenant's Dreadweave Walkers
Knight-Lieutenant's Lamellar Gauntlets
Knight-Lieutenant's Lamellar Gauntlets
Knight-Lieutenant's Lamellar Sabatons
Knight-Lieutenant's Lamellar Sabatons
Knight-Lieutenant's Leather Boots
Knight-Lieutenant's Leather Gauntlets
Knight-Lieutenant's Leather Grips
Knight-Lieutenant's Leather Walkers
Knight-Lieutenant's Plate Boots
Knight-Lieutenant's Plate Gauntlets
Knight-Lieutenant's Plate Gauntlets
Knight-Lieutenant's Plate Greaves
Knight-Lieutenant's Satin Boots
Knight-Lieutenant's Satin Gloves
Knight-Lieutenant's Satin Handwraps
Knight-Lieutenant's Satin Walkers
Knight-Lieutenant's Silk Boots
Knight-Lieutenant's Silk Gloves
Knight-Lieutenant's Silk Handwraps
Knight-Lieutenant's Silk Walkers
Knight-Lieutenant's Steed
Knightly Longsword
Knitted Belt
Knitted Bracers
Knitted Gloves
Knitted Pants
Knitted Sandals
Knitted Tunic
Knowledge: Dalaran Wizard Disguise
Knowledge: Dark Iron Dwarf Disguise
Knowledge: Defias Disguise
Knowledge: South Seas Pirate Disguise
Knowledge: Stonesplinter Disguise
Knowledge: Syndicate Disguise
Knucklebound Thimble
Kobold Excavation Pick
Kobold Mining Mallet
Kobold Mining Shovel
Kobold Tracking Kit
Kodo Bone
Kodo Brander
Kodo Hide Bag
Kodo Horn
Kodo Horn Fragment
Kodo Hunter's Leggings
Kodo Kombobulator
Kodo Liver
Kodo Meat
Kodo Mount
Kodo Rustler Boots
Kodo Skin Scroll
Kodobane's Head
Kodobone Necklace
Kolkar Booty Key
Kolkar Hunter's Belt
Kolkar Marauder Chain
Komuk's Warmaul
Korran's Sealed Note
Kovic's Trading Satchel
Krakle's Thermometer
Krastinov's Bag of Horrors
Kraul Guano
Kravel's Crate
Kravel's Parts
Kravel's Parts Order
Kravel's Scheme
Krazek's Crock Pot
Krazek's Fixed Pot
Kreeg's Stout Beatdown
Kreenig Snarlsnout's Tusk
Krellian's Head
Kris
Kris of Unspoken Names
Kristof's Report
Krol'dok Compound Key
Krol'dok Moulding
Krol'dok Moulding
Krol'dok Ogre Key
Krom Stoutarm's Treasure
Kron's Amulet
Kroshius' Infernal Core
Kul Tiran Skull
Kum'isha's Junk
Kum'isha's Junk
Kuramaa's Mask
Kurinnaxx's Venom Sac
Kuroma's Head
Kurzen Fighter's Uniform
Kurzen Headshrinker's Cinch
Kurzen's Head
Kuz's Skull
Lace Pants
Laced Cloak
Laced Mail Belt
Laced Mail Boots
Laced Mail Bracers
Laced Mail Gloves
Laced Mail Pants
Laced Mail Shoulderpads
Laced Mail Vest
Laced Pumpkin
Laden Dew Gland
Ladimore Heirloom Ring
Lady Jaina Proudmoore's Gold Coin
Lady Katrana Prestor's Gold Coin
Lady Sesspira's Key
Lady's Tear Moss
Lahassa Essence
Laird's Response
Lake Creeper Moss
Lake Skulker Moss
Lakeshire Firefighter's Headband
Lakmaeran's Carcass
Lambent Idol
Laminated Recurve Bow
Laminated Scale Armor
Laminated Scale Belt
Laminated Scale Boots
Laminated Scale Bracers
Laminated Scale Circlet
Laminated Scale Cloak
Laminated Scale Gloves
Laminated Scale Pants
Laminated Scale Shoulderpads
Lamora's Key
Lamora's Loot
Landro Longshot's Copper Coin
Laquered Wooden Plate Legplates
Lar'korwi's Head
Lard's Lunch
Lard's Special Picnic Basket
Large Axe
Large Basilisk Tail
Large Bat Fang
Large Bear Bone
Large Bear Tooth
Large Blue Rocket
Large Blue Rocket Cluster
Large Blue Sack
Large Boar Tusk
Large Bore Blunderbuss
Large Brilliant Shard
Large Brown Sack
Large Candle
Large Club
Large Compass
Large Copper Bomb
Large Fang
Large Fin
Large Flat Tooth
Large Glimmering Shard
Large Glowing Shard
Large Green Rocket
Large Green Rocket Cluster
Large Green Sack
Large Hoof
Large Knapsack
Large Metal Shield
Large Moneybag
Large Obsidian Shard
Large Opal
Large Purple Rocket
Large Purple Rocket Cluster
Large Radiant Shard
Large Raw Mightfish
Large Red Rocket
Large Red Rocket Cluster
Large Red Sack
Large River Crocolisk Skin
Large Rope Net
Large Round Shield
Large Rucksack
Large Ruffled Feather
Large Scorpid Claw
Large Seaforium Charge
Large Slimy Bone
Large Soran'ruk Fragment
Large Stone Mace
Large Stone Slab
Large Trophy Paw
Large Venom Sac
Large War Club
Large White Rocket
Large White Rocket Cluster
Large Wooden Shield
Large Yellow Rocket
Large Yellow Rocket Cluster
Larvae of the Great Worm
Larval Acid
Lasher Root
Lashwater Salve
Last Month's Mutton
Last Scrawlings of Edward Heartweaver
Last Week's Ration
Last Year's Mutton
Latched Belt
Laughing Sister's Hair
Lava Belt
Lava Core
Lavender Kodo
Lavender Mageweave Shirt
Layered Tunic
Lead Ore
Leaded Vial
Lean Venison
Lean Wolf Flank
Lean Wolf Steak
Lean Worg Flank
Leather Chef's Belt
Leather Tourniquet
Leather-Reinforced Runecloth Bag
Leatherworking Certification
Leatherworking Sign
LeCraft Rabbit Pelt
Left Arm of the Obliterator
Left Foot of the Obliterator
Left Piece of Lord Valthalak's Amulet
Left-Handed Blades
Left-Handed Brass Knuckles
Left-Handed Claw
Leftwitch's Package
Leg Meat
Legacy of the Aspects
Legal Documents
Legashi Firewater
Legashi Firewater Recipe
Legends of the Gurubashi, Volume 3
Legends of the Tidesages
Leggings of Faith
Leggings of the People's Militia
Leggings of the Plague Hunter
Leggings of the Ursa
Leggings of Thero-shan
Legion Portal Tuner
Legionite Bar
Legionite Glaive
Legionnaire's Band
Legionnaire's Band
Legionnaire's Band
Legionnaire's Band
Legionnaire's Band
Legionnaire's Chain Bracers
Legionnaire's Chain Breastplate
Legionnaire's Chain Girdle
Legionnaire's Chain Hauberk
Legionnaire's Chain Leggings
Legionnaire's Chain Legguards
Legionnaire's Dragonhide Armguards
Legionnaire's Dragonhide Breastplate
Legionnaire's Dragonhide Chestpiece
Legionnaire's Dragonhide Leggings
Legionnaire's Dragonhide Trousers
Legionnaire's Dragonhide Waistband
Legionnaire's Dreadweave Belt
Legionnaire's Dreadweave Bracers
Legionnaire's Dreadweave Leggings
Legionnaire's Dreadweave Legguards
Legionnaire's Dreadweave Robe
Legionnaire's Dreadweave Tunic
Legionnaire's Leather Chestpiece
Legionnaire's Leather Girdle
Legionnaire's Leather Hauberk
Legionnaire's Leather Leggings
Legionnaire's Leather Legguards
Legionnaire's Leggings
Legionnaire's Mail Chestpiece
Legionnaire's Mail Cinch
Legionnaire's Mail Hauberk
Legionnaire's Mail Leggings
Legionnaire's Mail Legguards
Legionnaire's Plate Armor
Legionnaire's Plate Bracers
Legionnaire's Plate Cinch
Legionnaire's Plate Hauberk
Legionnaire's Plate Leggings
Legionnaire's Plate Legguards
Legionnaire's Satin Cuffs
Legionnaire's Satin Legguards
Legionnaire's Satin Sash
Legionnaire's Satin Trousers
Legionnaire's Satin Tunic
Legionnaire's Satin Vestments
Legionnaire's Silk Belt
Legionnaire's Silk Legguards
Legionnaire's Silk Pants
Legionnaire's Silk Robes
Legionnaire's Silk Tunic
Legionnaire's Sword
Legionnaire's Sword
Legionnaire's Sword
Legionnaire's Sword
Legionnaire's Sword
Legplates of Blazing Light
Legplates of Heroism
Lei of the Lifegiver
Leopard's Head
Lescovar's Head
Lesser Arcane Elixir
Lesser Arcane Elixir
Lesser Arcanum of Constitution
Lesser Arcanum of Resilience
Lesser Arcanum of Rumination
Lesser Arcanum of Tenacity
Lesser Arcanum of Voracity
Lesser Arcanum of Voracity
Lesser Arcanum of Voracity
Lesser Arcanum of Voracity
Lesser Arcanum of Voracity
Lesser Astral Essence
Lesser Bloodstone Ore
Lesser Cleric's Elixir
Lesser Darkmoon Prize
Lesser Deathstone
Lesser Discolored Healing Potion
Lesser Essence of the Four Winds
Lesser Eternal Essence
Lesser Eternal Wand
Lesser Firestone
Lesser Frenzy Potion
Lesser Healing Potion
Lesser Healing Potion
Lesser Healthstone
Lesser Healthstone
Lesser Healthstone
Lesser Infernal Stone
Lesser Invisibility Potion
Lesser Mageblood Elixir
Lesser Magic Essence
Lesser Magic Wand
Lesser Mana Oil
Lesser Mana Potion
Lesser Mana Potion
Lesser Mark of the Dawn
Lesser Mender's Potion
Lesser Moonstone
Lesser Mystic Essence
Lesser Mystic Wand
Lesser Nether Essence
Lesser Soulstone
Lesser Spellblasting Potion
Lesser Spellfire Robes
Lesser Stoneshield Potion
Lesser Troll's Blood Elixir
Lesser Wizard Oil
Lesser Wizard Oil
Lesser Wizard's Robe
Lethargy Root
Lethtendris's Web
Letter from the Front
Letter of Commendation
Letter Opener
Letter to Delgren
Letter to Ello
Letter to Jin'Zil
Letter to Jorgen
Letter to the City Architect
Level 23 Cloth Gear
Level 23 Cloth Supplies
Level 23 Enchanting Supplies
Level 23 Herbalism Supplies
Level 23 Hunter Supplies
Level 23 Leather Gear
Level 23 Mail Gear
Level 23 Mining Supplies
Level 23 Skinning Supplies
Level 38 Cloth Gear
Level 38 Cloth Supplies
Level 38 Enchanting Supplies
Level 38 Herbalism Supplies
Level 38 Hunter Supplies
Level 38 Leather Gear
Level 38 Mail Gear
Level 38 Mining Supplies
Level 38 Skinning Supplies
Level 57 Cloth Gear
Level 57 Cloth Supplies
Level 57 Enchanting Supplies
Level 57 Herbalism Supplies
Level 57 Hunter Supplies
Level 57 Leather Gear
Level 57 Mail Gear
Level 57 Mining Supplies
Level 57 Plate Gear
Level 57 Skinning Supplies
Level 60 Cloth Gear
Level 60 Cloth Supplies
Level 60 Enchanting Supplies
Level 60 Herbalism Supplies
Level 60 Hunter Supplies
Level 60 Leather Gear
Level 60 Mail Gear
Level 60 Mining Supplies
Level 60 Plate Gear
Level 60 Skinning Supplies
Level 60 Tradeskill Supplies
Lewis' Note
Ley Orb
Ley Staff
Libram of Banishment
Libram of Blessings
Libram of Constitution
Libram of Deliverance
Libram of Discovery
Libram of Economy
Libram of Fervor
Libram of Focus
Libram of Grace
Libram of Holy Alacrity
Libram of Infusion
Libram of Invocation
Libram of Judgement
Libram of Justice
Libram of Law
Libram of Light
Libram of Protection
Libram of Rapidity
Libram of Resilience
Libram of Rumination
Libram of Tenacity
Libram of Voracity
Libram: Blessing of Might VII
Libram: Blessing of Wisdom VI
Libram: Cleanse
Libram: Crusader Strike
Libram: Crusader Strike II
Libram: Crusader Strike III
Libram: Crusader Strike IV
Libram: Crusader Strike V
Libram: Divine Favor
Libram: Divine Favor II
Libram: Divine Shield
Libram: Divine Shield II
Libram: Exorcism
Libram: Exorcism II
Libram: Exorcism III
Libram: Exorcism IV
Libram: Exorcism V
Libram: Exorcism VI
Libram: Fist of Justice
Libram: Fist of Justice II
Libram: Fist of Justice III
Libram: Fist of Justice IV
Libram: Holy Light II
Libram: Holy Light III
Libram: Holy Light IV
Libram: Holy Light IX
Libram: Holy Light V
Libram: Holy Light VI
Libram: Holy Light VII
Libram: Holy Light VIII
Libram: Holy Strike II
Libram: Holy Strike III
Libram: Holy Strike IV
Libram: Holy Strike V
Libram: Holy Strike VI
Libram: Holy Strike VII
Libram: Holy Strike VIII
Libram: Judgement
Libram: Judgement II
Libram: Judgement III
Libram: Lay on Hands
Libram: Lay on Hands II
Libram: Lay on Hands III
Libram: Purify
Libram: Redemption
Libram: Resurrection
Libram: Seal of Fury
Libram: Seal of Might
Libram: Seal of Might II
Libram: Seal of Might III
Libram: Seal of Protection
Libram: Seal of Protection II
Libram: Seal of Protection III
Libram: Seal of Righteousness
Libram: Seal of Righteousness II
Libram: Seal of Righteousness III
Libram: Seal of Righteousness IV
Libram: Seal of Righteousness V
Libram: Seal of Sacrifice
Libram: Seal of Salvation
Libram: Seal of Wisdom
Libram: Seal of Wisdom II
Libram: Seal of Wisdom III
Libram: Seal of Wrath
Libram: Seal of Wrath II
Libram: Seal of Wrath III
Libram: Seal of Wrath IV
Libram: Sense Undead
Libram: Turn Undead
Libram: Turn Undead II
Libram: Turn Undead III
Librarian's Satchel
Library Scrip
Lich's Index Finger
Lichbane
Lieutenant Commander's Chain Helm
Lieutenant Commander's Chain Helmet
Lieutenant Commander's Chain Pauldrons
Lieutenant Commander's Chain Shoulders
Lieutenant Commander's Crown
Lieutenant Commander's Diadem
Lieutenant Commander's Dragonhide Epaulets
Lieutenant Commander's Dragonhide Headguard
Lieutenant Commander's Dragonhide Shoulders
Lieutenant Commander's Dragonhide Shroud
Lieutenant Commander's Dreadweave Cowl
Lieutenant Commander's Dreadweave Mantle
Lieutenant Commander's Dreadweave Spaulders
Lieutenant Commander's Headguard
Lieutenant Commander's Lamellar Headguard
Lieutenant Commander's Lamellar Headguard
Lieutenant Commander's Lamellar Shoulders
Lieutenant Commander's Lamellar Shoulders
Lieutenant Commander's Leather Helm
Lieutenant Commander's Leather Shoulders
Lieutenant Commander's Leather Spaulders
Lieutenant Commander's Leather Veil
Lieutenant Commander's Plate Helm
Lieutenant Commander's Plate Helm
Lieutenant Commander's Plate Pauldrons
Lieutenant Commander's Plate Shoulders
Lieutenant Commander's Satin Amice
Lieutenant Commander's Satin Hood
Lieutenant Commander's Satin Mantle
Lieutenant Commander's Silk Cowl
Lieutenant Commander's Silk Mantle
Lieutenant Commander's Silk Spaulders
Lieutenant General's Mount
Lieutenant's Insignia
Life Channeling Necklace
Lifegiving Gem
Lifeless Skull
Lifeless Stone
Lifelike Mechanical Toad
Liferoot
Light Armor Kit
Light Chain Armor
Light Chain Belt
Light Chain Boots
Light Chain Bracers
Light Chain Gloves
Light Chain Leggings
Light Crossbow
Light Feather
Light Hammer
Light Hide
Light Hunting Bow
Light Hunting Rifle
Light Leather
Light Leather Bracers
Light Leather Pants
Light Leather Quiver
Light Leather Reagent Bag
Light Magesmith Robe
Light Mail Armor
Light Mail Belt
Light Mail Boots
Light Mail Bracers
Light Mail Gloves
Light Mail Leggings
Light Obsidian Belt
Light of Elune
Light Plate Belt
Light Plate Boots
Light Plate Bracers
Light Plate Chestpiece
Light Plate Gloves
Light Plate Helmet
Light Plate Pants
Light Plate Shoulderpads
Light Quiver
Light Scimitar
Light Scorpid Armor
Light Shot
Light Silithid Carapace
Lightforge Ingot
Lightheel Boots
Lightning Eel
Lightning Gland
Lightning in a Bottle
Lightning's Grasp
Lightstep Leggings
Lightweight Boots
Lil' Smoky
Lilac Sash
Lillith's Remains
Lily Root
Limited Invulnerability Potion
Linen Bag
Linen Bandage
Linen Belt
Linen Boots
Linen Cloak
Linen Cloth
Linen Reagent Bag
Linked Chain Belt
Linked Chain Boots
Linked Chain Bracers
Linked Chain Cloak
Linked Chain Gloves
Linked Chain Pants
Linked Chain Shoulderpads
Linked Chain Vest
Linken's Boomerang
Linken's Superior Sword
Linken's Tempered Sword
Linken's Training Sword
Linkue Combatant Icon
Lion Meat
Lion-headed Key
Lion-stamped Gloves
Lionheart Helm
List of Components
Lithe Boots
Lithic Icon
Living Action Potion
Living Breastplate
Living Crown
Living Essence
Living Leggings
Living Rot
Living Shoulders
Loamflake Bracers
Loatheb's Reflection
Lobster Stew
Loch Frenzy Delight
Loch Walkers
Locked Gift
Lodestone
Logging Rope
Logistics Assignment
Logistics Assignment
Logistics Task Briefing I
Logistics Task Briefing I
Logistics Task Briefing II
Logistics Task Briefing II
Logistics Task Briefing III
Logistics Task Briefing III
Logistics Task Briefing IV
Logistics Task Briefing IV
Logistics Task Briefing IX
Logistics Task Briefing IX
Logistics Task Briefing V
Logistics Task Briefing V
Logistics Task Briefing VI
Logistics Task Briefing VI
Logistics Task Briefing VI
Logistics Task Briefing VII
Logistics Task Briefing VII
Logistics Task Briefing VIII
Logistics Task Briefing VIII
Logistics Task Briefing X
Logistics Task Briefing X
Logistics Task Briefing XI
Logsplitter
Lok'delar, Stave of the Ancient Keepers
Lok'delar, Stave of the Ancient Keepers DEP
Lok's Skull
Lollipop
Lollipop
Lonebrow's Journal
Lonetree's Circle
Long Bastard Sword
Long Bayonet
Long Bo Staff
Long Draping Cape
Long Elegant Feather
Long Silken Cloak
Long Soft Tail
Long Staff
Long Tail Feather
Long Tail Hair
Long-barreled Musket
Longbow
Longjaw Mud Snapper
Longshore Murloc Gill
Longsword
Longwalker Malah's Report
Lookout's Spyglass
Loom
Loop of Sacrifice
Loose Chain Belt
Loose Chain Boots
Loose Chain Bracers
Loose Chain Cloak
Loose Chain Gloves
Loose Chain Pants
Loose Chain Vest
Loose Clearcutter Blade
Loot-A-Rang
Lord Grayson's Satchel
Lord Sarthiss' Head
Lord Valthalak's Amulet
Lordaeron Forever Tabard
Lordrec Helmet
Lorekeeper's Ring
Lorekeeper's Ring
Lorekeeper's Ring
Lorekeeper's Ring
Lorekeeper's Ring
Lorekeeper's Staff
Lorekeeper's Staff
Lorekeeper's Staff
Lorekeeper's Staff
Lorekeeper's Staff
Loreskin Shoulders
Lorgalis Manuscript
Lost Book
Lost Gryphon Egg
Lost Journal
Lost Shipping Crate
Lost Supplies
Lost Thunderbrew Recipe
Lost Veteran's Sabatons
Lotwil's Shackles of Elemental Binding
Love Fool
Love Token
Lovely Black Dress
Lovely Blue Dress
Lovely Purple Dress
Lovely Red Dress
Lovers' Hearts
Lovingly Composed Letter
Lovingly Crafted Boomstick
Low-Background Truesilver Plates
Lower Map Fragment
Lowlands Galestrider Tenderloin
Lucius's Lockbox
Lucky Charm
Lucky Fishing Hat
Lucky Lure
Lucky Red Envelope
Lucky Rocket Cluster
Lucky Trousers
Luffa
Lumber Luggers
Lumber Tree Seed
Lumberjack Axe
Lumberjack Jerkin
Luminescent Amice
Luminous Epiphany
Luminous Residue
Lump of Coal
Lunar Buckler
Lunar Festival Fireworks Pack
Lunar Festival Invitation
Lunar Fungus
Lunar Idol
Lunar Lantern
Lunar Pendant
Lunar Sphere
Lunaris Bow
Lung Juice Cocktail
Lupine Cloak
Lupine Cuffs
Lupine Mantle
Lurker Venom
Lydon's Toxin
M73 Frag Grenade
Mace
Mace of Unending Life
MacGrann's Dried Meats
MacKreel's Moonshine
Mad Keeper's Notes
Maddening Gauntlets
Madman's Blade
Maelstrom's Tendril
Maelstrom's Tendril
Maelstrom's Tendril
Maelstrom's Wrath
Magatha's Note
Mage Dragon Robe
Mage-tastic Gizmonitor
Magebane Scion
Mageblood Elixir
Magenta Dye
Magenta Fungus Cap
Mageroyal
Mageweave Bag
Mageweave Bandage
Mageweave Cloth
Mageweave Reagent Bag
Maggot Eye's Paw
Maggran's Reserve Letter
Magic Beans
Magic Candle
Magic Dust
Magic Pumpkin Seeds
Magic Resistance Potion
Magical Book Binding
Magical Ledger
Magistrate's Chain Hood
Magma Core
Magma or Lava?
Magnetic Scrap
Magnificent Trollshine
Maiden's Folly Charts
Maiden's Folly Log
Maiev Shadowsong's Silver Coin
Main Gauche
Major Discolored Healing Potion
Major Firestone
Major Frenzy Potion
Major Healing Draught
Major Healing Potion
Major Healing Potion
Major Healthstone
Major Healthstone
Major Healthstone
Major Mana Draught
Major Mana Potion
Major Mender's Potion
Major Recombobulator
Major Rejuvenation Potion
Major Soulstone
Major Spellblasting Potion
Major Spellstone
Major Troll's Blood Elixir
Maker's Spark
Makeshift Bandages
Makeshift Stickin' Spear
Makeshift Stickin' Spear
Makeshift Stormcaller
Makrura Leg
Malachite
Malem Pendant
Malevolent Pie
Malfurion's Signet Ring
Malice Stone Pendant
Malignant Root
Malignant Rotclaw Flesh
Malleable Chain Leggings
Malleable Essence of Nature
Mallet of Zul'Farrak
Mammoth Shark Steak
Mana Agate
Mana Citrine
Mana Fragment
Mana Jade
Mana Potion
Mana Ruby
Mana Sieve
Mana Well
Mana-infused Cord
Mana-Siphoning Wand
Mana-Siphoning Wand
Manaweave Robe
Mangled Coin Purse
Mangy Claw
Manifold Epiphany
Manna-Enriched Horse Feed
Mannoroc Orb
Mannoroc Orb Fragments
Mantis Boots
Mantle of Honor
Mantle of Scaleslaying
Mantle of the Fire Festival
Mantle of the Grand Crusader
Mantle of the Oracle
Mantle of the Timbermaw
Mantle of Wicked Revenge
Manual of Battle Shout VII
Manual of Engineering Disciplines
Manual of Eviscerate IX
Manual of Heroic Strike IX
Manual of Revenge VI
Manual of Taunt
Manual: Clever Poultice
Manual: Dense Runecloth Bandage
Manual: Greater Healing Potion
Manual: Heavy Silk Bandage
Manual: Leather Tourniquet
Manual: Mageweave Bandage
Manual: Major Healing Potion
Manual: Path of the Berserker
Manual: Potent Anti-Venom
Manual: Powerful Poultice
Manual: Strong Anti-Venom
Manual: Superior Healing Potion
Manual: Superior Poultice
Manual: Surgical Tourniquet
Manual: The Path of Defense
Maple Seed
Marauder Axe
Maraudine Key Fragment
Marcel's Head
Marefoil
Marek's Croc-Hunting Knife
Marez's Head
Margol's Gigantic Horn
Margol's Horn
Mariner Boots
Mark of C'Thun
Mark of Cenarius
Mark of Remulos
Mark of Resolution
Mark of the Champion
Mark of the Champion
Mark of the Dawn
Mark of the Queen
Mark of the Syndicate
Mark of Urs'endris
Mark of Xavius
Market Row Postbox Key
Marn's Warding Incense
Marsh Gas Vial
Marshal Haggard's Badge
Marshal McBride's Documents
Marshal Ryan's Crest
Marshal Windsor's Lost Information
Marshal Windsor's Lost Information
Marshal's Chain Boots
Marshal's Chain Bracers
Marshal's Chain Girdle
Marshal's Chain Grips
Marshal's Chain Legguards
Marshal's Dragonhide Boots
Marshal's Dragonhide Bracers
Marshal's Dragonhide Gauntlets
Marshal's Dragonhide Legguards
Marshal's Dragonhide Waistguard
Marshal's Dreadweave Boots
Marshal's Dreadweave Cuffs
Marshal's Dreadweave Gloves
Marshal's Dreadweave Leggings
Marshal's Dreadweave Sash
Marshal's Lamellar Armguards
Marshal's Lamellar Belt
Marshal's Lamellar Boots
Marshal's Lamellar Gloves
Marshal's Lamellar Legplates
Marshal's Leather Armsplints
Marshal's Leather Cinch
Marshal's Leather Footguards
Marshal's Leather Handgrips
Marshal's Leather Leggings
Marshal's Plate Boots
Marshal's Plate Bracers
Marshal's Plate Gauntlets
Marshal's Plate Girdle
Marshal's Plate Legguards
Marshal's Satin Bracers
Marshal's Satin Gloves
Marshal's Satin Pants
Marshal's Satin Sandals
Marshal's Satin Sash
Marshal's Silk Bracers
Marshal's Silk Footwraps
Marshal's Silk Gloves
Marshal's Silk Leggings
Marshal's Silk Sash
Marshroom
Martyr's Armor
Martyr's Legplates
Mary's Looking Glass
Mask of Death
Mask of Thero-shan
Mason's Copper Coin
Mason's Note
Massive Iron Axe
Massive Longbow
Massive Mojo
Massive Pile of Completed Forms
Massive Pile of Forms
Master Angler's Fishing Hat
Master Apothecary Cape
Master Builder's Shirt
Master Dragonslayer's Medallion
Master Dragonslayer's Orb
Master Dragonslayer's Ring
Master Engineer's Goggles
Master Forge
Master Hunter's Bow
Master Hunter's Bow
Master Hunter's Rifle
Master Hunter's Rifle
Master Hunter's Spellsword
Master Hunter's Wand
Master Ryson's All Seeing Eye
Master Sergeant's Insignia
Master Sergeant's Insignia
Master Sergeant's Insignia
Master's Cloak
Master's Rod
Master's Throwing Dagger
Masterwork Stormhammer
Masterwork Target Dummy
Mastiff Jawbone
Mathystra Channeling Orb
Mathystra Relic
Mathystral Amulet
Mathystral Amulet Fragment
Matriarch Quiver
Matriarch's Mantle
Mature Black Dragon Sinew
Mature Blue Dragon Sinew
Mature Fel Moss
Maul
Mauler's Mutton
Maury's Clubbed Foot
Maury's Key
Maury's Loot
Mavoris's Warstaff
Maybell's Love Letter
Mazzranache's Head
Meat Cleaver
Meaty Bat Wing
Mechanical Chicken
Mechanical Dragonling
Mechanical Greench
Mechanical Repair Kit
Mechanical Squirrel Box
Mechanical Yeti
Medallion of Faith
Medallion of the Dawn
Medicine Blanket
Meditative Sash
Medium Armor Kit
Medium Hide
Medium Leather
Medium Quiver
Medium Shot Pouch
Medivh's Silver Coin
Melenas' Head
Melon Juice
Melrache's Cape
Melted Candle
Memories of Valor
Memory Crystal
Memory of a Broken Vow
Memory of a Dark Purpose
Memory of a Devout Champion
Memory of a Leader's Betrayal
Memory of a Shattered World
Memory of a Troubled Acolyte
Memory of an Imprisoned Savior
Mender's Boots, Legs, and Shoulders Set
Mender's Gloves and Belt Set
Mender's Helm and Chestpiece Set
Mender's Leather Belt
Mender's Leather Boots
Mender's Leather Bracers
Mender's Leather Gauntlets
Mender's Leather Gloves
Mender's Leather Shoes
Mender's Leather Shoulders
Mender's Leather Waistguard
Mender's Mail Belt
Mender's Mail Boots
Mender's Mail Bracers
Mender's Mail Gauntlets
Mender's Mail Sabatons
Mender's Mail Shoulders
Mender's Potion
Menethil Statuette
Menethil Statuette
Menethil Statuette
Menethil Statuette
Mercenary Leggings
Merciful Boots, Legs, and Shoulders Set
Merciful Gloves and Belt Set
Merciful Helm and Chestpiece Set
Merciless Axe
Merged Ooze Sample
Meridith's Love Letter
Merrick's Bow
Merrin's Letter
Mesh Armor
Mesh Belt
Mesh Boots
Mesh Bracers
Mesh Cloak
Mesh Gloves
Mesh Mantle
Mesh Pants
Message for Elissa Starbreeze
Message from Emily
Message from the Supreme Magister
Message in a Bottle
Message in a Bottle
Metal Bracket
Metal Buckler
Metal Buckler
Metal Stave
Metallic Fragments
Metzen's Letters and Notes
Middle Map Fragment
Middle of Gelkak's Key
Midnight Axe
Midnight Orb
Midsummer Sausage
Might of Cenarius
Might of the Scourge
Might of the Timbermaw
Mightfish Steak
Mighty Chain Pants
Mighty Iron Hammer
Mighty Rage Potion
Migi's Friendship Bracelet
Migi's Lunch
Mild Spices
Mildewed Letter
Militant Shortsword
Militant's Band
Militant's Band
Militant's Band
Militant's Band
Military Ranks of the Horde & Alliance
Militia Bow
Militia Buckler
Militia Dagger
Militia Hammer
Militia Quarterstaff
Militia Shortblade
Militia Shortsword
Militia Sword
Militia Warhammer
Milly's Harvest
Mind Quickening Gem
Mind's Eye
Mind-numbing Poison
Mind-numbing Poison II
Mind-numbing Poison III
Mindburst Medallion
Mindfang
Mindslicer
Mindtear Band
Miner's Revenge
Miner's Workboots
Miner's Workgloves
Miners' Gear
Miners' Union Card
Miniature Morphologic Mimic Encabulator
Miniature Platinum Discs
Miniaturization Residue
Mining for Dummies
Mining Pick
Mining Tools
Minion's Scourgestone
Miniscule Diamond Ring
Minor Arcane Elixir
Minor Channeling Ring
Minor Cleric's Elixir
Minor Darkmoon Prize
Minor Discolored Healing Potion
Minor Essence of the Four Winds
Minor Frenzy Potion
Minor Healing Potion
Minor Healing Potion
Minor Healthstone
Minor Healthstone
Minor Healthstone
Minor Mageblood Elixir
Minor Magic Resistance Potion
Minor Mana Oil
Minor Mana Potion
Minor Mana Potion
Minor Mender's Potion
Minor Quinn's Potion
Minor Recombobulator
Minor Rejuvenation Potion
Minor Soulstone
Minor Spellblasting Potion
Minor Troll's Blood Elixir
Minor Wizard Oil
Minshina's Skull
Mirage Mirror
Mirage Mirror
Mire Lord Fungus
Mirefin Head
Mirkweed Pods
Mirror Lake Water Sample
Mirrorscale's Wing
Miscellaneous Goblin Supplies
Mishandled Healing Potion
Mishandled Healing Potion
Mishandled Recurve Bow
Misplaced Package
Misplaced Pantaloons
Misplaced Shooter
Missing Mail
Mission Brief: Ashenvale
Mission Brief: Duskwood
Mission Brief: Feralas
Mission Brief: Hinterlands
Mist Veil's Lockbox
Mistletoe
Mistmantle Family Ring
Mistspray Kilt
Mistvale Giblets
Misty Reed Mahi Mahi
Mithril Bar
Mithril Blacksmith Hammer
Mithril Blunderbuss
Mithril Bound Trunk
Mithril Casing
Mithril Claws
Mithril Claymore
Mithril Coif
Mithril Frag Bomb
Mithril Gyro-Shot
Mithril Head Trout
Mithril Heavy-bore Rifle
Mithril Insignia
Mithril Lockbox
Mithril Lotterybox
Mithril Mechanical Dragonling
Mithril Ore
Mithril Pendant
Mithril Plate Bracers
Mithril Plate Gloves
Mithril Plate Pants
Mithril Plate Shoulders
Mithril Shield Spike
Mithril Shortsword
Mithril Spurs
Mithril Stiletto
Mithril Tube
Mithril Warhammer
Mixed Berries
Mo'grosh Crystal
Mobile Alarm
Model 4711-FTZ Power Source
Modified Seaforium Booster
Modified Shadow Scalpel
Modified Talisman
Modr Fragment
Mogra's Friendship Bracelet
Moist Cornbread
Moist Crystal
Moist Towelette
Mok'Morokk's Grog
Mok'Morokk's Snuff
Mok'Morokk's Strongbox
Molasses Firewater
Moldy Tome
Molsen Farm Water Sample
Molten Belt
Molten Foundry
Molten Heart of the Mountain
Molten Helm
Molten Obsidian Core
Mongoose Boots
Monogrammed Silver Hair Clip
Monster Hunter's First Rune Fragment
Monster Hunter's Second Rune Fragment
Monster Hunter's Third Rune Fragment
Monster Omelet
Monstrous Crawler Leg
Monstrous Spider Fang
Mood Ring
Moon Harvest Pumpkin
Moon Robes of Elune
Moonbeam Wand
Moonberry Juice
Moonbrook Riot Taffy
Mooncloth
Mooncloth Bag
Mooncloth Boots
Mooncloth Circlet
Mooncloth Gloves
Mooncloth Leggings
Mooncloth Reagent Bag
Mooncloth Robe
Mooncloth Shoulders
Mooncloth Vest
Moondragon Scale
Moonglow
Moonglow Boots
Moonglow Dragonegg
Moonglow Vest
Moonlit Amice
Moonpetal Lily
Moonroot
Moonshadow Hood
Moonsight Rifle
Moonsight Rifle
Moonsilver Blade
Moonstalker Fang
Moonsteel Broadsword
Moonstone Wand
Moontouched Feather
Moonveil Moss
Moonwell Remnants
Moonwell Water Tube
Mor'Ladim's Skull
Mor'zul's Instructions
Morbent's Bane
More Raid Consumables
Morning Glory Dew
Morning Glory Dew
Morning Star
Morrowgrain
Mortar and Pestle
Mortar and Pestle
Moss Agate
Moss-covered Gauntlets
Moss-twined Heart
Mosshoof Hide
Mossy Tumor
Mostly Dry Firewood
Mote of Corruption
Mote of Darkness
Mote of Infernal Rage
Mote of Magic
Mote of Mannoroth
Mote of Myzrael
Mote of Seismic Rage
Mote of Torrential Rage
Mote of Unstable Magic
Mountain Climbers
Mountain Cougar Pelt
Mountain Giant Muisek
Mountain Giant Muisek Vessel
Mountain Lion Blood
Mountain Silversage
Mountain Spring Water
Mountaineer Chestpiece
Mountaineer Gretchen's Report
Mountaineer's Greataxe
Mourner's Shroud
Mourning Handguards
Mrrggl Smrrthle
Muckrake's Head
Mud Stompers
Mud's Crushers
Mud-covered notebook
Muddy Journal Pages
Muddy Note
Mudfin Murloc Head
Mudskunk Lure
Mudsnout Blossoms
Mudsnout Composite
Mudsnout Mixture
Mudsoaked Scrap
Mug of Muddled Memories
Mug of Shimmer Stout
Mug'thol's Head
Mulgore Bird Meat
Mulgore Expansion Plans
Mulgore Expansion Plans
Mulgore Spice Bread
Multicolored Band
Mulverick's Beacon
Mummies: A Guide to the Unsavory Undead
Municipal Proclamation
Muradin Bronzebeard's Silver Coin
Murgut's Totem
Murkborn Girdle
Murky Air Sapta
Murky Earth Sapta
Murky Fire Sapta
Murky Water Sapta
Murloc Eye
Murloc Fin
Murloc Fin Soup
Murloc Head
Murloc Scale Belt
Murloc Scale Bracers
Murloc Scale Breastplate
Murloc Scale Shoes
Murloc Skin Bag
Murloc-hide Gloves
Mus'hale's Stolen Supplies
Museum Keeper's Chain
Musical Gustjumper
Musquash Root
Musty Letter
Musty Missive
Musty Note
Musty Parchment
Musty Scroll
Mutilated Rat Carcass
Mutton Chop
Mux's Quality Goods
Mysterious 'Darnassian' Scroll
Mysterious 'Darnassian' Scroll
Mysterious Artifact
Mysterious Envelope
Mysterious Fossil
Mysterious Lockbox
Mysterious Orders
Mysterious Relic
Mysterious Relic
Mysterious Relic
Mysterious Relic
Mysterious Troll Scroll
Mysterious Unhatched Egg
Mystery Meat
Mystery Stew
Mystic Crystal
Mystic Heavy Armor Kit
Mystic Medium Armor Kit
Mystic Mushroom
Mystic Rugged Armor Kit
Mystic Sarong
Mystic Shawl
Mystic Thick Armor Kit
Mystic's Shoulder Pads
Mystic's Sphere
Mystical Orb
Mysticbloom Seed
Mythology of the Titans
Naga Manuscript
Naga Scale
Naga Spinefin
Nagaz Parchment
Nagmara's Filled Vial
Nagmara's Vial
Nail
Nak's Skull
Namida's Hoof
Nar'thalas Almanac, Vol. 74
Narain's Robe
Narain's Scrying Goggles
Narain's Special Kit
Narain's Turban
Nat Pagle's Extreme Angler FC-5000
Nat Pagle's Extreme Anglin' Boots
Nat Pagle's Guide to Extreme Anglin'
Nat's Measuring Tape
Nathanos' Chest
Native Bands
Native Branch
Native Cloak
Native Handwraps
Native Sandals
Native Sash
Natural Alignment Crystal
Nature Mantle of the Dawn
Nature Protection Potion
Nature Sword
Nature's Breath
Nature's Cull
Nature's Whisper
Neatly Wrapped Box
Necklace and Gem Salvage
Necklace of Necropsy
Necklace of Purity
Necklace of Sanctuary
Necklace of the Dawn
Necromancy 101
Necromantic Band
Necromantic Garb
Necrotic Crystal Fragment
Necrotic Rune
Necrotic Runestone
Neeka's Report
Neeru's Herb Pouch
Nefarion's Remit
Nek'rosh's Head
Nekrum's Medallion
Nelanna's Enchanted Jewel
Neltharion's Tear
Neophyte's Boots
Neophyte's Pants
Neophyte's Robe
Neophyte's Robe
Neophyte's Robe
Neophyte's Shirt
Neophyte's Wand
Neru Fragment
Nessa's Collection
Nether Force Wand
Nether Gem
Nether Wing
Nether-lace Robe
Nether-lace Tunic
Netherflame Cuffs
Netherflame Shoulders
Netherfroth Cuffs
Netherfroth Shoulders
Nethergeld Cuffs
Nethergeld Shoulders
Netherlight Cuffs
Netherlight Shoulders
Netherpearl Cuffs
Netherpearl Shoulders
Nethershine Cuffs
Nethershine Shoulders
Netted Gloves
Neutralizing Concoction
Neverending Soul Vessel
Nexus Crystal
Nezzliok's Head
NG-5
NG-5 Explosives (Blue)
NG-5 Explosives (Red)
Nibbled-On Book
Nibbled-On Book
Nifty Stopwatch
Night Dragon's Breath
Night Watch Gauntlets
Night Watch Pantaloons
Night Watch Shortsword
Nightclaw Gloves
Nightcrawlers
Nightfall
Nightfin Soup
Nightglow Concoction
Nightmare Engulfed Object
Nightmare Incursions: Ashenvale Mission I
Nightmare Incursions: Ashenvale Mission II
Nightmare Incursions: Ashenvale Mission III
Nightmare Incursions: Ashenvale Mission IV
Nightmare Incursions: Ashenvale Mission IX
Nightmare Incursions: Ashenvale Mission V
Nightmare Incursions: Ashenvale Mission VI
Nightmare Incursions: Ashenvale Mission VII
Nightmare Incursions: Ashenvale Mission VIII
Nightmare Incursions: Ashenvale Mission X
Nightmare Incursions: Ashenvale Mission XI
Nightmare Incursions: Ashenvale Mission XII
Nightmare Incursions: Ashenvale Mission XIII
Nightmare Incursions: Ashenvale Mission XIV
Nightmare Incursions: Ashenvale Mission XV
Nightmare Incursions: Ashenvale Mission XVI
Nightmare Incursions: Ashenvale Mission XVII
Nightmare Incursions: Ashenvale Mission XVIII
Nightmare Incursions: Duskwood Mission I
Nightmare Incursions: Duskwood Mission II
Nightmare Incursions: Duskwood Mission III
Nightmare Incursions: Duskwood Mission IV
Nightmare Incursions: Duskwood Mission IX
Nightmare Incursions: Duskwood Mission V
Nightmare Incursions: Duskwood Mission VI
Nightmare Incursions: Duskwood Mission VII
Nightmare Incursions: Duskwood Mission VIII
Nightmare Incursions: Duskwood Mission X
Nightmare Incursions: Duskwood Mission XI
Nightmare Incursions: Duskwood Mission XII
Nightmare Incursions: Duskwood Mission XIII
Nightmare Incursions: Duskwood Mission XIV
Nightmare Incursions: Duskwood Mission XV
Nightmare Incursions: Duskwood Mission XVI
Nightmare Incursions: Duskwood Mission XVII
Nightmare Incursions: Duskwood Mission XVIII
Nightmare Incursions: Feralas Mission I
Nightmare Incursions: Feralas Mission II
Nightmare Incursions: Feralas Mission III
Nightmare Incursions: Feralas Mission IV
Nightmare Incursions: Feralas Mission IX
Nightmare Incursions: Feralas Mission V
Nightmare Incursions: Feralas Mission VI
Nightmare Incursions: Feralas Mission VII
Nightmare Incursions: Feralas Mission VIII
Nightmare Incursions: Feralas Mission X
Nightmare Incursions: Feralas Mission XI
Nightmare Incursions: Feralas Mission XII
Nightmare Incursions: Feralas Mission XIII
Nightmare Incursions: Feralas Mission XIV
Nightmare Incursions: Feralas Mission XV
Nightmare Incursions: Feralas Mission XVI
Nightmare Incursions: Feralas Mission XVII
Nightmare Incursions: Feralas Mission XVIII
Nightmare Incursions: Hinterlands Mission I
Nightmare Incursions: Hinterlands Mission II
Nightmare Incursions: Hinterlands Mission III
Nightmare Incursions: Hinterlands Mission IV
Nightmare Incursions: Hinterlands Mission IX
Nightmare Incursions: Hinterlands Mission V
Nightmare Incursions: Hinterlands Mission VI
Nightmare Incursions: Hinterlands Mission VII
Nightmare Incursions: Hinterlands Mission VIII
Nightmare Incursions: Hinterlands Mission X
Nightmare Incursions: Hinterlands Mission XI
Nightmare Incursions: Hinterlands Mission XII
Nightmare Incursions: Hinterlands Mission XIII
Nightmare Incursions: Hinterlands Mission XIV
Nightmare Incursions: Hinterlands Mission XV
Nightmare Incursions: Hinterlands Mission XVI
Nightmare Incursions: Hinterlands Mission XVII
Nightmare Incursions: Hinterlands Mission XVIII
Nightmare Moss
Nightmare Shard
Nightmares Deck
Nightsaber Fang
Nightscale Girdle
Nightscape Boots
Nightscape Cloak
Nightscape Headband
Nightscape Pants
Nightscape Shoulders
Nightscape Tunic
Nightsky Orb
Nightwind Belt
Nihilist Epiphany
Nimble Leather Gloves
Nimboya's Laden Pike
Nimboya's Mystical Staff
Nimboya's Pike
Nissa's Remains
Nitroglycerin
Nixx's Pledge of Secrecy
Nixx's Signed Pledge
No Longer Used
No Slip SAF-T Padding
Noboru's Cudgel
Noggenfogger Elixir
Noggle's Satchel
Nomad Bands
Nomad Cloak
Nomad Gloves
Nomad Sandals
Nomad Sash
Nomadic Belt
Nomadic Bracers
Nomadic Gloves
Nomadic Vest
Nondescript Letter
Noosegrip Gauntlets
Nord'el
Nord'el
Nordrassil Root Cap
Nori's Mug
Northern Kalimdor - A Comprehensive Guide
Northridge Crowbar
Northshire Gift Voucher
Northshire Hammer
Nostro's Compendium of Dragon Slaying
NOT USED
Notarized Shipping Container
Notched Rib
Notched Ritual Rib
Note from Ba'so
Note from Neeru
Note Scrap
Novice Arcanist's Sash
Novice Ardent's Sash
Novice's Pants
Novice's Pants
Novice's Practice Wand
Novice's Quarterstaff
Novice's Robe
Novice's Robe
Novice's Robe
Noxious Crystal
Nubless Pacifier
Nugget Slug
Nullifying Ward
Numbing Poison
Nutritious Slime Sludge
Oaken War Staff
Oakthrush Staff
Oathstone of Ysera's Dragonflight
Oblivion Orb
Obsidian Golem Shard
Obsidian Idol
Obsidian Mail Tunic
Obsidian Power Core
Obsidian Power Source
Occult Poison I
Occult Poison II
Ocean's Breeze
Ochre Skeletal Warhorse
Odd Dalaran Relic
Of Love and Family
Ofalo's Copper Coin
Offering Coin
Offering of Bone
Offering of Flesh
Offering to the Wind Spirit
Officer's Belt
Officer's Boots
Officer's Gauntlet
Officer's Gloves
Officer's Pauldrons
Officer's Sabatons
Officer's Waistguard
Officer's Wristguards
Oglethorpe's Pledge of Secrecy
Oglethorpe's Signed Pledge
Ogre Bone
Ogre Horn Ring
Ogre Lightning Rod
Ogre Magi Text
Ogre Tannin
Ogre Tooth Cleaner
Ogre Warbeads
Ogre's Monocle
Ogremind Ring
Oil Covered Fish
Oil of Immolation
Oil of Olaf
Oil-stained Cloak
Oiled Blunderbuss
Oilrag Handwraps
Oily Blackmouth
Oily Chimaera Hair
Okra
Ol' Sooty's Head
Old Blanchy's Blanket
Old Blanchy's Feed Pouch
Old Blunderbuss
Old Greatsword
Old Guard Retaliator
Old Key
Old Key
Old Leather Belt
Old Moneybag
Old Skull
Old Teamster's Skull
Old Toolbox
Old Wagonwheel
Old Whistle of the Ivory Raptor
Old Whistle of the Obsidian Raptor
Olgra's Adornments
Olvek's Guide to Tinctures, Tonics, and Toxins
Omarion's Handbook
Ombassa's Hide
Ominous Tome
Ominous Tome
Ominous Tome
Ominous Tome
Omnuron's Spear
Omokk's Head
Once Used Shoe
One "Gerenzo", of Stonetalon
Oneiric Epiphany
Onin's Report
Onu's Patience
Onyx Choker
Onyx Embedded Leggings
Onyx Idol
Onyx Ring
Onyxia Blood Talisman
Onyxia Hide Backpack
Onyxia Scale Breastplate
Onyxia Scale Cloak
Onyxia Tooth Pendant
OOX-09/HL Distress Beacon
OOX-17/TN Distress Beacon
OOX-22/FE Distress Beacon
Ooze-covered Bag
Oozing Bag
Oozing Eye
Opal Runestone
Opaline Medallion
Opera Ticket
Optomatic Deflector
Opulent Scepter
Or'Kalar's Head
Oracle Crystal
Orange Dye
Orange Hakkari Bijou
Orange Mageweave Shirt
Orange Martial Shirt
Orange Murloc Egg
Orb Fragments
Orb of Corruption
Orb of Dar'Orahil
Orb of Des
Orb of Draconic Energy
Orb of Fire
Orb of Mystic Insight
Orb of Noh'Orahil
Orb of Power
Orb of Soran'ruk
Orb of Souls
Orb of the Darkmoon
Orc Crusher
Orc Tooth
Orchid Amice
Orcish Battle Bow
Orcish Dagger
Orcish Orphan Whistle
Orcish Tradeskill Signpost
Orcish War Chain
Orcish War Leggings
Orcish War Sword
Ordanus' Head
Orders from the Grand Crusader
Orders from the Grand Crusader
Ordinary Egg
Orendil's Cure
Orgrimmar Gift Collection
Orgrimmar Nougat
Orgrimmar Pledge Collection
Ornamental Mace
Ornate Blunderbuss
Ornate Bracers
Ornate Bronze Lockbox
Ornate Buckler
Ornate Buckler
Ornate Mirror
Ornate Mithril Boots
Ornate Mithril Breastplate
Ornate Mithril Gloves
Ornate Mithril Helm
Ornate Mithril Pants
Ornate Mithril Shoulders
Ornate Shackle Key
Ornate Spyglass
Ornate Thorium Handaxe
Ornate Warhammer
Orthas' Favorite Gold Tooth
Orwin's Shovel
Oslow's Toolbox
Osric's Crate
Osseous Agitator
Otherworldly Treasure
Otherworldly Treasure
Otherworldly Treasure
Otherworldly Treasure
Otherworldly Treasure
Otherworldly Treasure
Otherworldly Treasure
Otherworldly Treasure
Otherworldly Treasure
Otherworldly Treasure
Otherworldly Treasure
Ott's Masterwork
Otto's Head
Ouro's Intact Hide
Outfitter Belt
Outfitter Boots
Outfitter Gloves
Outlaw's Collar
Outrider Advanced Care Package
Outrider Basic Care Package
Outrider Leggings
Outrider Standard Care Package
Outrider's Bow
Outrider's Bow
Outrider's Bow
Outrider's Bow
Outrider's Bow
Outrider's Chain Leggings
Outrider's Leather Pants
Outrider's Lizardhide Pants
Outrider's Mail Leggings
Outrider's Plate Legguards
Outrider's Silk Leggings
Outrunner's Bow
Outrunner's Bow
Outrunner's Bow
Outrunner's Bow
Outrunner's Bow
Outrunner's Pauldrons
Overcharged Portal Tuner
Overdue Package
Overgrown Cuffs
Overlinked Chain Armor
Overlinked Chain Belt
Overlinked Chain Boots
Overlinked Chain Bracers
Overlinked Chain Cloak
Overlinked Chain Gloves
Overlinked Chain Pants
Overlinked Chain Shoulderpads
Overlinked Coif
Overlord Ror's Claw
Overseer's Keyring
Overseer's License
Overseer's Ring
Overseer's Whistle
Oversized Ogre's Mittens
Overspark's Pledge of Secrecy
Overspark's Signed Pledge
Owatanka's Tailspike
Owl Bracers
Owl's Disk
Owlbeard Bracers
Owlbeast Hide Gloves
Owlsight Rifle
Pachimari
Pack of Apprentice Supplies
Pack of Artisan Supplies
Pack of Expert Supplies
Pack of Journeyman Supplies
Package for Stormpike
Package of Cards
Package of Empty Ooze Containers
Package of Pristine Pelts
Packaged Tonics
Packet of Tharlendris Seeds
Packmule Treat
Padded Armor
Padded Belt
Padded Boots
Padded Bracers
Padded Gloves
Padded Lamellar Boots
Padded Lining
Padded Pants
Pagan Mantle
Pagan Rod
Pagan Vest
Painted Chain Belt
Painted Chain Gloves
Painted Chain Leggings
Painted Gnoll Armband
Pale Ghoulfish
Pale Leggings
Palestrider Gloves
Palm Frond Mantle
Palomino
Palomino Bridle
Pamela's Doll
Pamela's Doll's Head
Pamela's Doll's Left Side
Pamela's Doll's Right Side
Panda Collar
Panda Collar
Panda Collar
Panic Hands
Panther Armor
Panther Cage Key
Panther Hide Sack
Panther Hunter Leggings
Parachute Cloak
Parachute-Priest Pager
Parcel of Cards
Parcel of Mail
Parcel of Mail
Parcel of Supplies
Parchment of Chaos
Parchment of Darkness
Pardoc Grips
Parker's Lunch
Parrot Cage (Cockatiel)
Parrot Cage (Green Wing Macaw)
Parrot Cage (Hyacinth Macaw)
Parrot Cage (Senegal)
Parrot Droppings
Partial Mystical Notes
Partial Spell Notes
Partial Spell Notes
Partial Spell Notes
Partially Digested Collar
Partially Digested Journal Page
Partially Digested Meat
Partially Filled Vessel
Partially-Digested Plate Armor
Party Grenade
Patch of Bat Hair
Patch of Duskwing's Fur
Patch of Fine Fur
Patch of Tainted Skin
Patched Cloak
Patched Leather Belt
Patched Leather Boots
Patched Leather Bracers
Patched Leather Gloves
Patched Leather Jerkin
Patched Leather Pants
Patched Leather Shoulderpads
Patched Pants
Patchwing Pants
Patchwork Armor
Patchwork Belt
Patchwork Bracers
Patchwork Cloak
Patchwork Gloves
Patchwork Leggings
Patchwork Pants
Patchwork Shoes
Patchy Pants
Pathfinder's Clearway
Patrol Orders
Pattern: Admiral's Hat
Pattern: Argent Boots
Pattern: Argent Boots
Pattern: Argent Shoulders
Pattern: Argent Shoulders
Pattern: Azure Gustwoven Belt
Pattern: Azure Gustwoven Boots
Pattern: Azure Gustwoven Bracers
Pattern: Azure Gustwoven Gloves
Pattern: Azure Gustwoven Harness
Pattern: Azure Gustwoven Hood
Pattern: Azure Gustwoven Spaulders
Pattern: Azure Gustwoven Trousers
Pattern: Azure Shoulders
Pattern: Azure Silk Cloak
Pattern: Azure Silk Gloves
Pattern: Azure Stormsewn Cord
Pattern: Azure Stormsewn Cowl
Pattern: Azure Stormsewn Cuffs
Pattern: Azure Stormsewn Epaulets
Pattern: Azure Stormsewn Handwraps
Pattern: Azure Stormsewn Leggings
Pattern: Azure Stormsewn Shoes
Pattern: Azure Stormsewn Vest
Pattern: Azure Windraveled Armguards
Pattern: Azure Windraveled Cover
Pattern: Azure Windraveled Drapes
Pattern: Azure Windraveled Footwraps
Pattern: Azure Windraveled Jerkin
Pattern: Azure Windraveled Mitts
Pattern: Azure Windraveled Pants
Pattern: Azure Windraveled Strap
Pattern: Barbaric Belt
Pattern: Barbaric Bracers
Pattern: Barbaric Gloves
Pattern: Barbaric Leggings
Pattern: Beastculler's Adaptive Bracers
Pattern: Beastculler's Adaptive Vest
Pattern: Beastculler's Adaptive Wrap
Pattern: Beastmender's Adaptive Girdle
Pattern: Beastmender's Adaptive Robe
Pattern: Beastmender's Adaptive Wristlinks
Pattern: Belt of the Archmage
Pattern: Big Bag of Enchantment
Pattern: Big Voodoo Cloak
Pattern: Big Voodoo Mask
Pattern: Big Voodoo Mask
Pattern: Big Voodoo Pants
Pattern: Big Voodoo Robe
Pattern: Big Voodoo Robe
Pattern: Bileblister Boots
Pattern: Bileblister Claws
Pattern: Bileblister Girdle
Pattern: Black Cord
Pattern: Black Dragonscale Boots
Pattern: Black Dragonscale Breastplate
Pattern: Black Dragonscale Helm
Pattern: Black Dragonscale Leggings
Pattern: Black Dragonscale Shoulders
Pattern: Black Gloves
Pattern: Black Handwraps
Pattern: Black Sandals
Pattern: Black Silk Pack
Pattern: Black Slippers
Pattern: Black Swashbuckler's Shirt
Pattern: Black Waistcord
Pattern: Black Whelp Cloak
Pattern: Black Whelp Slippers
Pattern: Black Whelp Tunic
Pattern: Blood Tiger Breastplate
Pattern: Blood Tiger Shoulders
Pattern: Bloodvine Boots
Pattern: Bloodvine Leggings
Pattern: Bloodvine Vest
Pattern: Blue Dragonscale Breastplate
Pattern: Blue Dragonscale Helm
Pattern: Blue Dragonscale Shoulders
Pattern: Blue Linen Robe
Pattern: Blue Linen Vest
Pattern: Blue Overalls
Pattern: Blue Suede Armor
Pattern: Blue Suede Belt
Pattern: Blue Suede Bracers
Pattern: Blue Suede Gloves
Pattern: Blue Suede Hat
Pattern: Blue Suede Pants
Pattern: Blue Suede Shoes
Pattern: Blue Suede Shoulders
Pattern: Boots of Conviction
Pattern: Boots of the Enchanter
Pattern: Boots of the Enchanter
Pattern: Bottomless Bag
Pattern: Bottomless Bag
Pattern: Bottomless Reagent Bag
Pattern: Brawler's Leather Armor
Pattern: Brawler's Leather Belt
Pattern: Brawler's Leather Boots
Pattern: Brawler's Leather Gloves
Pattern: Brawler's Leather Helm
Pattern: Brawler's Leather Hood
Pattern: Brawler's Leather Legguards
Pattern: Brawler's Leather Pants
Pattern: Brawler's Leather Tunic
Pattern: Bright Yellow Shirt
Pattern: Brightcloth Cloak
Pattern: Brightcloth Gloves
Pattern: Brightcloth Pants
Pattern: Brightcloth Robe
Pattern: Brilliant Chromatic Cloak
Pattern: Broodwatcher's Belt
Pattern: Broodwatcher's Clenchers
Pattern: Broodwatcher's Treaders
Pattern: Cenarion Herb Bag
Pattern: Centaur Hoofwarmers
Pattern: Charged Scorpid Belt
Pattern: Charged Scorpid Boots
Pattern: Charged Scorpid Bracers
Pattern: Charged Scorpid Gauntlets
Pattern: Charged Scorpid Helm
Pattern: Charged Scorpid Leggings
Pattern: Charged Scorpid Shoulders
Pattern: Charged Scorpid Vest
Pattern: Chimeric Boots
Pattern: Chimeric Gloves
Pattern: Chimeric Leggings
Pattern: Chimeric Vest
Pattern: Chromatic Cloak
Pattern: Chromatic Gauntlets
Pattern: Cindercloth Cloak
Pattern: Cindercloth Gloves
Pattern: Cindercloth Pants
Pattern: Cindercloth Vest
Pattern: Cloak of Earth and Sky
Pattern: Cloak of Fire
Pattern: Cloak of Warding
Pattern: Cloudy Gustwoven Belt
Pattern: Cloudy Gustwoven Boots
Pattern: Cloudy Gustwoven Bracers
Pattern: Cloudy Gustwoven Gloves
Pattern: Cloudy Gustwoven Harness
Pattern: Cloudy Gustwoven Hood
Pattern: Cloudy Gustwoven Spaulders
Pattern: Cloudy Gustwoven Trousers
Pattern: Cloudy Stormsewn Cord
Pattern: Cloudy Stormsewn Cowl
Pattern: Cloudy Stormsewn Cuffs
Pattern: Cloudy Stormsewn Epaulets
Pattern: Cloudy Stormsewn Handwraps
Pattern: Cloudy Stormsewn Leggings
Pattern: Cloudy Stormsewn Shoes
Pattern: Cloudy Stormsewn Vest
Pattern: Cloudy Windraveled Armguards
Pattern: Cloudy Windraveled Cover
Pattern: Cloudy Windraveled Drapes
Pattern: Cloudy Windraveled Footwraps
Pattern: Cloudy Windraveled Jerkin
Pattern: Cloudy Windraveled Mitts
Pattern: Cloudy Windraveled Pants
Pattern: Cloudy Windraveled Strap
Pattern: Colorful Kilt
Pattern: Comfortable Leather Hat
Pattern: Core Armor Kit
Pattern: Core Felcloth Bag
Pattern: Corehound Belt
Pattern: Corehound Boots
Pattern: Crimson Dawnwoven Bag
Pattern: Crimson Silk Cloak
Pattern: Crimson Silk Robe
Pattern: Crimson Silk Robe
Pattern: Crimson Silk Shoulders
Pattern: Crimson Silk Shoulders
Pattern: Crusader's Knapsack
Pattern: Dark Leather Boots
Pattern: Dark Leather Gloves
Pattern: Dark Leather Shoulders
Pattern: Dark Leather Tunic
Pattern: Dark Silk Shirt
Pattern: Dawn Armor
Pattern: Dawn Treaders
Pattern: Defender's Leather Armor
Pattern: Defender's Leather Belt
Pattern: Defender's Leather Boots
Pattern: Defender's Leather Gloves
Pattern: Defender's Leather Helm
Pattern: Defender's Leather Hood
Pattern: Defender's Leather Kilt
Pattern: Defender's Leather Pants
Pattern: Defender's Leather Tunic
Pattern: Demonheart Boots
Pattern: Demonheart Gloves
Pattern: Demonheart Leggings
Pattern: Demonheart Spaulders
Pattern: Deviate Scale Belt
Pattern: Deviate Scale Cloak
Pattern: Deviate Scale Gloves
Pattern: Devilcore Gauntlets
Pattern: Devilcore Leggings
Pattern: Devilsaur Gauntlets
Pattern: Devilsaur Leggings
Pattern: Dinodestroyer's Adaptive Belt
Pattern: Dinodestroyer's Adaptive Chestguard
Pattern: Dinodestroyer's Adaptive Wrists
Pattern: Dinomender's Adaptive Chain
Pattern: Dinomender's Adaptive Tunic
Pattern: Dinomender's Adaptive Wrists
Pattern: Dusky Boots
Pattern: Dusky Leather Leggings
Pattern: Earthen Leather Shoulders
Pattern: Earthen Leggings
Pattern: Earthen Silk Belt
Pattern: Earthen Silk Belt
Pattern: Earthen Silk Cuffs
Pattern: Earthen Silk Gloves
Pattern: Earthen Silk Hood
Pattern: Earthen Silk Shoulders
Pattern: Earthen Silk Slippers
Pattern: Earthenweave Boots
Pattern: Earthenweave Cord
Pattern: Earthenweave Crown
Pattern: Earthenweave Cuffs
Pattern: Earthenweave Gloves
Pattern: Earthenweave Leggings
Pattern: Earthenweave Mantle
Pattern: Earthenweave Vest
Pattern: Elderwild Pants
Pattern: Elderwild Waistcord
Pattern: Embroidered Belt of the Archmage
Pattern: Enchanted Mageweave Pouch
Pattern: Enchanted Runecloth Bag
Pattern: Enchanter's Cowl
Pattern: Enchanter's Cowl
Pattern: Eternity Pauldrons
Pattern: Faintly Glowing Leather
Pattern: Fel Cape
Pattern: Felblood Soul Bag
Pattern: Felcloth Boots
Pattern: Felcloth Gloves
Pattern: Felcloth Hood
Pattern: Felcloth Pants
Pattern: Felcloth Robe
Pattern: Felcloth Shoulders
Pattern: Festival Dress
Pattern: Festival Suit
Pattern: Fiery Cord
Pattern: Fiery Gloves
Pattern: Fiery Handwraps
Pattern: Fiery Sandals
Pattern: Fiery Slippers
Pattern: Fiery Waistcord
Pattern: Filigreed Flame Circlet
Pattern: Filigreed Flame Gown
Pattern: Filigreed Flame Leggings
Pattern: Filigreed Pearly Circlet
Pattern: Filigreed Pearly Gown
Pattern: Filigreed Pearly Leggings
Pattern: Filigreed Pristine Circlet
Pattern: Filigreed Pristine Gown
Pattern: Filigreed Pristine Leggings
Pattern: Filigreed Shadow Circlet
Pattern: Filigreed Shadow Gown
Pattern: Filigreed Shadow Leggings
Pattern: Filigreed Shining Circlet
Pattern: Filigreed Shining Gown
Pattern: Filigreed Shining Leggings
Pattern: Filigreed Silky Circlet
Pattern: Filigreed Silky Gown
Pattern: Filigreed Silky Leggings
Pattern: Fine Leather Boots
Pattern: Fine Leather Gloves
Pattern: Fine Leather Pants
Pattern: Flame Boots
Pattern: Flame Circlet
Pattern: Flame Gloves
Pattern: Flame Gown
Pattern: Flame Leggings
Pattern: Flame Sash
Pattern: Flarecore Gloves
Pattern: Flarecore Leggings
Pattern: Flarecore Mantle
Pattern: Flarecore Robe
Pattern: Flarecore Wraps
Pattern: Forceful Heavy Armor Kit
Pattern: Forceful Medium Armor Kit
Pattern: Forceful Rugged Armor Kit
Pattern: Forceful Thick Armor Kit
Pattern: Frostsaber Boots
Pattern: Frostsaber Gloves
Pattern: Frostsaber Leggings
Pattern: Frostsaber Tunic
Pattern: Frostweave Gloves
Pattern: Frostweave Pants
Pattern: Frostweave Robe
Pattern: Frostweave Tunic
Pattern: Frothing Cord
Pattern: Frothing Gloves
Pattern: Frothing Handwraps
Pattern: Frothing Sandals
Pattern: Frothing Slippers
Pattern: Frothing Waistcord
Pattern: Gaea's Embrace
Pattern: Gem-studded Leather Belt
Pattern: Ghostweave Belt
Pattern: Ghostweave Boots
Pattern: Ghostweave Cord
Pattern: Ghostweave Gloves
Pattern: Ghostweave Hood
Pattern: Ghostweave Mantle
Pattern: Ghostweave Pants
Pattern: Ghostweave Vest
Pattern: Gilded Cord
Pattern: Gilded Gloves
Pattern: Gilded Handwraps
Pattern: Gilded Sandals
Pattern: Gilded Slippers
Pattern: Gilded Waistcord
Pattern: Girdle of Arcane Insight
Pattern: Girdle of Insight
Pattern: Gloves of Conviction
Pattern: Gloves of Spell Mastery
Pattern: Gloves of the Greatfather
Pattern: Glowing Gneuro-Linked Cowl
Pattern: Glowing Hyperconductive Scale Coif
Pattern: Gneuro-Conductive Channeler's Hood
Pattern: Gneuro-Linked Arcano-Filament Monocle
Pattern: Golden Cord
Pattern: Golden Gloves
Pattern: Golden Handwraps
Pattern: Golden Mantle of the Dawn
Pattern: Golden Mantle of the Dawn
Pattern: Golden Sandals
Pattern: Golden Slippers
Pattern: Golden Waistcord
Pattern: Gray Woolen Robe
Pattern: Greater Adept's Robe
Pattern: Green Dragonscale Breastplate
Pattern: Green Dragonscale Leggings
Pattern: Green Holiday Shirt
Pattern: Green Leather Armor
Pattern: Green Silk Armor
Pattern: Green Silk Pack
Pattern: Green Whelp Armor
Pattern: Green Whelp Bracers
Pattern: Green Winter Clothes
Pattern: Green Woolen Bag
Pattern: Grimstitch Boots
Pattern: Grimstitch Gloves
Pattern: Grimstitch Pants
Pattern: Grimstitch Spaulders
Pattern: Grovekeeper Boots
Pattern: Grovekeeper Gauntlets
Pattern: Grovekeeper Grips
Pattern: Grovekeeper Handguards
Pattern: Grovekeeper Kilt
Pattern: Grovekeeper Leggings
Pattern: Grovekeeper Legguards
Pattern: Grovekeeper Mantle
Pattern: Grovekeeper Mitts
Pattern: Grovekeeper Pauldrons
Pattern: Grovekeeper Sandals
Pattern: Grovekeeper Shoulderpads
Pattern: Grovekeeper Spaulders
Pattern: Grovekeeper Stompers
Pattern: Grovekeeper Treads
Pattern: Grovekeeper Trousers
Pattern: Guardian Armor
Pattern: Guardian Belt
Pattern: Guardian Belt
Pattern: Guardian Cloak
Pattern: Guardian Leather Bracers
Pattern: Guardian Leather Bracers
Pattern: Handguards of Conviction
Pattern: Hands of Darkness
Pattern: Hardened Black Dragonscale Breastplate
Pattern: Hardened Black Dragonscale Leggings
Pattern: Hardened Black Dragonscale Shoulders
Pattern: Heavy Earthen Gloves
Pattern: Heavy Leather Ball
Pattern: Heavy Scorpid Belt
Pattern: Heavy Scorpid Boots
Pattern: Heavy Scorpid Bracers
Pattern: Heavy Scorpid Gauntlets
Pattern: Heavy Scorpid Helm
Pattern: Heavy Scorpid Leggings
Pattern: Heavy Scorpid Shoulders
Pattern: Heavy Scorpid Vest
Pattern: Heavy Timbermaw Belt
Pattern: Heavy Timbermaw Boots
Pattern: Heavy Woolen Cloak
Pattern: Helm of the Great Chief
Pattern: Herbalist's Gloves
Pattern: Hide of the Wild
Pattern: Hillman's Belt
Pattern: Hillman's Leather Boots
Pattern: Hillman's Leather Vest
Pattern: Hivethrasher's Boots
Pattern: Hivethrasher's Claws
Pattern: Hivethrasher's Girdle
Pattern: Honed Blue Dragonscale Breastplate
Pattern: Honed Blue Dragonscale Shoulders
Pattern: Hyperconductive Arcano-Filament
Pattern: Icy Cloak
Pattern: Incandescent Mooncloth Circlet
Pattern: Incandescent Mooncloth Leggings
Pattern: Incandescent Mooncloth Robe
Pattern: Incandescent Mooncloth Vest
Pattern: Inferno Gloves
Pattern: Invoker's Cord
Pattern: Invoker's Mantle
Pattern: Invulnerable Mail
Pattern: Ironfeather Breastplate
Pattern: Ironfeather Leggings
Pattern: Ironfeather Shoulders
Pattern: Kodo Hide Bag
Pattern: Lava Belt
Pattern: Lavender Mageweave Shirt
Pattern: Leather-Reinforced Runecloth Bag
Pattern: Leggings of Conviction
Pattern: Light Leather Reagent Bag
Pattern: Linen Reagent Bag
Pattern: Living Breastplate
Pattern: Living Crown
Pattern: Living Green Dragonscale Breastplate
Pattern: Living Green Dragonscale Gauntlets
Pattern: Living Green Dragonscale Leggings
Pattern: Living Leggings
Pattern: Living Shoulders
Pattern: Mageweave Reagent Bag
Pattern: Mana-infused Cord
Pattern: Manaflare Boots
Pattern: Manaflare Gloves
Pattern: Manaflare Mantle
Pattern: Manaflare Pants
Pattern: Mantle of Conviction
Pattern: Mantle of the Timbermaw
Pattern: Mastercrafted Shifting Cloak
Pattern: Masterwork Volcanic Breastplate
Pattern: Masterwork Volcanic Leggings
Pattern: Masterwork Volcanic Shoulders
Pattern: Mender's Leather Belt
Pattern: Mender's Leather Boots
Pattern: Mender's Leather Bracers
Pattern: Mender's Leather Gauntlets
Pattern: Mender's Leather Gloves
Pattern: Mender's Leather Shoes
Pattern: Mender's Leather Shoulders
Pattern: Mender's Leather Waistguard
Pattern: Mender's Mail Belt
Pattern: Mender's Mail Boots
Pattern: Mender's Mail Bracers
Pattern: Mender's Mail Gauntlets
Pattern: Mender's Mail Sabatons
Pattern: Mender's Mail Shoulders
Pattern: Might of the Timbermaw
Pattern: Molten Belt
Pattern: Molten Helm
Pattern: Mongoose Boots
Pattern: Mooncloth
Pattern: Mooncloth Bag
Pattern: Mooncloth Circlet
Pattern: Mooncloth Gloves
Pattern: Mooncloth Leggings
Pattern: Mooncloth Reagent Bag
Pattern: Mooncloth Robe
Pattern: Mooncloth Shoulders
Pattern: Mooncloth Vest
Pattern: Moonglow Boots
Pattern: Moonglow Vest
Pattern: Mourning Handguards
Pattern: Murloc Scale Belt
Pattern: Murloc Scale Bracers
Pattern: Murloc Scale Breastplate
Pattern: Murloc Scale Shoes
Pattern: Mystic Heavy Armor Kit
Pattern: Mystic Medium Armor Kit
Pattern: Mystic Rugged Armor Kit
Pattern: Mystic Thick Armor Kit
Pattern: Netherflame Cuffs
Pattern: Netherflame Shoulders
Pattern: Netherfroth Cuffs
Pattern: Netherfroth Shoulders
Pattern: Nethergeld Cuffs
Pattern: Nethergeld Shoulders
Pattern: Netherlight Cuffs
Pattern: Netherlight Shoulders
Pattern: Netherpearl Cuffs
Pattern: Netherpearl Shoulders
Pattern: Nethershine Cuffs
Pattern: Nethershine Shoulders
Pattern: Nightscape Cloak
Pattern: Nightscape Shoulders
Pattern: Novice Arcanist's Sash
Pattern: Novice Ardent's Sash
Pattern: Orange Martial Shirt
Pattern: Outlaw's Collar
Pattern: Pants of Conviction
Pattern: Pauldrons of Conviction
Pattern: Pearly Boots
Pattern: Pearly Circlet
Pattern: Pearly Gloves
Pattern: Pearly Gown
Pattern: Pearly Leggings
Pattern: Pearly Sash
Pattern: Phoenix Bindings
Pattern: Phoenix Gloves
Pattern: Phoenix Pants
Pattern: Pilferer's Gloves
Pattern: Pink Mageweave Shirt
Pattern: Primal Batskin Bracers
Pattern: Primal Batskin Gloves
Pattern: Primal Batskin Jerkin
Pattern: Pristine Boots
Pattern: Pristine Circlet
Pattern: Pristine Gloves
Pattern: Pristine Gown
Pattern: Pristine Leggings
Pattern: Pristine Sash
Pattern: Pristine Scorpid Leggings
Pattern: Prowler's Leather Belt
Pattern: Prowler's Leather Boots
Pattern: Prowler's Leather Bracers
Pattern: Prowler's Leather Gauntlets
Pattern: Prowler's Leather Gloves
Pattern: Prowler's Leather Shoes
Pattern: Prowler's Leather Shoulders
Pattern: Prowler's Leather Waistguard
Pattern: Rad-Resistant Scale Hood
Pattern: Radiant Cord
Pattern: Radiant Gloves
Pattern: Radiant Handwraps
Pattern: Radiant Sandals
Pattern: Radiant Slippers
Pattern: Radiant Waistcord
Pattern: Raptor Hide Belt
Pattern: Raptor Hide Harness
Pattern: Red Dragonscale Breastplate
Pattern: Red Dragonscale Leggings
Pattern: Red Linen Bag
Pattern: Red Linen Robe
Pattern: Red Linen Vest
Pattern: Red Mageweave Gloves
Pattern: Red Mageweave Headband
Pattern: Red Mageweave Pants
Pattern: Red Mageweave Shoulders
Pattern: Red Mageweave Vest
Pattern: Red Whelp Gloves
Pattern: Red Winter Clothes
Pattern: Red Woolen Bag
Pattern: Red Woolen Boots
Pattern: Reinforced Woolen Shoulders
Pattern: Rich Purple Silk Shirt
Pattern: Rime-encrusted Boots
Pattern: Robe of the Archmage
Pattern: Robe of the Void
Pattern: Robe of Winter Night
Pattern: Robes of Arcana
Pattern: Robes of Fiery Devastation
Pattern: Rugged Leather Pants
Pattern: Runecloth Bag
Pattern: Runecloth Boots
Pattern: Runecloth Cloak
Pattern: Runecloth Cuffs
Pattern: Runecloth Gloves
Pattern: Runecloth Headband
Pattern: Runecloth Pants
Pattern: Runecloth Reagent Bag
Pattern: Runecloth Robe
Pattern: Runecloth Shoulders
Pattern: Runecloth Tunic
Pattern: Runed Stygian Belt
Pattern: Runed Stygian Boots
Pattern: Runed Stygian Leggings
Pattern: Runic Leather Armor
Pattern: Runic Leather Belt
Pattern: Runic Leather Bracers
Pattern: Runic Leather Gauntlets
Pattern: Runic Leather Headband
Pattern: Runic Leather Pants
Pattern: Runic Leather Shoulders
Pattern: Satchel of Cenarius
Pattern: Scalegut Belt
Pattern: Scalegut Clenchers
Pattern: Scalegut Treaders
Pattern: Scarlet Ammo Pouch
Pattern: Scarlet Augur's Cuffs
Pattern: Scarlet Augur's Hood
Pattern: Scarlet Augur's Leggings
Pattern: Scarlet Augur's Mantle
Pattern: Scarlet Augur's Mitts
Pattern: Scarlet Augur's Soles
Pattern: Scarlet Augur's Strap
Pattern: Scarlet Augur's Vestments
Pattern: Scarlet Huntsman's Boots
Pattern: Scarlet Huntsman's Chain
Pattern: Scarlet Huntsman's Clasp
Pattern: Scarlet Huntsman's Coif
Pattern: Scarlet Huntsman's Handguards
Pattern: Scarlet Huntsman's Legguards
Pattern: Scarlet Huntsman's Pauldrons
Pattern: Scarlet Huntsman's Wristguards
Pattern: Scarlet Infiltrator's Bandana
Pattern: Scarlet Infiltrator's Belt
Pattern: Scarlet Infiltrator's Bracers
Pattern: Scarlet Infiltrator's Gloves
Pattern: Scarlet Infiltrator's Shoes
Pattern: Scarlet Infiltrator's Shoulderpads
Pattern: Scarlet Infiltrator's Trousers
Pattern: Scarlet Infiltrator's Vest
Pattern: Scarlet Quiver
Pattern: Shadow Boots
Pattern: Shadow Circlet
Pattern: Shadow Gloves
Pattern: Shadow Gown
Pattern: Shadow Hood
Pattern: Shadow Leggings
Pattern: Shadow Sash
Pattern: Shadoweave Mask
Pattern: Shadowskin Gloves
Pattern: Shifting Cloak
Pattern: Shining Boots
Pattern: Shining Circlet
Pattern: Shining Gloves
Pattern: Shining Gown
Pattern: Shining Leggings
Pattern: Shining Sash
Pattern: Silk Reagent Bag
Pattern: Silky Boots
Pattern: Silky Circlet
Pattern: Silky Gloves
Pattern: Silky Gown
Pattern: Silky Leggings
Pattern: Silky Sash
Pattern: Skirmisher's Leather Belt
Pattern: Skirmisher's Leather Gloves
Pattern: Skirmisher's Mail Belt
Pattern: Skirmisher's Mail Boots
Pattern: Skirmisher's Mail Bracers
Pattern: Skirmisher's Mail Gauntlets
Pattern: Skirmisher's Mail Sabatons
Pattern: Skirmisher's Mail Shoulders
Pattern: Skulker's Leather Belt
Pattern: Skulker's Leather Boots
Pattern: Skulker's Leather Bracers
Pattern: Skulker's Leather Gauntlets
Pattern: Skulker's Leather Gloves
Pattern: Skulker's Leather Shoes
Pattern: Skulker's Leather Shoulder
Pattern: Skulker's Leather Waistguard
Pattern: Skycaller's Leather Belt
Pattern: Skycaller's Leather Boots
Pattern: Skycaller's Leather Bracers
Pattern: Skycaller's Leather Gauntlets
Pattern: Skycaller's Leather Gloves
Pattern: Skycaller's Leather Shoes
Pattern: Skycaller's Leather Shoulders
Pattern: Skycaller's Leather Waistguard
Pattern: Skycaller's Mail Belt
Pattern: Skycaller's Mail Boots
Pattern: Skycaller's Mail Bracers
Pattern: Skycaller's Mail Gauntlets
Pattern: Skycaller's Mail Sabatons
Pattern: Skycaller's Mail Shoulders
Pattern: Slimeslayer's Adaptive Cord
Pattern: Slimeslayer's Adaptive Cuffs
Pattern: Slimeslayer's Adaptive Robes
Pattern: Slimetender's Adaptive Belt
Pattern: Slimetender's Adaptive Bracers
Pattern: Slimetender's Adaptive Tunic
Pattern: Soul Pouch
Pattern: Spider Belt
Pattern: Spider Silk Slippers
Pattern: Spiritcaller Boots
Pattern: Spiritcaller Epaulets
Pattern: Spiritcaller Gauntlets
Pattern: Spiritcaller Gloves
Pattern: Spiritcaller Greaves
Pattern: Spiritcaller Grips
Pattern: Spiritcaller Kilt
Pattern: Spiritcaller Leggings
Pattern: Spiritcaller Mantle
Pattern: Spiritcaller Pants
Pattern: Spiritcaller Spaulders
Pattern: Spiritcaller Treads
Pattern: Stalker's Leather Belt
Pattern: Stalker's Leather Gloves
Pattern: Stalker's Mail Belt
Pattern: Stalker's Mail Boots
Pattern: Stalker's Mail Bracers
Pattern: Stalker's Mail Gauntlets
Pattern: Stalker's Mail Sabatons
Pattern: Stalker's Mail Shoulders
Pattern: Star Belt
Pattern: Storm Gauntlets
Pattern: Stormcloth Boots
Pattern: Stormcloth Gloves
Pattern: Stormcloth Headband
Pattern: Stormcloth Pants
Pattern: Stormcloth Shoulders
Pattern: Stormcloth Vest
Pattern: Stormrider's Leather Armor
Pattern: Stormrider's Leather Belt
Pattern: Stormrider's Leather Boots
Pattern: Stormrider's Leather Gloves
Pattern: Stormrider's Leather Helm
Pattern: Stormrider's Leather Hood
Pattern: Stormrider's Leather Kilt
Pattern: Stormrider's Leather Pants
Pattern: Stormrider's Leather Tunic
Pattern: Stormshroud Armor
Pattern: Stormshroud Gloves
Pattern: Stormshroud Pants
Pattern: Stormshroud Shoulders
Pattern: Stylish Blue Shirt
Pattern: Stylish Green Shirt
Pattern: Supple Scorpid Belt
Pattern: Supple Scorpid Boots
Pattern: Supple Scorpid Bracers
Pattern: Supple Scorpid Helm
Pattern: Supple Scorpid Leggings
Pattern: Supple Scorpid Sabatons
Pattern: Supple Scorpid Shoulders
Pattern: Supple Scorpid Vest
Pattern: Swarmtender's Cord
Pattern: Swarmtender's Footpads
Pattern: Swarmtender's Gloves
Pattern: Swift Boots
Pattern: Swift Flight Bracers
Pattern: Swift Flight Vambraces
Pattern: Sylvan Crown
Pattern: Sylvan Shoulders
Pattern: Sylvan Vest
Pattern: Thick Murloc Armor
Pattern: Timbermaw Brawlers
Pattern: Timbermaw Tunic
Pattern: Tooled Leather Armor
Pattern: Tooled Leather Belt
Pattern: Tooled Leather Boots
Pattern: Tooled Leather Bracers
Pattern: Tooled Leather Crown
Pattern: Tooled Leather Epaulets
Pattern: Tooled Leather Gauntlets
Pattern: Tooled Leather Pants
Pattern: Totemic Leather Armor
Pattern: Totemic Leather Belt
Pattern: Totemic Leather Boots
Pattern: Totemic Leather Gloves
Pattern: Totemic Leather Helm
Pattern: Totemic Leather Hood
Pattern: Totemic Leather Leggings
Pattern: Totemic Leather Pants
Pattern: Totemic Leather Tunic
Pattern: Tough Scorpid Boots
Pattern: Tough Scorpid Bracers
Pattern: Tough Scorpid Breastplate
Pattern: Tough Scorpid Gloves
Pattern: Tough Scorpid Helm
Pattern: Tough Scorpid Leggings
Pattern: Tough Scorpid Shoulders
Pattern: Tranquil Wristguards
Pattern: Trapper's Leather Armor
Pattern: Trapper's Leather Belt
Pattern: Trapper's Leather Boots
Pattern: Trapper's Leather Gloves
Pattern: Trapper's Leather Helm
Pattern: Trapper's Leather Hood
Pattern: Trapper's Leather Legguards
Pattern: Trapper's Leather Pants
Pattern: Trapper's Leather Tunic
Pattern: Treads of Conviction
Pattern: Truefaith Gloves
Pattern: Truefaith Vestments
Pattern: Turtle Scale Gloves
Pattern: Turtle Scale Gloves
Pattern: Tuxedo Jacket
Pattern: Tuxedo Pants
Pattern: Tuxedo Shirt
Pattern: Venomspew Cord
Pattern: Venomspew Footpads
Pattern: Venomspew Gloves
Pattern: Volcanic Breastplate
Pattern: Volcanic Leggings
Pattern: Volcanic Shoulders
Pattern: Warbear Harness
Pattern: Warbear Harness
Pattern: Warbear Helm
Pattern: Warbear Woolies
Pattern: Warden's Leather Belt
Pattern: Warden's Leather Boots
Pattern: Warden's Leather Bracers
Pattern: Warden's Leather Gauntlets
Pattern: Warden's Leather Gloves
Pattern: Warden's Leather Shoes
Pattern: Warden's Leather Shoulders
Pattern: Warden's Leather Waistguard
Pattern: White Bandit Mask
Pattern: White Leather Jerkin
Pattern: White Wedding Dress
Pattern: Wicked Leather Armor
Pattern: Wicked Leather Belt
Pattern: Wicked Leather Boots
Pattern: Wicked Leather Bracers
Pattern: Wicked Leather Gauntlets
Pattern: Wicked Leather Headband
Pattern: Wicked Leather Pants
Pattern: Wicked Leather Shoulders
Pattern: Wild Leather Armor Kit
Pattern: Wild Leather Boots
Pattern: Wild Leather Cloak
Pattern: Wild Leather Helmet
Pattern: Wild Leather Leggings
Pattern: Wild Leather Shoulders
Pattern: Wild Leather Vest
Pattern: Wildstalker's Gauntlets
Pattern: Wildstalker's Greaves
Pattern: Wildstalker's Legguards
Pattern: Wildstalker's Spaulders
Pattern: Wildthorn Mail
Pattern: Winter Boots
Pattern: Wisdom of the Timbermaw
Pattern: Wisdom's Leather Armor
Pattern: Wisdom's Leather Belt
Pattern: Wisdom's Leather Boots
Pattern: Wisdom's Leather Gloves
Pattern: Wisdom's Leather Helm
Pattern: Wisdom's Leather Hood
Pattern: Wisdom's Leather Leggings
Pattern: Wisdom's Leather Pants
Pattern: Wisdom's Leather Tunic
Pattern: Wizardweave Leggings
Pattern: Wizardweave Robe
Pattern: Wizardweave Turban
Pattern: Woolen Reagent Bag
Patterned Bronze Bracers
Pauldrons of Scaleslaying
Pauldrons of The Five Thunders
Pauldrons of the Unrelenting
Pauldrons of Vindication
Paw of Sin'Dall
Pawprint Tracing
Peace Tea
Peacebloom
Peacekeeper's Buckler
Peacekeeper's Legguards
Peacekeeper's Mail
Peacekeeper's Pickhammer
Pearl-clasped Cloak
Pearl-handled Dagger
Pearly Boots
Pearly Circlet
Pearly Gloves
Pearly Gown
Pearly Leggings
Pearly Sash
Pebble of Kajaro
Pebble of Kajaro
Pebble of Kajaro
Peeling the Onion
Peerless Eye
Pellet Gun
Pellet Rifle
Pelt Collecting for Beginners
Pelt Pants
Pendant of Forgotten Names
Pendant of Myzrael
Pendant of Shadow
Pendant of the Fallen Dragon
Pendant of the Qiraji Guardian
Pendant of the Sea Lion
Pendant of the Shifting Sands
Penitent's Cinch
Peon Sword
Perenolde Tiara
Perfect Courser Antler
Perfect Deviate Scale
Perfect Razormaw Egg
Perfect Yeti Hide
Performer's Wand
Perfume Bottle
Perishable Healing Potion
Perishable Lesser Healing Potion
Perishable Minor Healing Potion
Permanent Cerebral Cortex Compound
Permanent Gizzard Gum
Permanent Ground Scorpok Assay
Permanent Lung Juice Cocktail
Permanent R.O.I.D.S.
Permanent Sheen of Zanza
Permanent Spirit of Zanza
Permanent Swiftness of Zanza
Perpetual Purple Firework
Perrine's Boots
Personal Spellbook
Persuader
Pestilent Wand
Pestlezugg's Un'Goro Report
Pet Bombling
Pet Fish
Pet Rock
Pet Stone
Petrified Bark
Petrified Bark
Petrified Scarab
Phantasmal Blade
Phantasmal Blade
Phantasmal Shiv
Phantom Blade
Phial of Scrying
Philanthropist's Ring
Philosopher's Stone
Phoenix Bindings
Phoenix Gloves
Phoenix Pants
Phytoblade
Pickled Kodo Foot
Picture Book: Fun with Elementals
Piece of Coral
Piece of Krom'zar's Banner
Piece of Threshadon Carcass
Piercing Eye
Piglet's Collar
Pikeman Shield
Pile of Portiporters
Pile of Pylon Parts
Pile of Tarnished Gears
Pilfered Windstone
Pilferer's Gloves
Pincer Bites
Pine Nut Butter
Pine Salve
Pink Dye
Pink Mageweave Shirt
Pink Murloc Egg
Pinto Bridle
Pioneer Belt
Pioneer Boots
Pioneer Bracers
Pioneer Buckler
Pioneer Cloak
Pioneer Gloves
Pious Legwraps
Pirate's Eye Patch
Pirate's Footlocker
Pit Fighter's Shield
Pitchblende
Pitchfork
Pitchwood Wand
Pitted Defias Shortsword
Plague Doctor's Laboratory
Plague-Infested Quilboar Mane
Plaguebloom
Plaguecrusher Greaves
Plagued Cockroach
Plagued Flesh Sample
Plagued Soul Shard
Plagueheart Belt
Plagueheart Bindings
Plagueheart Circlet
Plagueheart Gloves
Plagueheart Leggings
Plagueheart Ring
Plagueheart Robe
Plagueheart Sandals
Plagueheart Shoulderpads
Plagueland Termites
Plaguelands Bleeding Heart
Plagues Deck
Plain Handwraps
Plain Letter
Plain Ol' Paletusk
Plain Robe
Plain Skirt
Plains Buzzard Feather
Plains Hunter Wristguards
Plainsguard Leggings
Plainstalker Tunic
Plainstrider Beak
Plainstrider Feather
Plainstrider Kidney
Plainstrider Meat
Plainstrider Scale
Plainstrider Talon
Plans: Acolyte's Boots
Plans: Acolyte's Chain Belt
Plans: Acolyte's Chain Helm
Plans: Acolyte's Chain Leggings
Plans: Acolyte's Chain Shirt
Plans: Acolyte's Gloves
Plans: Acolyte's Silvered Chain Helm
Plans: Acolyte's Silvered Chain Leggings
Plans: Acolyte's Silvered Chain Shirt
Plans: Annihilator
Plans: Arcanite Blacksmith Hammer
Plans: Arcanite Champion
Plans: Arcanite Reaper
Plans: Azerothium Legplates
Plans: Azure Skyforged Chain
Plans: Azure Skyforged Chainmail
Plans: Azure Skyforged Gauntlets
Plans: Azure Skyforged Greaves
Plans: Azure Skyforged Helm
Plans: Azure Skyforged Legguards
Plans: Azure Skyforged Pauldrons
Plans: Azure Skyforged Wristguards
Plans: Bagh Nakh
Plans: Barbaric Iron Boots
Plans: Barbaric Iron Breastplate
Plans: Barbaric Iron Gloves
Plans: Barbaric Iron Helm
Plans: Barbaric Iron Shoulders
Plans: Black Amnesty
Plans: Black Grasp of the Destroyer
Plans: Blackfury
Plans: Blackguard
Plans: Blazing Rapier
Plans: Blessed Plate Belt
Plans: Blessed Plate Boots
Plans: Blessed Plate Bracers
Plans: Blessed Plate Chest
Plans: Blessed Plate Gauntlet
Plans: Blessed Plate Helm
Plans: Blessed Plate Leggings
Plans: Blessed Plate Pauldrons
Plans: Bloodsoul Breastplate
Plans: Bloodsoul Gauntlets
Plans: Bloodsoul Shoulders
Plans: Blue Glittering Axe
Plans: Bold Dirk
Plans: Brass Knuckles
Plans: Breastplate of Salvation
Plans: Bronze Dory
Plans: Champion's Legplates
Plans: Charged Mithril Battleaxe
Plans: Cloudy Skyforged Chain
Plans: Cloudy Skyforged Chainmail
Plans: Cloudy Skyforged Gauntlets
Plans: Cloudy Skyforged Greaves
Plans: Cloudy Skyforged Helm
Plans: Cloudy Skyforged Legguards
Plans: Cloudy Skyforged Pauldrons
Plans: Cloudy Skyforged Wristguards
Plans: Clutchlord's Grips
Plans: Clutchlord's Stompers
Plans: Clutchlord's Support
Plans: Copper Chain Vest
Plans: Corruption
Plans: Cracked Blacksmith Hammer
Plans: Crusader's Boots
Plans: Crusader's Chain Belt
Plans: Crusader's Chain Helm
Plans: Crusader's Chain Leggings
Plans: Crusader's Chain Shirt
Plans: Crusader's Gloves
Plans: Crusader's Silvered Chain Helm
Plans: Crusader's Silvered Chain Leggings
Plans: Crusader's Silvered Chain Shirt
Plans: Dark Iron Boots
Plans: Dark Iron Bracers
Plans: Dark Iron Destroyer
Plans: Dark Iron Gauntlets
Plans: Dark Iron Helm
Plans: Dark Iron Leggings
Plans: Dark Iron Mail
Plans: Dark Iron Plate
Plans: Dark Iron Pulverizer
Plans: Dark Iron Reaver
Plans: Dark Iron Shoulders
Plans: Dark Iron Sunderer
Plans: Darkrune Breastplate
Plans: Darkrune Gauntlets
Plans: Darkrune Helm
Plans: Darksoul Breastplate
Plans: Darksoul Leggings
Plans: Darksoul Shoulders
Plans: Dawn's Edge
Plans: Dawnbringer Shoulders
Plans: Dazzling Mithril Rapier
Plans: Deadly Bronze Poniard
Plans: Demon Forged Breastplate
Plans: Depleted Thorium Sabatons
Plans: Earthcrusher's Adaptive Armguards
Plans: Earthcrusher's Adaptive Chestplate
Plans: Earthcrusher's Adaptive Girdle
Plans: Earthweaver's Adaptive Links
Plans: Earthweaver's Adaptive Plate
Plans: Earthweaver's Adaptive Waistguard
Plans: Ebon Hand
Plans: Ebon Shiv
Plans: Edge of Winter
Plans: Elemental Sharpening Stone
Plans: Enchanted Battlehammer
Plans: Enchanted Thorium Breastplate
Plans: Enchanted Thorium Helm
Plans: Enchanted Thorium Leggings
Plans: Enriched Thorium Breastplate
Plans: Enriched Thorium Helm
Plans: Enriched Thorium Leggings
Plans: Evergreen Shield
Plans: Fiery Chain Girdle
Plans: Fiery Chain Shoulders
Plans: Fiery Plate Gauntlets
Plans: Fiery Plate Gauntlets of the Hidden Technique
Plans: Finely-Enchanted Battlehammer
Plans: Forest Defender's Axe
Plans: Frost Tiger Blade
Plans: Frostguard
Plans: Gauntlets of Glory
Plans: Gemmed Copper Boots
Plans: Gemmed Copper Gauntlets
Plans: Girdle of the Dawn
Plans: Gloves of the Dawn
Plans: Glowing Copper Boots
Plans: Golden Iron Destroyer
Plans: Golden Scale Boots
Plans: Golden Scale Boots
Plans: Golden Scale Coif
Plans: Golden Scale Coif
Plans: Golden Scale Cuirass
Plans: Golden Scale Cuirass
Plans: Golden Scale Gauntlets
Plans: Golden Scale Gauntlets
Plans: Golden Scale Leggings
Plans: Golden Scale Leggings
Plans: Golden Scale Shoulders
Plans: Golden Scale Shoulders
Plans: Goregasher Grips
Plans: Goregasher Stompers
Plans: Goregasher Support
Plans: Greaves of Glory
Plans: Green Iron Boots
Plans: Green Iron Gauntlets
Plans: Green Iron Shoulders
Plans: Greenhammer
Plans: Guard's Boots
Plans: Guard's Chain Belt
Plans: Guard's Chain Helm
Plans: Guard's Chain Leggings
Plans: Guard's Chain Shirt
Plans: Guard's Gloves
Plans: Guard's Silvered Chain Helm
Plans: Guard's Silvered Chain Leggings
Plans: Guard's Silvered Chain Shirt
Plans: Hammer of the Titans
Plans: Handguards of Glory
Plans: Hard Gold Boots
Plans: Hard Gold Bracers
Plans: Hard Gold Coif
Plans: Hard Gold Cuirass
Plans: Hard Gold Gauntlet
Plans: Hard Gold Leggings
Plans: Hard Gold Pauldrons
Plans: Hardened Frostguard
Plans: Hardened Iron Shortsword
Plans: Heartseeker
Plans: Heavy Mithril Helm
Plans: Heavy Mithril Pants
Plans: Heavy Thorium Gauntlets
Plans: Huge Thorium Battleaxe
Plans: Icebane Bracers
Plans: Icebane Breastplate
Plans: Icebane Gauntlets
Plans: Imperial Plate Belt
Plans: Imperial Plate Boots
Plans: Imperial Plate Bracers
Plans: Imperial Plate Chest
Plans: Imperial Plate Gauntlets
Plans: Imperial Plate Helm
Plans: Imperial Plate Leggings
Plans: Imperial Plate Shoulders
Plans: Inlaid Mithril Cylinder
Plans: Invincible Mail
Plans: Iridescent Hammer
Plans: Iron Counterweight
Plans: Iron Fists
Plans: Iron Morningstar
Plans: Iron Shield Spike
Plans: Ironforge Breastplate
Plans: Ironwood Blade
Plans: Jade Serpentblade
Plans: Jagged Obsidian Shield
Plans: Justicar's Belt
Plans: Justicar's Boots
Plans: Justicar's Gauntlet
Plans: Justicar's Gloves
Plans: Justicar's Pauldrons
Plans: Justicar's Sabatons
Plans: Justicar's Waistguard
Plans: Justicar's Wristguards
Plans: Justice Epaulets
Plans: Justice Gauntlets
Plans: Justice Gloves
Plans: Justice Greaves
Plans: Justice Handguards
Plans: Justice Leggings
Plans: Justice Legguards
Plans: Justice Legplates
Plans: Justice Pauldrons
Plans: Justice Sabatons
Plans: Justice Spaulders
Plans: Justice Treads
Plans: Legguards of Glory
Plans: Legionite Glaive
Plans: Legplates of Glory
Plans: Lionheart Helm
Plans: Low-Background Truesilver Plates
Plans: Mantle of the Second War
Plans: Martyr's Legplates
Plans: Massive Iron Axe
Plans: Masterwork Stormhammer
Plans: Mighty Iron Hammer
Plans: Mithril Blacksmith Hammer
Plans: Mithril Claws
Plans: Mithril Claymore
Plans: Mithril Plate Bracers
Plans: Mithril Plate Shoulders
Plans: Mithril Shield Spike
Plans: Mithril Shortsword
Plans: Mithril Spurs
Plans: Mithril Stiletto
Plans: Mithril Warhammer
Plans: Moonsteel Broadsword
Plans: Moonsteel Broadsword
Plans: Nightfall
Plans: Obsidian Mail Tunic
Plans: Officer's Belt
Plans: Officer's Boots
Plans: Officer's Gauntlet
Plans: Officer's Gloves
Plans: Officer's Pauldrons
Plans: Officer's Sabatons
Plans: Officer's Waistguard
Plans: Officer's Wristguard
Plans: Ornate Mithril Gloves
Plans: Ornate Mithril Pants
Plans: Ornate Mithril Shoulders
Plans: Ornate Thorium Handaxe
Plans: Pauldrons of Glory
Plans: Persuader
Plans: Polished Steel Boots
Plans: Prefect's Belt
Plans: Prefect's Boots
Plans: Prefect's Gauntlet
Plans: Prefect's Gloves
Plans: Prefect's Pauldrons
Plans: Prefect's Sabatons
Plans: Prefect's Waistguard
Plans: Prefect's Wristguard
Plans: Protector's Boots
Plans: Protector's Chain Belt
Plans: Protector's Chain Helm
Plans: Protector's Chain Leggings
Plans: Protector's Chain Shirt
Plans: Protector's Gloves
Plans: Protector's Silvered Chain Helm
Plans: Protector's Silvered Chain Leggings
Plans: Protector's Silvered Chain Shirt
Plans: Radiant Belt
Plans: Radiant Boots
Plans: Radiant Breastplate
Plans: Radiant Circlet
Plans: Radiant Gloves
Plans: Radiant Leggings
Plans: Refined Arcanite Champion
Plans: Refined Arcanite Reaper
Plans: Reflective Truesilver Braincage
Plans: Rough Copper Chain Boots
Plans: Runed Copper Breastplate
Plans: Runed Mithril Hammer
Plans: Runic Breastplate
Plans: Runic Plate Boots
Plans: Runic Plate Helm
Plans: Runic Plate Leggings
Plans: Runic Plate Shoulders
Plans: Sabatons of Glory
Plans: Sageblade
Plans: Sageblade of the Archmagus
Plans: Scarlet Soldier's Chestplate
Plans: Scarlet Soldier's Grips
Plans: Scarlet Soldier's Helmet
Plans: Scarlet Soldier's Legplates
Plans: Scarlet Soldier's Protectors
Plans: Scarlet Soldier's Spaulders
Plans: Scarlet Soldier's Stompers
Plans: Scarlet Soldier's Waistguard
Plans: Searing Golden Blade
Plans: Sentinel's Belt
Plans: Sentinel's Boots
Plans: Sentinel's Gauntlet
Plans: Sentinel's Gloves
Plans: Sentinel's Pauldrons
Plans: Sentinel's Sabatons
Plans: Sentinel's Waistguard
Plans: Sentinel's Wristguard
Plans: Serenity
Plans: Shadow Crescent Axe
Plans: Shining Mithril Boots
Plans: Shining Mithril Breastplate
Plans: Shining Mithril Gauntlet
Plans: Shining Mithril Helm
Plans: Shining Mithril Pants
Plans: Shining Mithril Pauldrons
Plans: Shoulders of Glory
Plans: Silvered Bronze Breastplate
Plans: Silvered Bronze Leggings
Plans: Silvered Bronze Shoulders
Plans: Skyrider's Masterwork Stormhammer
Plans: Solid Iron Maul
Plans: Stalwart Helm
Plans: Steel Spear
Plans: Steel Weapon Chain
Plans: Sterling Silver Boots
Plans: Sterling Silver Breastplate
Plans: Sterling Silver Gauntlet
Plans: Sterling Silver Leggings
Plans: Sterling Silver Shoulders
Plans: Stormcarver
Plans: Strange Copper Boots
Plans: Stronger-hold Gauntlets
Plans: Stronger-hold Gauntlets
Plans: Stronghold Gauntlets
Plans: Sulfuron Hammer
Plans: Sulfuron Hammer
Plans: Tempered Dark Iron Plate
Plans: Tempered Interference-Negating Helmet
Plans: Tempest Gauntlets
Plans: Thick Obsidian Breastplate
Plans: Thorium Armor
Plans: Thorium Belt
Plans: Thorium Boots
Plans: Thorium Bracers
Plans: Thorium Cestus
Plans: Thorium Greatmace
Plans: Thorium Helm
Plans: Thorium Leggings
Plans: Thorium Poleaxe
Plans: Thorium Shield Spike
Plans: Titanic Leggings
Plans: Veteran's Boots
Plans: Veteran's Chain Belt
Plans: Veteran's Chain Helm
Plans: Veteran's Chain Leggings
Plans: Veteran's Chain Shirt
Plans: Veteran's Gloves
Plans: Veteran's Silvered Chain Helm
Plans: Veteran's Silvered Chain Leggings
Plans: Veteran's Silvered Chain Shirt
Plans: Volcanic Hammer
Plans: Warcrest of the Great Chief
Plans: Warder's Belt
Plans: Warder's Boots
Plans: Warder's Gauntlet
Plans: Warder's Gloves
Plans: Warder's Pauldrons
Plans: Warder's Sabatons
Plans: Warder's Waistguard
Plans: Warder's Wristguard
Plans: Whitesoul Helm
Plans: Wicked Mithril Blade
Plant Stem
Planting Shovel
Plate Wall Shield
Plated Armorfish
Plated Buckler
Platemail Armor
Platemail Belt
Platemail Boots
Platemail Bracers
Platemail Gloves
Platemail Helm
Platemail Leggings
Pledge of Adoration: Darnassus
Pledge of Adoration: Ironforge
Pledge of Adoration: Orgrimmar
Pledge of Adoration: Stormwind
Pledge of Adoration: Thunder Bluff
Pledge of Adoration: Undercity
Pledge of Friendship: Darnassus
Pledge of Friendship: Ironforge
Pledge of Friendship: Orgrimmar
Pledge of Friendship: Stormwind
Pledge of Friendship: Thunder Bluff
Pledge of Friendship: Undercity
Pledge of Loyalty: Darnassus
Pledge of Loyalty: Ironforge
Pledge of Loyalty: Orgrimmar
Pledge of Loyalty: Stormwind
Pledge of Loyalty: Thunder Bluff
Pledge of Loyalty: Undercity
Plow Wood Spaulders
Plucked Feather
Poached Sunscale Salmon
Poacher Boots
Pocked Black Box
Pocket Lint
Podrig's Order
Pointed Axe
Pointy Crocolisk Tooth
Poisoned Spider Fang
Poisonous Mushroom
Polar Bear Collar
Polar Bracers
Polar Gloves
Polar Helmet
Polar Leggings
Polar Shoulder Pads
Polar Tunic
Polished Bronze Safety Goggles
Polished Doomguard Edge
Polished Driftwood Icon
Polished Scale Belt
Polished Scale Boots
Polished Scale Bracers
Polished Scale Gloves
Polished Scale Leggings
Polished Scale Vest
Polished Shortbow
Polished Steel Boots
Polished Truesilver Gears
Polished Walking Staff
Ponderous Loop
Poniard
Poobah's Nose Ring
Pop-Up Shrub
Pork Belly Pie
Portable Bronze Mortar
Portal Tuner Tuner
Portals Deck
Portals Deck
Portcullis Key
Potent Anti-Venom
Potion of Beast Slaying
Potion of Demon Slaying
Potion of Elemental Purging
Potion of Experience - Level 23
Potion of Experience - Level 38
Potion of Experience - Level 57
Potion of Experience - Level 60
Potion of Fervor
Potion of Poison Cleansing
Potion of Predatory Senses
Potion of Venomous Blood
Potion of Winterspring Shrouding
Pouch of Chipped Hearthstones
Pouch of Reindeer Dust
Pouch of Smoldering Incense
Pouch of Tomb Dust
Pouch of Violet Dust
Pound of Flesh
Powdered Azurite
Power of the Scourge
Power Recycler
Powerful Anti-Venom
Powerful Mojo
Powerful Poultice
Powerful Seaforium Charge
Powerful Smelling Salts
Powerless Artifact
Powers of the Void
Practice Lock
Practice Sword
Praetorian Girdle
Prairie Alpha Tooth
Prairie Crown
Prairie Dog Musk
Prairie Dog Whistle
Prairie Flower
Prairie Wolf Heart
Prairie Wolf Paw
Prairie Wolf Pup Carrier
Pratt's Handcrafted Boots
Pratt's Handcrafted Gloves
Pratt's Handcrafted Tunic
Pratt's Letter
Prayer to Elune
Precessive Autocognition Assembly
Precious Medallion
Precision Bow
Prefect's Belt
Prefect's Boots
Prefect's Gauntlet
Prefect's Gloves
Prefect's Pauldrons
Prefect's Sabatons
Prefect's Waistguard
Prefect's Wristguards
Prehistoric Pulled Raptor
Prelate's Orb
Premier Beasthide Armsplints
Premier Beasthide Epaulets
Premier Beasthide Footwraps
Premier Beasthide Girdle
Premier Beasthide Gloves
Premier Beasthide Leggings
Premier Beasthide Shroud
Premier Beasthide Tunic
Premier Centurion's Chain Sabatons
Premier Centurion's Dragonhide Boots
Premier Centurion's Felweave Boots
Premier Centurion's Kodohide Boots
Premier Centurion's Lamellar Boots
Premier Centurion's Linked Boots
Premier Centurion's Magus Boots
Premier Centurion's Mail Boots
Premier Centurion's Mortarplate Boots
Premier Centurion's Ringmail Boots
Premier Centurion's Satin Boots
Premier Centurion's Scaled Boots
Premier Centurion's Shadowhide Treads
Premier Centurion's Silken Boots
Premier Centurion's Wyrmhide Boots
Premier Chain Boots
Premier Chain Bracers
Premier Chain Breastplate
Premier Chain Gauntlets
Premier Chain Girdle
Premier Chain Leggings
Premier Chain Shoulders
Premier Chainmail Armguards
Premier Chainmail Boots
Premier Chainmail Gauntlets
Premier Chainmail Girdle
Premier Chainmail Hauberk
Premier Chainmail Helmet
Premier Chainmail Leggings
Premier Chainmail Pauldrons
Premier Champion's Chain Gloves
Premier Champion's Dragonhide Gloves
Premier Champion's Felweave Gloves
Premier Champion's Kodohide Gloves
Premier Champion's Lamellar Gloves
Premier Champion's Linked Gauntlets
Premier Champion's Magus Handguards
Premier Champion's Mail Gauntlets
Premier Champion's Mortarplate Gauntlets
Premier Champion's Ringmail Gauntlets
Premier Champion's Satin Gloves
Premier Champion's Scaled Gloves
Premier Champion's Shadowhide Mitts
Premier Champion's Silken Gloves
Premier Champion's Wyrmhide Gloves
Premier Chevalier Armsplints
Premier Chevalier Breastplate
Premier Chevalier Cinch
Premier Chevalier Gauntlets
Premier Chevalier Headguard
Premier Chevalier Leggings
Premier Chevalier Sabatons
Premier Chevalier Shoulders
Premier Dragonhide Armguards
Premier Dragonhide Boots
Premier Dragonhide Breastplate
Premier Dragonhide Grips
Premier Dragonhide Helm
Premier Dragonhide Spaulders
Premier Dragonhide Trousers
Premier Dragonhide Waistband
Premier Dreadweave Belt
Premier Dreadweave Boots
Premier Dreadweave Bracers
Premier Dreadweave Cowl
Premier Dreadweave Gloves
Premier Dreadweave Legguards
Premier Dreadweave Mantle
Premier Dreadweave Robe
Premier Dreamhide Armsplints
Premier Dreamhide Footwraps
Premier Dreamhide Girdle
Premier Dreamhide Gloves
Premier Dreamhide Headguard
Premier Dreamhide Leggings
Premier Dreamhide Shoulders
Premier Dreamhide Tunic
Premier Emboldened Belt Seal
Premier Emboldened Chest Seal
Premier Emboldened Feet Seal
Premier Emboldened Hands Seal
Premier Emboldened Head Seal
Premier Emboldened Legs Seal
Premier Emboldened Shoulder Seal
Premier Emboldened Wrist Seal
Premier Felweave Belt
Premier Felweave Boots
Premier Felweave Bracers
Premier Felweave Cowl
Premier Felweave Gloves
Premier Felweave Legguards
Premier Felweave Robe
Premier Felweave Shoulders
Premier Field Marshal's Beasthide Breastplate
Premier Field Marshal's Beasthide Helmet
Premier Field Marshal's Chainmail Breastplate
Premier Field Marshal's Chainmail Helm
Premier Field Marshal's Chevalier Chestplate
Premier Field Marshal's Chevalier Faceguard
Premier Field Marshal's Dreadweave Coronal
Premier Field Marshal's Dreadweave Robe
Premier Field Marshal's Dreamhide Breastplate
Premier Field Marshal's Dreamhide Helmet
Premier Field Marshal's Flatmail Armor
Premier Field Marshal's Flatmail Helm
Premier Field Marshal's Leather Chestpiece
Premier Field Marshal's Leather Mask
Premier Field Marshal's Linkmail Armor
Premier Field Marshal's Linkmail Helm
Premier Field Marshal's Luminous Chestplate
Premier Field Marshal's Luminous Faceguard
Premier Field Marshal's Lunarhide Breastplate
Premier Field Marshal's Lunarhide Helmet
Premier Field Marshal's Mooncloth Headdress
Premier Field Marshal's Mooncloth Vestments
Premier Field Marshal's Plate Armor
Premier Field Marshal's Plate Helm
Premier Field Marshal's Scalemail Armor
Premier Field Marshal's Scalemail Helm
Premier Field Marshal's Silk Coronet
Premier Field Marshal's Silk Vestments
Premier Field Marshal's Voidcloth Headdress
Premier Field Marshal's Voidcloth Vestments
Premier Flatmail Girdle
Premier Flatmail Greaves
Premier Flatmail Grips
Premier Flatmail Hauberk
Premier Flatmail Headguard
Premier Flatmail Leggings
Premier Flatmail Shoulders
Premier Flatmail Wristguards
Premier General's Chain Legguards
Premier General's Chain Shoulders
Premier General's Dragonhide Epaulets
Premier General's Dragonhide Leggings
Premier General's Felweave Mantle
Premier General's Felweave Pants
Premier General's Kodohide Epaulets
Premier General's Kodohide Leggings
Premier General's Lamellar Legplates
Premier General's Lamellar Pauldrons
Premier General's Linked Leggings
Premier General's Linked Spaulders
Premier General's Magus Amice
Premier General's Magus Trousers
Premier General's Mail Leggings
Premier General's Mail Spaulders
Premier General's Mortarplate Leggings
Premier General's Mortarplate Shoulders
Premier General's Ringmail Leggings
Premier General's Ringmail Spaulders
Premier General's Satin Leggings
Premier General's Satin Mantle
Premier General's Scaled Legplates
Premier General's Scaled Pauldrons
Premier General's Shadowhide Legguards
Premier General's Shadowhide Spaulders
Premier General's Silken Leggings
Premier General's Silken Mantle
Premier General's Wyrmhide Epaulets
Premier General's Wyrmhide Leggings
Premier Grand Marshal's Aegis
Premier Grand Marshal's Barricade
Premier Grand Marshal's Battle Hammer
Premier Grand Marshal's Bullseye
Premier Grand Marshal's Claymore
Premier Grand Marshal's Demolisher
Premier Grand Marshal's Dirk
Premier Grand Marshal's Glaive
Premier Grand Marshal's Hand Cannon
Premier Grand Marshal's Handaxe
Premier Grand Marshal's Left Hand Blade
Premier Grand Marshal's Longsword
Premier Grand Marshal's Mageblade
Premier Grand Marshal's Punisher
Premier Grand Marshal's Repeater
Premier Grand Marshal's Right Hand Blade
Premier Grand Marshal's Stave
Premier Grand Marshal's Sunderer
Premier Grand Marshal's Swiftblade
Premier Grand Marshal's Tome of Power
Premier Grand Marshal's Tome of Restoration
Premier Grand Marshal's Warhammer
Premier High Warlord's Barricade
Premier High Warlord's Battle Axe
Premier High Warlord's Battle Mace
Premier High Warlord's Blade
Premier High Warlord's Bludgeon
Premier High Warlord's Cleaver
Premier High Warlord's Crossbow
Premier High Warlord's Destroyer
Premier High Warlord's Greatsword
Premier High Warlord's Left Claw
Premier High Warlord's Pig Sticker
Premier High Warlord's Pulverizer
Premier High Warlord's Quickblade
Premier High Warlord's Razor
Premier High Warlord's Recurve
Premier High Warlord's Right Claw
Premier High Warlord's Shield Wall
Premier High Warlord's Spellblade
Premier High Warlord's Street Sweeper
Premier High Warlord's Tome of Destruction
Premier High Warlord's Tome of Mending
Premier High Warlord's War Staff
Premier Knight-Captain's Beasthide Bracers
Premier Knight-Captain's Beasthide Waistguard
Premier Knight-Captain's Chainmail Bracers
Premier Knight-Captain's Chainmail Girdle
Premier Knight-Captain's Chevalier Armguards
Premier Knight-Captain's Chevalier Belt
Premier Knight-Captain's Dreadweave Cuffs
Premier Knight-Captain's Dreadweave Sash
Premier Knight-Captain's Dreamhide Bracers
Premier Knight-Captain's Dreamhide Waistguard
Premier Knight-Captain's Flatmail Bracers
Premier Knight-Captain's Flatmail Waistband
Premier Knight-Captain's Leather Armsplints
Premier Knight-Captain's Leather Cinch
Premier Knight-Captain's Linkmail Bracers
Premier Knight-Captain's Linkmail Waistband
Premier Knight-Captain's Luminous Armguards
Premier Knight-Captain's Luminous Belt
Premier Knight-Captain's Lunarhide Bracers
Premier Knight-Captain's Lunarhide Waistguard
Premier Knight-Captain's Mooncloth Bracers
Premier Knight-Captain's Mooncloth Sash
Premier Knight-Captain's Plate Bracers
Premier Knight-Captain's Plate Girdle
Premier Knight-Captain's Scalemail Bracers
Premier Knight-Captain's Scalemail Waistband
Premier Knight-Captain's Silk Bracers
Premier Knight-Captain's Silk Sash
Premier Knight-Captain's Voidcloth Bracers
Premier Knight-Captain's Voidcloth Sash
Premier Knight-Champion's Beasthide Boots
Premier Knight-Champion's Chainmail Boots
Premier Knight-Champion's Chevalier Boots
Premier Knight-Champion's Dreadweave Boots
Premier Knight-Champion's Dreamhide Boots
Premier Knight-Champion's Flatmail Boots
Premier Knight-Champion's Leather Footguards
Premier Knight-Champion's Linkmail Boots
Premier Knight-Champion's Luminous Boots
Premier Knight-Champion's Lunarhide Boots
Premier Knight-Champion's Mooncloth Sandals
Premier Knight-Champion's Plate Boots
Premier Knight-Champion's Scalemail Boots
Premier Knight-Champion's Silk Footwraps
Premier Knight-Champion's Voidcloth Sandals
Premier Kodohide Armguards
Premier Kodohide Chestpiece
Premier Kodohide Gauntlets
Premier Kodohide Headguard
Premier Kodohide Leggings
Premier Kodohide Shoulders
Premier Kodohide Treads
Premier Kodohide Waistband
Premier Lamellar Armsplints
Premier Lamellar Breastplate
Premier Lamellar Cinch
Premier Lamellar Gauntlets
Premier Lamellar Headguard
Premier Lamellar Leggings
Premier Lamellar Sabatons
Premier Lamellar Shoulders
Premier Leather Armor
Premier Leather Belt
Premier Leather Boots
Premier Leather Bracers
Premier Leather Gauntlets
Premier Leather Legguards
Premier Leather Spaulders
Premier Leather Veil
Premier Legionnaire's Chain Girdle
Premier Legionnaire's Chain Wristguards
Premier Legionnaire's Dragonhide Belt
Premier Legionnaire's Dragonhide Bracers
Premier Legionnaire's Felweave Belt
Premier Legionnaire's Felweave Bracers
Premier Legionnaire's Kodohide Belt
Premier Legionnaire's Kodohide Bracers
Premier Legionnaire's Lamellar Armguards
Premier Legionnaire's Lamellar Belt
Premier Legionnaire's Linked Bracers
Premier Legionnaire's Linked Waistband
Premier Legionnaire's Magus Cuffs
Premier Legionnaire's Magus Sash
Premier Legionnaire's Mail Bracers
Premier Legionnaire's Mail Waistband
Premier Legionnaire's Mortarplate Armguards
Premier Legionnaire's Mortarplate Girdle
Premier Legionnaire's Ringmail Bracers
Premier Legionnaire's Ringmail Waistband
Premier Legionnaire's Satin Bracers
Premier Legionnaire's Satin Cinch
Premier Legionnaire's Scaled Armguards
Premier Legionnaire's Scaled Belt
Premier Legionnaire's Shadowhide Armsplints
Premier Legionnaire's Shadowhide Girdle
Premier Legionnaire's Silken Bracers
Premier Legionnaire's Silken Cinch
Premier Legionnaire's Wyrmhide Belt
Premier Legionnaire's Wyrmhide Bracers
Premier Lieutenant Commander's Beasthide Gauntlets
Premier Lieutenant Commander's Chainmail Grips
Premier Lieutenant Commander's Chevalier Gloves
Premier Lieutenant Commander's Dreadweave Gloves
Premier Lieutenant Commander's Dreamhide Gauntlets
Premier Lieutenant Commander's Flatmail Gauntlets
Premier Lieutenant Commander's Leather Handgrips
Premier Lieutenant Commander's Linkmail Gauntlets
Premier Lieutenant Commander's Luminous Gloves
Premier Lieutenant Commander's Lunarhide Gauntlets
Premier Lieutenant Commander's Mooncloth Gloves
Premier Lieutenant Commander's Plate Gauntlets
Premier Lieutenant Commander's Scalemail Gauntlets
Premier Lieutenant Commander's Silk Gloves
Premier Lieutenant Commander's Voidcloth Gloves
Premier Linked Girdle
Premier Linked Greaves
Premier Linked Grips
Premier Linked Hauberk
Premier Linked Headguard
Premier Linked Leggings
Premier Linked Shoulders
Premier Linked Wristguards
Premier Linkmail Chestpiece
Premier Linkmail Girdle
Premier Linkmail Helm
Premier Linkmail Legguards
Premier Linkmail Pauldrons
Premier Linkmail Vices
Premier Linkmail Walkers
Premier Linkmail Wristguards
Premier Luminous Armsplints
Premier Luminous Breastplate
Premier Luminous Cinch
Premier Luminous Gauntlets
Premier Luminous Headguard
Premier Luminous Leggings
Premier Luminous Sabatons
Premier Luminous Shoulders
Premier Lunarhide Armsplints
Premier Lunarhide Footwraps
Premier Lunarhide Girdle
Premier Lunarhide Gloves
Premier Lunarhide Headguard
Premier Lunarhide Leggings
Premier Lunarhide Shoulders
Premier Lunarhide Tunic
Premier Magus Belt
Premier Magus Cuffs
Premier Magus Footwraps
Premier Magus Gloves
Premier Magus Hood
Premier Magus Mantle
Premier Magus Pants
Premier Magus Robes
Premier Mail Chestpiece
Premier Mail Girdle
Premier Mail Helm
Premier Mail Legguards
Premier Mail Pauldrons
Premier Mail Vices
Premier Mail Walkers
Premier Mail Wristguards
Premier Marshal's Beasthide Legguards
Premier Marshal's Beasthide Spaulders
Premier Marshal's Chainmail Legguards
Premier Marshal's Chainmail Spaulders
Premier Marshal's Chevalier Legplates
Premier Marshal's Chevalier Pauldrons
Premier Marshal's Dreadweave Leggings
Premier Marshal's Dreadweave Shoulders
Premier Marshal's Dreamhide Legguards
Premier Marshal's Dreamhide Spaulders
Premier Marshal's Flatmail Leggings
Premier Marshal's Flatmail Spaulders
Premier Marshal's Leather Epaulets
Premier Marshal's Leather Leggings
Premier Marshal's Linkmail Leggings
Premier Marshal's Linkmail Spaulders
Premier Marshal's Luminous Legplates
Premier Marshal's Luminous Pauldrons
Premier Marshal's Lunarhide Legguards
Premier Marshal's Lunarhide Spaulders
Premier Marshal's Mooncloth Mantle
Premier Marshal's Mooncloth Pants
Premier Marshal's Plate Legguards
Premier Marshal's Plate Shoulderguards
Premier Marshal's Scalemail Leggings
Premier Marshal's Scalemail Spaulders
Premier Marshal's Silk Leggings
Premier Marshal's Silk Spaulders
Premier Marshal's Voidcloth Mantle
Premier Marshal's Voidcloth Pants
Premier Master Sergeant's Insignia
Premier Mooncloth Boots
Premier Mooncloth Cord
Premier Mooncloth Cuffs
Premier Mooncloth Gloves
Premier Mooncloth Hood
Premier Mooncloth Leggings
Premier Mooncloth Mantle
Premier Mooncloth Robes
Premier Mortarplate Armor
Premier Mortarplate Boots
Premier Mortarplate Bracers
Premier Mortarplate Girdle
Premier Mortarplate Gloves
Premier Mortarplate Headguard
Premier Mortarplate Legguards
Premier Mortarplate Shoulders
Premier Plate Boots
Premier Plate Chestguard
Premier Plate Gauntlets
Premier Plate Girdle
Premier Plate Helm
Premier Plate Leggings
Premier Plate Pauldrons
Premier Plate Wristguards
Premier Ringmail Chestpiece
Premier Ringmail Girdle
Premier Ringmail Helm
Premier Ringmail Legguards
Premier Ringmail Pauldrons
Premier Ringmail Vices
Premier Ringmail Walkers
Premier Ringmail Wristguards
Premier Satin Boots
Premier Satin Cowl
Premier Satin Cuffs
Premier Satin Gloves
Premier Satin Sash
Premier Satin Shoulderpads
Premier Satin Trousers
Premier Satin Vestments
Premier Scaled Armsplints
Premier Scaled Breastplate
Premier Scaled Cinch
Premier Scaled Gauntlets
Premier Scaled Headguard
Premier Scaled Leggings
Premier Scaled Sabatons
Premier Scaled Shoulders
Premier Scalemail Chestpiece
Premier Scalemail Girdle
Premier Scalemail Helm
Premier Scalemail Legguards
Premier Scalemail Pauldrons
Premier Scalemail Vices
Premier Scalemail Walkers
Premier Scalemail Wristguards
Premier Senior Sergeant's Insignia
Premier Sergeant's Cape
Premier Sergeant's Cape
Premier Sergeant's Cloak
Premier Sergeant's Cloak
Premier Shadowhide Armguards
Premier Shadowhide Girdle
Premier Shadowhide Hauberk
Premier Shadowhide Headguard
Premier Shadowhide Leggings
Premier Shadowhide Mantle
Premier Shadowhide Vices
Premier Shadowhide Walkers
Premier Silk Boots
Premier Silk Crown
Premier Silk Cuffs
Premier Silk Gloves
Premier Silk Leggings
Premier Silk Raiment
Premier Silk Sash
Premier Silk Spaulders
Premier Silken Cuffs
Premier Silken Handwraps
Premier Silken Hood
Premier Silken Legguards
Premier Silken Mantle
Premier Silken Sash
Premier Silken Tunic
Premier Silken Walkers
Premier Voidcloth Amice
Premier Voidcloth Boots
Premier Voidcloth Cord
Premier Voidcloth Cuffs
Premier Voidcloth Diadem
Premier Voidcloth Gloves
Premier Voidcloth Leggings
Premier Voidcloth Robes
Premier Warlord's Chain Chestpiece
Premier Warlord's Chain Helmet
Premier Warlord's Dragonhide Hauberk
Premier Warlord's Dragonhide Helmet
Premier Warlord's Felweave Hood
Premier Warlord's Felweave Robe
Premier Warlord's Kodohide Hauberk
Premier Warlord's Kodohide Helmet
Premier Warlord's Lamellar Chestplate
Premier Warlord's Lamellar Faceguard
Premier Warlord's Linked Armor
Premier Warlord's Linked Helm
Premier Warlord's Magus Cowl
Premier Warlord's Magus Raiment
Premier Warlord's Mail Armor
Premier Warlord's Mail Helm
Premier Warlord's Mortarplate Armor
Premier Warlord's Mortarplate Headpiece
Premier Warlord's Ringmail Armor
Premier Warlord's Ringmail Helm
Premier Warlord's Satin Cowl
Premier Warlord's Satin Robes
Premier Warlord's Scaled Chestplate
Premier Warlord's Scaled Faceguard
Premier Warlord's Shadowhide Breastplate
Premier Warlord's Shadowhide Helm
Premier Warlord's Silken Cowl
Premier Warlord's Silken Robes
Premier Warlord's Wyrmhide Hauberk
Premier Warlord's Wyrmhide Helmet
Premier Wyrmhide Armguards
Premier Wyrmhide Chestpiece
Premier Wyrmhide Gauntlets
Premier Wyrmhide Headguard
Premier Wyrmhide Leggings
Premier Wyrmhide Shoulders
Premier Wyrmhide Treads
Premier Wyrmhide Waistband
Premo's Poise-Demanding Uniform
Premonition and Combat Foresight
Prepared Field Duty Papers
Prepared Incense
Prepared Incense
Preposterously Prosed Postage
Presence of Might
Presence of Sight
Preserved Holly
Preserved Pheromone Mixture
Preserved Threshadon Meat
Prestor's Talisman of Connivery
Prickly Pear Fruit
Prickly Pinecone
Prideclaw Hide Armor
Prideclaw Pelt
Pridelord Girdle
Pridemail Leggings
Pridewing Venom Sac
Primal Bands
Primal Bat Leather
Primal Batskin Bracers
Primal Batskin Gloves
Primal Batskin Jerkin
Primal Belt
Primal Boots
Primal Buckler
Primal Cape
Primal Hakkari Aegis
Primal Hakkari Armsplint
Primal Hakkari Bindings
Primal Hakkari Girdle
Primal Hakkari Idol
Primal Hakkari Kossack
Primal Hakkari Sash
Primal Hakkari Shawl
Primal Hakkari Stanchion
Primal Hakkari Tabard
Primal Insight
Primal Mitts
Primal Tiger Leather
Primed Musket
Primitive Bow
Primitive Club
Primitive Drawing
Primitive Fishing Pole
Primitive Hand Blade
Primitive Hatchet
Primitive Key
Primitive Kilt
Primitive Kilt
Primitive Mantle
Primitive Mantle
Primitive Rock Tool
Primitive Walking Stick
Prince Magni Bronzebeard's Silver Coin
Prismatic Basilisk Scale
Prismatic Punch Card
Prismatic Shell
Prismscale Hauberk
Prismstone Ring
Prison Cell Key
Pristine Black Diamond
Pristine Boots
Pristine Circlet
Pristine Crawler Leg
Pristine Crimson Scale
Pristine Enchanted South Seas Kelp
Pristine Fel-Slime Crystal
Pristine Fel-Slime Crystal
Pristine G-7 C.O.R.E. Processor
Pristine Gloves
Pristine Gown
Pristine Hide
Pristine Leather
Pristine Leggings
Pristine Leopard Pelt
Pristine Mattock
Pristine Owlbeast Quill
Pristine Peach
Pristine Pesterhide Pelt
Pristine Raptor Skull
Pristine Sash
Pristine Scale
Pristine Scorpid Leggings
Pristine Shriekling Feather
Pristine Spider Silk
Pristine Tigress Fang
Pristine Trogg Heart
Pristine Yeti Hide
Pristine Yeti Horn
Private's Tabard
Private's Tabard
Privateer Musket
Privateer's Ornate Pistol
Prized Lion Hide
Profane Ritual Robes
Projectile Redirectors
Proof of Deed
Prophecy of a Broken Vow
Prophecy of a City Enthralled
Prophecy of a Desecrated Citadel
Prophecy of a Desecrated Citadel
Prophecy of a King's Demise
Prophecy of a Thousand Lights
Prophecy of Awakened Chaos
Prophecy of Imprisoned Malice
Prophecy of Seven Visitors
Prophecy of the Lost Tribe
Prophecy of the Quickened Path
Prophecy of Verdant Winter
Prophet's Waistcord
Prophetic Aura
Prospector's Pick
Prospector's Signet
Protective Pavise
Protector's Armguards
Protector's Band
Protector's Band
Protector's Band
Protector's Band
Protector's Band
Protector's Boots
Protector's Chain Belt
Protector's Chain Helm
Protector's Chain Leggings
Protector's Chain Shirt
Protector's Gloves
Protector's Silvered Chain Helm
Protector's Silvered Chain Leggings
Protector's Silvered Chain Shirt
Protector's Sword
Protector's Sword
Protector's Sword
Protector's Sword
Protector's Sword
Prototype Engine
Prototype Magnet
Prototype Nitro Boosts
Prowler Claws
Prowler Steak
Prowler Teeth
Prowler's Leather Belt
Prowler's Leather Boots
Prowler's Leather Bracers
Prowler's Leather Gauntlets
Prowler's Leather Gloves
Prowler's Leather Shoes
Prowler's Leather Shoulders
Prowler's Leather Waistguard
Proxy of Nozdormu
Pruning Knife
Psychosophic Epiphany
Pterrordax Meat
Puk's Friendship Bracelet
Pulsating Crystalline Shard
Pulsating Eye
Pulsating Eye
Pulsing Blue Shard
Pumice Chunk
Pumpkin Bag
Punchy's Punchers
Punctured Dew Gland
Punctured Voodoo Doll
Punctured Voodoo Doll
Punctured Voodoo Doll
Punctured Voodoo Doll
Punctured Voodoo Doll
Punctured Voodoo Doll
Punctured Voodoo Doll
Punctured Voodoo Doll
Punctured Voodoo Doll
Pungent Skycheddar
Pupellyverbos Port
Pure Elementium Band
Pure Hearts
Pure Soul Shard
Pure Un'Goro Sample
Purification Potion
Purification Potion
Purified Gnarlybark Staff
Purified Kor Gem
Purified Kor Gem
Purified Moonwell Water
Purple Dinner Suit
Purple Dye
Purple Hakkari Bijou
Purple Lotus
Purple Mechanostrider
Purple Ribboned Holiday Gift
Purple Ribboned Wrapping Paper
Purple Rocket Cluster
Purple Skeletal Horse
Purple Skeletal Warhorse
Pursuer's Boots, Legs, and Shoulders Set
Pursuer's Gloves and Belt Set
Pursuer's Helm and Chestpiece Set
Purveyor of Light
Putrescent Bear Organs
Putrescent Wolf Organs
Putrid Bile Duct
Putrid Claw
Putrid Vine
Putrid Wooden Hammer
Puzzle Box
PVP - Alliance Mine Deed
PVP - Alliance Tower Plans
PVP - Horde Mine Deed
PVP - Horde Tower Plans
PVP Cloth Helm Horde
PVP Cloth Legs Horde
PVP Cloth Robe Horde
PVP Cloth Shoulder Horde
PVP Plate Boots Alliance
PVP Plate Breastplate Alliance
PVP Plate Cloak Alliance
PVP Plate Gauntlets Alliance
PVP Plate Helm Alliance
PVP Plate Legplates Alliance
PVP Plate Shoulder Alliance
PVP Plate Wrist Alliance
PX83-Enigmatron
Pylon Fragment
Pylon Shard
Pyrestone Orb
Pyrewood Blacksmith's Hammer
Pyrewood Shackle
Pyrewood Signet Ring
Pyrite
Qiraji Bindings of Command
Qiraji Bindings of Dominance
Qiraji Blessed Jewel
Qiraji Ceremonial Ring
Qiraji Encased Jewel
Qiraji Engraved Jewel
Qiraji Execution Bracers
Qiraji Glyphed Jewel
Qiraji Lord's Insignia
Qiraji Magisterial Ring
Qiraji Martial Drape
Qiraji Ornate Hilt
Qiraji Regal Drape
Qiraji Spiked Hilt
Quarter Staff
Quartermaster Zigris' Footlocker
Quartermaster's Crate
Quel'Thalas Registry
Quick Strike Ring
Quick Strike Ring
Quickblade's Dagger
Quickdraw Quiver
Quicklatch Sparker
Quicksilver Ring
Quilboar Toothpick
Quilted Bracers
Quilted Cloak
Quinn's Potion
Quintis' Research Gloves
Quiver of the Night Watch
R.O.I.D.S.
Raani's Lucky Feather
Rabbit Carcass
Rabbit Crate (Arctic)
Rabbit Crate (Brown)
Rabbit Crate (Snowshoe)
Rabbit Handler Gloves
Rabbit Musk
Rabbit's Foot
Rabine's Letter
Rackmore's Golden Key
Rackmore's Silver Key
Radiant Belt
Radiant Boots
Radiant Boots, Legs, and Shoulders Set
Radiant Breastplate
Radiant Circlet
Radiant Cord
Radiant Gloves
Radiant Gloves
Radiant Gloves and Belt Set
Radiant Handwraps
Radiant Helm and Chestpiece Set
Radiant Leggings
Radiant Relic Hammer
Radiant Sandals
Radiant Silver Bracers
Radiant Slippers
Radiant Staff
Radiant Waistcord
Radish Kimchi
Rag Doll
Rage of Mugamba
Rage of the Sleeper
Rage of the Storm
Rage Potion
Rage Scar Yeti Hide
Ragefire Wand
Rageroar's Best Club
Ragged Cloak
Ragged Leather Belt
Ragged Leather Boots
Ragged Leather Bracers
Ragged Leather Gloves
Ragged Leather Pants
Ragged Leather Vest
Raging Beast's Blood
Raging Raptor Ribs
Raid Consumables
Raider Gauntlets
Raider Gauntlets
Raider Handwraps
Raider Handwraps
Raider Shortsword
Raider's Battleaxe
Raider's Bow
Raider's Shield
Raider's Shoulderpads
Rain-spotted Cape
Rainbow Fin Albacore
Rainbow Fin Albacore Chum
Raincaller Scepter
Rainwalker Boots
Rake of the Sleeper
Ramaladni's Icy Grasp
Rambling Boots
Ran Bloodtooth's Skull
Rancher's Trousers
Rancid Hunk of Flesh
Ranger's Belt
Ranger-Apprentice Cape
Ransom Letter
Raptor Egg
Raptor Flesh
Raptor Head
Raptor Heart
Raptor Hide
Raptor Hide Belt
Raptor Hide Harness
Raptor Hunter Tunic
Raptor Punch
Raptor Rouladen
Raptor Skin Pouch
Raptor Talon Amulet
Raptor's End
Raptorbane Armor
Raptorclaw Shoulders
Raptorcrest Bracers
Raptorscale Pants
Rare Earth
Raschal's Report
Rat Cage
Rat Catcher's Flute
Rat Stompers
Ratchet Wristwraps
Rath'mael's Copper Coin
Rattlecage Skull
Ratty Old Belt
Ravager's Skull
Ravasaur Pheromone Gland
Raven Claw Talisman
Raven Hill Crest
Raven Hill Tome
Ravencrest's Legacy
Ravenholdt Slicer
Raw Black Truffle
Raw Brilliant Smallfish
Raw Bristle Whisker Catfish
Raw Glossy Mightfish
Raw Greater Sagefish
Raw Loch Frenzy
Raw Longjaw Mud Snapper
Raw Mithril Head Trout
Raw Nightfin Snapper
Raw Plated Armorfish
Raw Rainbow Fin Albacore
Raw Redgill
Raw Rockscale Cod
Raw Sagefish
Raw Slitherskin Mackerel
Raw Spinefin Halibut
Raw Spotted Yellowtail
Raw Summer Bass
Raw Sunscale Salmon
Raw Whitescale Salmon
Raw Winter Squid
Rawhide Belt
Rawhide Boots
Rawhide Bracers
Rawhide Cloak
Rawhide Gloves
Rawhide Pants
Rawhide Shoulderpads
Rawhide Tunic
Razor Arrow
Razor's Edge
Razor-sharp Beak
Razorflank's Heart
Razorflank's Medallion
Razorlash Root
Razormane Backstabber
Razormane War Shield
Razormaw Incisor
Razormaw Shorts
Razzashi Coin
Razzeric's Customized Seatbelt
Razzeric's Racing Grips
Reagent Bot
Reagent Pouch
Really Sticky Glue
Reanimator's Amulet
Rebel Breastplate
Recipe: Alchemist's Stone
Recipe: Baked Salmon
Recipe: Barbecued Buzzard Wing
Recipe: Bat Hachee
Recipe: Bear Brisket
Recipe: Bear Bruscitti
Recipe: Beer Basted Boar Ribs
Recipe: Big Bear Steak
Recipe: Blood Sausage
Recipe: Breakfast Omelette
Recipe: Brilliant Smallfish
Recipe: Briny Seafood Stew
Recipe: Bristle Whisker Catfish
Recipe: Calcified Smoothie
Recipe: Carrion Surprise
Recipe: Caustic Smog Potion
Recipe: Clam Chowder
Recipe: Clam Linguine
Recipe: Cleric's Elixir
Recipe: Cooked Crab Claw
Recipe: Cooked Glossy Mightfish
Recipe: Crispy Bat Wing
Recipe: Crispy Lizard Tail
Recipe: Crocolisk Gumbo
Recipe: Crocolisk Steak
Recipe: Curiously Tasty Omelet
Recipe: Darkclaw Bisque
Recipe: Dig Rat Stew
Recipe: Dirge's Kickin' Chimaerok Chops
Recipe: Distilled Firewater
Recipe: Dragonbreath Chili
Recipe: Dragonfire Potion
Recipe: Draught of Dream Vision
Recipe: Egg Nog
Recipe: Elixir of Brute Force
Recipe: Elixir of Coalesced Regret
Recipe: Elixir of Cunning
Recipe: Elixir of Detect Lesser Invisibility
Recipe: Elixir of Ferocity
Recipe: Elixir of Fortitude
Recipe: Elixir of Frost Power
Recipe: Elixir of Giant Growth
Recipe: Elixir of Giants
Recipe: Elixir of Greater Firepower
Recipe: Elixir of Greater Fortitude
Recipe: Elixir of Greater Spirit
Recipe: Elixir of Intellect
Recipe: Elixir of Lesser Agility
Recipe: Elixir of Lesser Fortitude
Recipe: Elixir of Lesser Intellect
Recipe: Elixir of Lesser Spirit
Recipe: Elixir of Minor Agility
Recipe: Elixir of Minor Spirit
Recipe: Elixir of Nature Power
Recipe: Elixir of Ogre's Strength
Recipe: Elixir of Sages
Recipe: Elixir of Shadow Power
Recipe: Elixir of Spirit
Recipe: Elixir of Strength
Recipe: Elixir of Superior Defense
Recipe: Elixir of the Grizzly
Recipe: Elixir of the Mongoose
Recipe: Elixir of the Owl
Recipe: Elixir of the Phalanx
Recipe: Elixir of the Sages
Recipe: Elixir of the Whale
Recipe: Elixir of Wicked Regeneration
Recipe: Filet o' Flank
Recipe: Filet of Redgill
Recipe: Fillet of Frenzy
Recipe: Fire Protection Potion
Recipe: Flank au Poivre
Recipe: Flask of Chromatic Resistance
Recipe: Flask of Distilled Wisdom
Recipe: Flask of Natural Accuracy
Recipe: Flask of Natural Aggression
Recipe: Flask of Natural Precision
Recipe: Flask of Natural Swiftness
Recipe: Flask of Petrification
Recipe: Flask of Supreme Power
Recipe: Flask of the Titans
Recipe: Free Action Potion
Recipe: Frenzy Potion
Recipe: Frost Oil
Recipe: Frost Protection Potion
Recipe: Ghost Dye
Recipe: Giant Clam Scorcho
Recipe: Giant Scrambled Eggs
Recipe: Gift of Arthas
Recipe: Gingerbread Cookie
Recipe: Goblin Rocket Fuel
Recipe: Gooey Spider Cake
Recipe: Goretusk Liver Pie
Recipe: Grand Lobster Banquet
Recipe: Great Rage Potion
Recipe: Greater Arcane Elixir
Recipe: Greater Arcane Protection Potion
Recipe: Greater Cleric's Elixir
Recipe: Greater Dreamless Sleep
Recipe: Greater Fire Protection Potion
Recipe: Greater Frenzy Potion
Recipe: Greater Frost Protection Potion
Recipe: Greater Holy Protection Potion
Recipe: Greater Mageblood Elixir
Recipe: Greater Mender's Potion
Recipe: Greater Nature Protection Potion
Recipe: Greater Shadow Protection Potion
Recipe: Greater Spellblasting Potion
Recipe: Greater Stoneshield Potion
Recipe: Grilled Squid
Recipe: Heavy Crocolisk Stew
Recipe: Heavy Kodo Stew
Recipe: Holy Protection Potion
Recipe: Hot Lion Chops
Recipe: Hot Smoked Bass
Recipe: Hot Wolf Ribs
Recipe: Instant Toxin
Recipe: Insulating Gniodine
Recipe: Invisibility Potion
Recipe: Jungle Stew
Recipe: Kaldorei Spider Kabob
Recipe: Lean Venison
Recipe: Lean Wolf Steak
Recipe: Lesser Arcane Elixir
Recipe: Lesser Arcane Elixir
Recipe: Lesser Cleric's Elixir
Recipe: Lesser Frenzy Potion
Recipe: Lesser Mageblood Elixir
Recipe: Lesser Mender's Potion
Recipe: Lesser Spellblasting Potion
Recipe: Lesser Stoneshield Potion
Recipe: Limited Invulnerability Potion
Recipe: Living Action Potion
Recipe: Lobster Stew
Recipe: Loch Frenzy Delight
Recipe: Longjaw Mud Snapper
Recipe: Mageblood Elixir
Recipe: Magic Resistance Potion
Recipe: Major Discolored Healing Potion
Recipe: Major Frenzy Potion
Recipe: Major Mana Potion
Recipe: Major Mender's Potion
Recipe: Major Rejuvenation Potion
Recipe: Major Spellblasting Potion
Recipe: Major Troll's Blood Elixir
Recipe: Mender's Potion
Recipe: Mightfish Steak
Recipe: Mighty Rage Potion
Recipe: Mildly-Irradiated Rejuvenation Potion
Recipe: Minor Cleric's Elixir
Recipe: Minor Discolored Healing Potion
Recipe: Minor Frenzy Potion
Recipe: Minor Mageblood Elixir
Recipe: Minor Magic Resistance Potion
Recipe: Minor Mender's Potion
Recipe: Minor Spellblasting Potion
Recipe: Mithril Head Trout
Recipe: Monster Omelet
Recipe: Mrrggl Smrrthle
Recipe: Murloc Fin Soup
Recipe: Mystery Stew
Recipe: Nature Protection Potion
Recipe: Nightfin Soup
Recipe: Peace Tea
Recipe: Philosopher's Stone
Recipe: Pincer Bites
Recipe: Plain Ol' Paletusk
Recipe: Plated Armorfish
Recipe: Poached Sunscale Salmon
Recipe: Potion of Beast Slaying
Recipe: Potion of Demon Slaying
Recipe: Potion of Elemental Purging
Recipe: Potion of Poison Cleansing
Recipe: Potion of Predatory Senses
Recipe: Potion of Venomous Blood
Recipe: Prehistoric Pulled Raptor
Recipe: Prowler Steak
Recipe: Purification Potion
Recipe: Rage Potion
Recipe: Raging Raptor Ribs
Recipe: Rainbow Fin Albacore
Recipe: Raptor Rouladen
Recipe: Redridge Goulash
Recipe: Roast Raptor
Recipe: Roasted Kodo Meat
Recipe: Rockscale Cod
Recipe: Root Tea
Recipe: Royal Tea
Recipe: Runn Tum Tuber Surprise
Recipe: Sage's Tea
Recipe: Sagefish Delight
Recipe: Savory Deviate Delight
Recipe: Savory Stag Sliders
Recipe: Savory Turtle Stew
Recipe: Savory Whimsyfin Delight
Recipe: Scorpid Surprise
Recipe: Seasoned Wolf Kabob
Recipe: Shadow Oil
Recipe: Shadow Protection Potion
Recipe: Skywall Souffle
Recipe: Slimy Smoothie
Recipe: Slitherskin Mackerel
Recipe: Smoked Bear Meat
Recipe: Smoked Redgill
Recipe: Smoked Sagefish
Recipe: Soaring Pamplona
Recipe: Soothing Turtle Bisque
Recipe: Specklefin Feast
Recipe: Spellblasting Potion
Recipe: Spiced Chili Crab
Recipe: Spicy Smoothie
Recipe: Spotted Yellowtail
Recipe: Steaming Stag Steak
Recipe: Strider Stew
Recipe: Succulent Pork Ribs
Recipe: Sunny Tea
Recipe: Sunrise Omelette
Recipe: Superior Frenzy Potion
Recipe: Superior Mana Potion
Recipe: Superior Mender's Potion
Recipe: Superior Spellblasting Potion
Recipe: Sweetpaw Jam
Recipe: Swiftness Potion
Recipe: Swiftstrike Steak
Recipe: Tasty Lion Steak
Recipe: Tasty Raptor Bites
Recipe: Tender Wolf Steak
Recipe: Thistle Tea
Recipe: Thistle Tea
Recipe: Transmute Air to Fire
Recipe: Transmute Arcanite
Recipe: Transmute Earth to Life
Recipe: Transmute Earth to Water
Recipe: Transmute Elemental Fire
Recipe: Transmute Fire to Earth
Recipe: Transmute Iron to Gold
Recipe: Transmute Legionite
Recipe: Transmute Life to Earth
Recipe: Transmute Mithril to Truesilver
Recipe: Transmute Undeath to Water
Recipe: Transmute Water to Air
Recipe: Transmute Water to Undeath
Recipe: Triage Tea
Recipe: Troll's Blood Elixir
Recipe: Twice-Spiced Raptor Slice
Recipe: Undermine Clam Chowder
Recipe: Venomous Smoothie
Recipe: Westfall Stew
Recipe: Wicked Smoothie
Recipe: Wildvine Potion
Reciprocal Epiphany
Reclaimer's Robes
Recomposed Boots
Reconnaissance Boots
Reconstructed Rod
Reconstructed Tome
Recovered Tome
Recruit's Boots
Recruit's Boots
Recruit's Pants
Recruit's Pants
Recruit's Shirt
Recruit's Shirt
Recruitment Letter
Rectangular Shield
Recurve Long Bow
Red & Blue Mechanostrider
Red Burlap Bandana
Red Defias Mask
Red Delicious Stormapple
Red Dinner Suit
Red Dragon Orb
Red Dragonscale
Red Dragonscale Breastplate
Red Dragonscale Leggings
Red Dye
Red Firework
Red Firework
Red Fireworks Rocket
Red Ground Squirrel Whistle
Red Hakkari Bijou
Red Helper Box
Red Hot Wings
Red Leather Bag
Red Leather Bandana
Red Leather C03 Boots
Red Leather C03 Bracers
Red Leather C03 Breastplate
Red Linen Bag
Red Linen Bandana
Red Linen Robe
Red Linen Sash
Red Linen Shirt
Red Linen Vest
Red Mageweave Bag
Red Mageweave Gloves
Red Mageweave Headband
Red Mageweave Pants
Red Mageweave Shoulders
Red Mageweave Vest
Red Mechanostrider
Red Moro'gai Gem
Red Power Crystal
Red Punch Card
Red Qiraji Resonating Crystal
Red Ribboned Gift
Red Ribboned Wrapping Paper
Red Rocket Cluster
Red Rose
Red Sack of Gems
Red Scepter Shard
Red Silk Bandana
Red Skeletal Horse
Red Skeletal Warhorse
Red Sparkler
Red Streaks Firework
Red Streaks Firework
Red Swashbuckler's Shirt
Red Traditional Hanbok
Red Whelp Gloves
Red Whelp Scale
Red Winter Clothes
Red Wolf Meat
Red Wool Bandana
Red Woolen Bag
Red Woolen Boots
Red, White and Blue Firework
Red-speckled Mushroom
Redeemer's Waistcord
Redemption Boots
Redemption Girdle
Redemption Handguards
Redemption Headpiece
Redemption Legguards
Redemption Spaulders
Redemption Tunic
Redemption Wristguards
Redhorn Well Water
Redpath's Shield
Redridge Goulash
Redstone Basilisk Scale
Redstone Boots
Reed-woven Heart
Reedknot Ring
Reethe's Badge
Refined Concoction of Cleansing
Refined Deeprock Salt
Refined Scale of Onyxia
Refined Shortbow
Reflective Heater
Reflective Scrapmetal
Reflective Wristguards
Reforged Blade of Heroes
Reforged Spear
Refreshing Red Apple
Refreshing Spring Water
Refunded Ring
Regal Galestrider
Regal Star
Regenerating Belt of Vek'nilash
Regurgitated Seed Pod
Reinforced Bow
Reinforced Buckler
Reinforced Chain Belt
Reinforced Chain Boots
Reinforced Chain Bracers
Reinforced Chain Cloak
Reinforced Chain Gloves
Reinforced Chain Pants
Reinforced Chain Shoulderpads
Reinforced Chain Vest
Reinforced Leather Belt
Reinforced Leather Boots
Reinforced Leather Bracers
Reinforced Leather Cap
Reinforced Leather Gloves
Reinforced Leather Pants
Reinforced Leather Vest
Reinforced Linen Cape
Reinforced Locked Chest
Reinforced Steel Lockbox
Reinforced Targe
Reinforced Targe
Reinforced Woolen Shoulders
Reins of the Bengal Tiger
Reins of the Black War Tiger
Reins of the Frostsaber
Reins of the Golden Sabercat
Reins of the Leopard
Reins of the Night saber
Reins of the Nightsaber
Reins of the Pack Kodo
Reins of the Primal Leopard
Reins of the Spectral Bear
Reins of the Spotted Frostsaber
Reins of the Spotted Nightsaber
Reins of the Striped Dawnsaber
Reins of the Striped Frostsaber
Reins of the Striped Nightsaber
Reins of the Swift Dawnsaber
Reins of the Swift Frostsaber
Reins of the Swift Mistsaber
Reins of the Swift Spectral Tiger
Reins of the Swift Stormsaber
Reins of the Tawny Sabercat
Reins of the Winterspring Frostsaber
Rejected Roses
Rejuvenating Gem
Relentless Raider's Seal
Relentless Raider's Seal
Relic Blade
Relic Bundle
Relic Coffer Key
Relic Horn of Justice
Relic Hunter Belt
Relic of Righteousness
Relic of the Ancients
Relic of the Claw
Relic of the Dead
Relic of the Eye
Relic of the Fang
Relic of the Light
Relic of the Silent Shadow
Relic of Truth
Relic Stone of Piety
Relief's Boots, Legs, and Shoulders Set
Relief's Gloves and Belt Set
Relief's Helm and Chestpiece Set
Reliquary Key
Reliquary of Purity
Reliquary of Purity
Reliquary of Tyr
Reloading Assist Armbands
Remaining Drops of Purest Water
Remains of Trey Lightforge
Remedy of Arugal
Remote Detonator (Blue)
Remote Detonator (Red)
Remote Detonator Kit
Remote Explosive Charge
Renataki's Charm of Beasts
Renataki's Charm of Trickery
Renataki's Tooth
Rendered Spores
Renegotiated Ring
Renferrel's Findings
Repair Bot
Replica Crescent Necklace
Replica Dartol's Rod of Transformation
Replica Ironforge Air Rifle
Report on the Defias Brotherhood
Repurposed Hair Band
Resaan's Heirloom
Research Equipment
Researcher's Night Light
Resilience of the Scourge
Resilient Poncho
Resilient Sinew
Resolute Epiphany
Resonating Skull
Resonite Crystal
Resplendent Orb
Restabilization Cog
Restorative Bread
Restorative Potion
Restored Basher
Restored Bauble
Restored Bow
Restored Brown Leather Satchel
Restored Buckler
Restored Chopper
Restored Cleaver
Restored Cloak
Restored Cloth Belt
Restored Cloth Bracers
Restored Cloth Handwraps
Restored Cloth Helm
Restored Cloth Pants
Restored Cloth Shoes
Restored Cloth Shoulders
Restored Cloth Vest
Restored Dagger
Restored Greatstaff
Restored Healing Potion
Restored Heavy Brown Bag
Restored Leather Boots
Restored Leather Chaps
Restored Leather Gloves
Restored Leather Hood
Restored Leather Spaulders
Restored Leather Strap
Restored Leather Tunic
Restored Leather Wristcuffs
Restored Longsword
Restored Mail Belt
Restored Mail Boots
Restored Mail Chestpiece
Restored Mail Clasps
Restored Mail Coif
Restored Mail Legguards
Restored Mail Shoulderguards
Restored Mail Wristguards
Restored Mana Potion
Restored Necklace
Restored Plate Belt
Restored Plate Boots
Restored Plate Chestguard
Restored Plate Handguards
Restored Plate Helm
Restored Plate Legs
Restored Plate Shoulders
Restored Plate Wristguards
Restored Ring
Restored Shortsword
Restored Small Brown Pouch
Restored Smasher
Restored Spear
Restored Twilight Tablet
Restored Wand
Restoring Balm
Rethban Ore
Retractable Claw
Reverence
Reward Voucher
Rexxar's Testament
Rhapsody Malt
Rhok'delar, Longbow of the Ancient Keepers
Rhok'delar, Longbow of the Ancient Keepers DEP
Rhonin's Gold Coin
Ribbed Breastplate
Ribbly's Head
Rich Broth
Rich Purple Silk Shirt
Ridgeback Bracers
Ridgewell's Crate
Riding Gloves
Riding Gryphon Reins
Riding Turtle
Rig Blueprints
Right Arm of the Obliterator
Right Foot of the Obliterator
Right Piece of Lord Valthalak's Amulet
Right-Handed Blades
Right-Handed Brass Knuckles
Right-Handed Claw
Righteous Orb
Rime-encrusted Boots
Rin'ji's Secret
Ring of Awareness
Ring of Blackrock
Ring of Calm
Ring of Emperor Vek'lor
Ring of Entropy
Ring of Eternal Justice
Ring of Faith
Ring of Forlorn Spirits
Ring of Fortitude
Ring of Fury
Ring of Infinite Wisdom
Ring of Iron Will
Ring of Living Stone
Ring of Nature's Cycles
Ring of Protection
Ring of Pure Silver
Ring of Redemption
Ring of Ruin
Ring of Scorn
Ring of Spell Power
Ring of Spell Power
Ring of Spiritual Fervor
Ring of Subtlety
Ring of Swarming Thought
Ring of the Aristocrat
Ring of the Cryptstalker
Ring of the Dawn
Ring of the Desert Winds
Ring of the Devoured
Ring of the Dreadnaught
Ring of the Dreamwalker
Ring of the Earthshatterer
Ring of the Eternal Flame
Ring of the Fallen God
Ring of the Fallen Soldier
Ring of the Fallen Soldier
Ring of the Gathering Storm
Ring of the Godslayer
Ring of the Martyr
Ring of the Qiraji Fury
Ring of the Shadow
Ring of the Unliving
Ring of Unspoken Names
Ring of Zoram
Ringed Buckler
Ringed Buckler
Ringtail Girdle
Ripe Stormapple
Ripe Watermelon
Ripped Missive
Ripped Note
Ripped Pants
Ripped Prospector Belt
Ripped Wing Webbing
Riptear's Heart
Ritssyn's Ring of Chaos
Ritual Amice
Ritual Candle
Ritual Dagger
Ritual Salve
Ritual Stein
Rituals of Power
Riverglades Marsh Gas
Riverweed
Riveted Gauntlets
Roadwatcher's Confidence
Roamer's Leggings
Roast Raptor
Roasted Boar Meat
Roasted Kodo Meat
Roasted Quail
Roasted Quail
Robbie's Hat
Robe of Apprenticeship
Robe of Crystal Waters
Robe of Faith
Robe of Power
Robe of Solomon
Robe of the Archmage
Robe of the Keeper
Robe of the Void
Robe of Winter Night
Robes of Antiquity
Robes of Arcana
Robes of Fiery Devastation
Robes of the Guardian Saint
Robo-mechanical Guts
Roc Gizzard
Rock Chip
Rock Chipper
Rock Elemental Shard
Rock Garden
Rock Hammer
Rock Mace
Rock Maul
Rock Pulverizer
Rock Stalker Fang
Rocket Car Parts
Rocket Pilot Gloves
Rockfury Bracers
Rockjaw Blade
Rockscale Cod
Rod of Channeling
Rod of Deep Dominion
Rod of Helcular
Rod of Necromancy
Rod of Order
Rod of Sorrow
Rodentia Shortsword
Rog'mar Report
Rog'mar Supply Crate
Rogue's Diary
Rohan's Exorcism Censer
Roland's Mana Gem
Rolf and Malakai's Medallions
Romantic Poem
Rondel
Roofing Hammer
Roon's Kodo Horn
Root Sample
Root Tea
Roots Within Stone
Rose Colored Goggles
Rose Mantle
Rosecap
Rot Blossom
Rot Hide Ichor
Rot Totem
Rot-Covered Harpoon
Rot-Covered Harpoon
Rotflesh Mushroom
Rotten Apple
Rotten Eggs
Rotting Bear Carcass
Rotting Flesh
Rotting Wood
Rough Arrow
Rough Blasting Powder
Rough Boomstick
Rough Broad Axe
Rough Bronze Boots
Rough Bronze Bracers
Rough Bronze Cuirass
Rough Bronze Leggings
Rough Bronze Shoulders
Rough Copper Bomb
Rough Copper Chain Boots
Rough Copper Vest
Rough Crocolisk Scale
Rough Dynamite
Rough Grinding Stone
Rough Leather Belt
Rough Leather Boots
Rough Leather Bracers
Rough Leather Gloves
Rough Leather Pants
Rough Leather Vest
Rough Lizard Hide
Rough Quartz
Rough Sharpening Stone
Rough Sharpening Stone
Rough Stone
Rough Vulture Feathers
Rough Weightstone
Rough Wolf Pelt
Rough Wooden Staff
Rough-hewn Kodo Leggings
Roughshod Pike
Round Buckler
Round Buckler
Rousing Seed Pod
Royal Aegis of Perenolde
Royal Dagger
Royal Dangui
Royal Frostmane Girdle
Royal Highmark Vestments
Royal Qiraji Belt
Royal Scepter
Royal Scepter of Vek'lor
Royal Seal of Alexis
Royal Tea
Rubbing: Rune of Beth'Amara
Rubbing: Rune of Jin'yael
Rubbing: Rune of Markri
Rubbing: Rune of Sael'hai
Ruby-Adorned Blade
Rudimentary Necromancy Staff
Rudolph Gelhardt's Head
Rudolph Gelhardt's Head
Ruffled Feather
Ruga's Bulwark
Rugged Armor Kit
Rugged Cape
Rugged Hide
Rugged Leather
Rugged Leather Pants
Rugged Mail Gloves
Rugged Mail Vest
Rugged Trapper's Boots
Rugged Trapper's Pants
Rugged Trapper's Shirt
Rugwood Mantle
Ruined Bat Hide
Ruined Boar Pelt
Ruined Cat Pelt
Ruined Dragonhide
Ruined Gyrostabilizer
Ruined Jumper Cables
Ruined Jumper Cables XL
Ruined Leather Scraps
Ruined Pelt
Ruined Tome
Ruined Wolf Pelt
Rumbleshot's Ammo
Rumi of Gnomeregan: The Collected Works
Rumpled Kilt
Rumsey Rum
Rumsey Rum Black Label
Rumsey Rum Dark
Rumsey Rum Dark
Rumsey Rum Light
Rune of Aegis
Rune of Affliction
Rune of Alacrity
Rune of Ancestral Awakening
Rune of Arcane Specialization
Rune of Axe Specialization
Rune of Backdraft
Rune of Beast Mastery
Rune of Beckoning Light
Rune of Berserk
Rune of Blade Dance
Rune of Blood Frenzy
Rune of Blood Surge
Rune of Bloodshed
Rune of Burn
Rune of Burning Darkness
Rune of Carnage
Rune of Carve
Rune of Channeling
Rune of Chaos Bolt
Rune of Close Combat
Rune of Cobra Slayer
Rune of Cobra Strikes
Rune of Composure
Rune of Consuming Rage
Rune of Dagger Specialization
Rune of Deadly Brew
Rune of Decimation
Rune of Decoys
Rune of Defense Specialization
Rune of Demolition
Rune of Despair
Rune of Detonation
Rune of Devastate
Rune of Displacement
Rune of Divine Light
Rune of Divine Storm
Rune of Dual Wield Specialization
Rune of Duty
Rune of Duty
Rune of Earth Shield
Rune of Eclipse
Rune of Efflorescence
Rune of Endless Rage
Rune of Escape
Rune of Everlasting Affliction
Rune of Explosive Shot
Rune of Expose Weakness
Rune of Exposure
Rune of Fanaticism
Rune of Feral Combat Specialization
Rune of Fire Nova
Rune of Fire Specialization
Rune of Firepower
Rune of Fires Wake
Rune of Fist Weapon Specialization
Rune of Flagellation
Rune of Flanking
Rune of Focus
Rune of Focused Fire
Rune of Focused Rage
Rune of Forbidden Knowledge
Rune of Fortune
Rune of Foul Play
Rune of Frenzied Assault
Rune of Frost Specialization
Rune of Furious Thunder
Rune of Grace
Rune of Grace
Rune of Hammer of the Righteous
Rune of Haunting
Rune of Healing Rage
Rune of Healing Rain
Rune of Healing Specialization
Rune of Holy Specialization
Rune of Hope
Rune of Immolation Aura
Rune of Improved Sanctuary
Rune of Incinerate
Rune of Infernal Armor
Rune of Infusions
Rune of Inspiration
Rune of Instinct
Rune of Intervention
Rune of Invigoration
Rune of Invocation
Rune of Kill Command
Rune of Knives
Rune of Lacerate
Rune of Life
Rune of Light's Embrace
Rune of Lone Wolf
Rune of Mace Specialization
Rune of Main Gauche
Rune of Mark of Chaos
Rune of Marksmanship
Rune of Meditation Specialization
Rune of Mending
Rune of Mental Dexterity
Rune of Metamorphosis
Rune of Metamorphosis
Rune of Mutilation
Rune of Mutilation
Rune of Natural Potential
Rune of Nature Specialization
Rune of Nesting
Rune of Nourishing
Rune of Opening
Rune of Overcharged
Rune of Pandemic
Rune of Perfection
Rune of Perfection
Rune of Piety
Rune of Pole Weapon Specialization
Rune of Portals
Rune of Potency
Rune of Power
Rune of Precision
Rune of Primal Energy
Rune of Primordial Fury
Rune of Purifying Power
Rune of Quick Draw
Rune of Quick Strike
Rune of Raging Blow
Rune of Ranged Weapon Specialization
Rune of Rebuke
Rune of Recall
Rune of Recall
Rune of Righteous Vengeance
Rune of Riptide
Rune of Rolling Thunder
Rune of Ruthless Precision
Rune of Saber Slash
Rune of Sacred Shields
Rune of Sacrifice
Rune of Serpent Spread
Rune of Shadow Specialization
Rune of Shadowbolts
Rune of Shadowflames
Rune of Shadowstep
Rune of Shadowstrike
Rune of Shelling
Rune of Shield of Righteousness
Rune of Shiving
Rune of Shock and Awe
Rune of Single-Minded Fury
Rune of Skull Bash
Rune of Slaughter
Rune of Soul Siphon
Rune of Static Shock
Rune of Steady Shot
Rune of Subtlety
Rune of Survival
Rune of Sword Specialization
Rune of Synergy
Rune of Tactics
Rune of Teasing
Rune of Teleportation
Rune of Teleportation: Antechamber
Rune of Teleportation: Frostwyrm's Lair
Rune of the Assailant
Rune of the Assassin
Rune of the Avenger
Rune of the Bloodthirsty
Rune of the Bound Spirit
Rune of the Chimera
Rune of the Commander
Rune of the Coterie
Rune of the Crimson Tempest
Rune of the Dreamer
Rune of the Falling Star
Rune of the Felguard
Rune of the First Warrior
Rune of the Gladiator
Rune of the Guard Captain
Rune of the Guardian
Rune of the Guerrilla
Rune of the Hammer
Rune of the Jungle Cat
Rune of the Jungle King
Rune of the Knight
Rune of the Mind
Rune of the Moon Goddess
Rune of the Pact
Rune of the Poisoned Blade
Rune of the Protector
Rune of the Raptor
Rune of the Ravenous
Rune of the Resourceful
Rune of the Scrapper
Rune of the Sniper
Rune of the Southpaw
Rune of the Stars
Rune of the Storm
Rune of the Sun
Rune of the Swashbuckler
Rune of the Trapper
Rune of the Unbridled
Rune of the Warbringer
Rune of the Watchman
Rune of the Windstorm
Rune of the World Tree
Rune of Tidal Waves
Rune of Trickery
Rune of Two-Handed Mastery
Rune of Vengeance
Rune of Venom
Rune of Victory Rush
Rune of Warfare
Rune of Wickedness
Rune of Wild Growth
Rune of Wrath
Rune Thread
Rune-Etched Ring
Rune-Inscribed Note
Rune-Inscribed Parchment
Rune-inscribed Pendant
Rune-Inscribed Tablet
Runecloth
Runecloth Bag
Runecloth Bandage
Runecloth Belt
Runecloth Boots
Runecloth Cloak
Runecloth Cuffs
Runecloth Gloves
Runecloth Headband
Runecloth Pants
Runecloth Reagent Bag
Runecloth Robe
Runecloth Shoulders
Runecloth Tunic
Runed Arcanite Rod
Runed Copper Belt
Runed Copper Bracers
Runed Copper Breastplate
Runed Copper Gauntlets
Runed Copper Pants
Runed Copper Rod
Runed Gauntlets
Runed Golden Rod
Runed Mithril Hammer
Runed Scroll
Runed Silver Rod
Runed Stygian Belt
Runed Stygian Boots
Runed Stygian Leggings
Runed Truesilver Rod
Runes of Summoning
Runes of the Sorcerer-Kings
Runesteel Vambraces
Runesword of the Red
Runic Breastplate
Runic Darkblade
Runic Leather Armor
Runic Leather Belt
Runic Leather Bracers
Runic Leather Gauntlets
Runic Leather Headband
Runic Leather Pants
Runic Leather Shoulders
Runic Plate Boots
Runic Plate Helm
Runic Plate Leggings
Runic Plate Shoulders
Runic Stave
Runic Stone
Runn Tum Tuber
Runn Tum Tuber Surprise
Rushridge Boots
Russet Belt
Russet Boots
Russet Bracers
Russet Gloves
Russet Hat
Russet Pants
Russet Vest
Rust-covered Blunderbuss
Rusted Cage Key
Rusted Chain Belt
Rusted Chain Boots
Rusted Chain Bracers
Rusted Chain Gloves
Rusted Chain Leggings
Rusted Chain Vest
Rusted Claymore
Rusted Construct Parts
Rusted Engineering Parts
Rusted Iron Key
Rustic Belt
Rustleaf Fox Tail
Rustler Gloves
Rustmetal Bracers
Rusty Crowbar
Rusty Dagger
Rusty Gadget
Rusty Hatchet
Rusty Propeller Blade
Rusty Thieves' Tools
Rusty Warhammer
Ruzzgot's Shipment
RwlRwlRwlRwl!
Ryedol's Hammer
Ryedol's Lucky Pick
Ryson's Beacon
Ryson's Beacon
Saber Leggings
Sabertooth Fang
Sachet of Spirit Powder
Sack of "Picture" Books
Sack of Barley
Sack of Corn
Sack of Fish
Sack of Gems
Sack of Homebrew Hops
Sack of Homemade Bread
Sack of Murloc Heads
Sack of Rye
Sack of Spoils
Sack of Stolen Goods
Sack of Supplies
Sacred Band
Sacred Bangle
Sacred Burial Trousers
Sacred Candle
Sacred Cord
Sacred Frostsaber Meat
Sacred Highborne Writings
Sacred Mallet
Sacred Protector
Sacred Relic
Sacred Stag Bundle
Sacred Stag Heart
Sacrificial Shackles
Sacristan Band
Sadist's Collar
SAF-T Bell
SAF-T Bomb
SAF-T Bronze Bomb
SAF-T Casing
SAF-T Clever Dynamite
SAF-T Copper Bomb
SAF-T Disposable Parachute
SAF-T Dynamite
SAF-T Emergency Ripper: Everlook
SAF-T Jumbo Dynamite
SAF-T Nitro Boosts
SAF-T Tabs
SAF-T Teleport
SAF-T Tube
SAF-T Ultra Precision Scope
Safe Box Key
Safe Combination
Sage's Stave
Sage's Tea
Sageblade
Sagebrush Spaulders
Sageclaw
Sagefish Delight
Sailing Tunic
Sair's Copper Coin
Salbac Shield
Salma's Oven Mitts
Salt
Salt Shaker
Saltwater Murloc Eye
Salty Scorpid Venom
Salvaged Wooden Tower Shield
Salve and Salvation
Sam's Tome
Samha Essence
Samophlange
Samophlange Manual
Samophlange Manual Cover
Samophlange Manual Page
Samophlange Screwdriver
Sample Elven Gem
Sample Ichor
Sample of Indurium Ore
Sample of Zanzil's Altered Mixture
Sample Snapjaw Shell
Samuel's Remains
Sanctified Leather Helm
Sanctimonial Rod
Sand Crawler Meat
Sand Skitterer Fang
Sandals of Faith
Sandcomber Boots
Sandfury Coin
Sandpaper
Sandrunner Wristguards
Sandspire Gloves
Sandstalker Bracers
Sandstalker Breastplate
Sandstalker Gauntlets
Sandstorm Boots
Sandstorm Cover
Sandstrider's Mark
Sandworm Meat
Sandworm Skin Gloves
Sandy Scorpid Claw
Sanguine Pauldrons
Sanguine Sorcery
Sanguine Star
Sapphire of Aku'Mai
Sapphire of Sky
Sar'theris Striker
Sara Balloo's Plea
Sarah's Guide
Sarah's Ring
Saria's Knapsack
Sarilus Foulborne's Head
Sarkoth's Mangled Claw
Sarltooth's Talon
Sash of Sorrow
Satchel of Bronze Bombs
Satchel of Cards
Satchel of Cenarius
Satchel of Copper Bombs
Satchel of Cursed Mementos
Satchel of Dark Iron Bombs
Satchel of Iron Bombs
Satchel of Mementos
Satchel of Potions
Satchel of Silver Slaughter Coins
Sathrah's Sacrifice
Satyr Blood
Satyr Horns
Satyr's Rod
Satyrweed
Satyrweed Bulb
Satyrweed Sample
Satyrweed Tincture
Satyrweed Tincture
Sauteed Sunfish
Savage Bear Claw
Savage Coast Blue Sailfin
Savage Coast Report Bundle
Savage Frond
Savage Guard
Savage Mail Boots
Savage Mail Shoulders
Savage Mail Tunic
Savannah Lion Hide
Savannah Lion Tusk
Savory Deviate Delight
Savory Shen'dralar Steak
Savory Stag Sliders
Savory Turtle Stew
Savory Whimsyfin Delight
Saw Blade
Sawbones Shirt
Sawtooth Snapper Claw
Sawyer Family Ledger
Sawyer Family Seal
Sayge's Fortune #1
Sayge's Fortune #10
Sayge's Fortune #11
Sayge's Fortune #12
Sayge's Fortune #13
Sayge's Fortune #14
Sayge's Fortune #15
Sayge's Fortune #16
Sayge's Fortune #17
Sayge's Fortune #18
Sayge's Fortune #19
Sayge's Fortune #2
Sayge's Fortune #20
Sayge's Fortune #21
Sayge's Fortune #22
Sayge's Fortune #23
Sayge's Fortune #24
Sayge's Fortune #25
Sayge's Fortune #26
Sayge's Fortune #27
Sayge's Fortune #28
Sayge's Fortune #29
Sayge's Fortune #3
Sayge's Fortune #4
Sayge's Fortune #5
Sayge's Fortune #6
Sayge's Fortune #7
Sayge's Fortune #8
Sayge's Fortune #9
Scaber Stalk
Scale of Old Murk-Eye
Scale of Onyxia
Scale of the Tidebender
Scalegut Belt
Scalegut Clenchers
Scalegut Treaders
Scalemail Belt
Scalemail Boots
Scalemail Bracers
Scalemail Gloves
Scalemail Pants
Scalemail Vest
Scallop Shell
Scarab Bag
Scarab Brooch
Scarab Coffer Key
Scarab Trousers
Scarce Herb Seeds
Scarlet Armband
Scarlet Banner
Scarlet Cannonball
Scarlet Crusade Attack Plans
Scarlet Crusade Documents
Scarlet Dagger
Scarlet Dart Tuber
Scarlet Great Axe
Scarlet Initiate Robes
Scarlet Initiate's Uniform
Scarlet Insignia Ring
Scarlet Keyring
Scarlet Lieutenant Signet Ring
Scarlet Staff
Scarlet Staff
Scarlet Tower Shield
Scarlet Uniform Belt
Scavenged Goods
Scavenged Magram Armament
Scavenger Paw
Scavenger Tunic
Scavenger's Ring
Scented Candle
Scented Runewood Brooch
Scepter of Beckoning: Fire
Scepter of Beckoning: Stone
Scepter of Beckoning: Thunder
Scepter of Beckoning: Water
Scepter of Celebras
Scepter of the False Prophet
Scepter of Vectus
Sceptre of Light
Schematic: Accurate Scope
Schematic: Arcane Bomb
Schematic: Arcanite Dragonling
Schematic: Bent Goggles
Schematic: Biznicks 247x128 Accurascope
Schematic: Bloodvine Goggles
Schematic: Bloodvine Lens
Schematic: Blue Firework
Schematic: Blue Rocket Cluster
Schematic: Bright-Eye Goggles
Schematic: Catseye Ultra Goggles
Schematic: Centaur Banner Deployment Device
Schematic: Clanking Cord
Schematic: Cluster Launcher
Schematic: Compact Critter Carrier
Schematic: Core Marksman Rifle
Schematic: Craftsman's Monocle
Schematic: Creepy Censor Sensors
Schematic: Dark Iron Bomb
Schematic: Dark Iron Rifle
Schematic: Deadly Scope
Schematic: Deepdive Helmet
Schematic: Delicate Arcanite Converter
Schematic: Dented Goggles
Schematic: Dimensional Transporter: Mt. Hyjal
Schematic: Discombobulator Ray
Schematic: Emergency Field Cloak
Schematic: Enormous Tranquilizer Dart
Schematic: EZ and SAF Field Transporter: Mt. Hyjal
Schematic: EZ-Thro Bronze Mortar
Schematic: EZ-Thro Copper Bomb XL
Schematic: EZ-Thro Dark Bomb
Schematic: EZ-Thro Dynamite
Schematic: EZ-Thro Dynamite II
Schematic: EZ-Thro Field Transporter: Gadgetzan
Schematic: EZ-Thro Fireproof Fuse
Schematic: EZ-Thro Grenade
Schematic: EZ-Thro Magnetic Displacer
Schematic: EZ-Thro Mana Bomb
Schematic: Ez-Thro Radiation Bomb
Schematic: EZ-Thro Shell
Schematic: EZ-Thro Thorium Grenade
Schematic: EZ-Thro Tru-Trigger
Schematic: EZ-Thro Wrap
Schematic: Field Repair Bot 74A
Schematic: Firework Launcher
Schematic: Flame Deflector
Schematic: Flash Bomb
Schematic: Flawless Arcanite Rifle
Schematic: Floppy Goggles
Schematic: Force Reactive Disk
Schematic: G.R.R.-Nade
Schematic: Gizmo Girdle
Schematic: Gnomish Alarm-O-Bot
Schematic: Gnomish Army Knife
Schematic: Gnomish Cloaking Device
Schematic: Gnomish Poultryizer
Schematic: Gnomish Universal Remote
Schematic: Gnomish Weather Machine
Schematic: Goblin Jumper Cables
Schematic: Goblin Jumper Cables XL
Schematic: Goblin Land Mine
Schematic: Goblin Mining Helmet
Schematic: Goblin Rocket Boots
Schematic: Green Firework
Schematic: Green Rocket Cluster
Schematic: Gyrofreeze Ice Reflector
Schematic: Harvester Override Signalcaster
Schematic: High-Yield Radiation Bomb
Schematic: Hoof-Shaped Foot Pedal
Schematic: Hyper Deluxe Sniper Rifle Mk XVII
Schematic: Hyper-Radiant Flame Reflector
Schematic: Hyperconductive Goldwrap
Schematic: Ice Deflector
Schematic: Large Blue Rocket
Schematic: Large Blue Rocket Cluster
Schematic: Large Green Rocket
Schematic: Large Green Rocket Cluster
Schematic: Large Purple Rocket
Schematic: Large Purple Rocket Cluster
Schematic: Large Red Rocket
Schematic: Large Red Rocket Cluster
Schematic: Large Seaforium Charge
Schematic: Large White Rocket
Schematic: Large White Rocket Cluster
Schematic: Large Yellow Rocket
Schematic: Large Yellow Rocket Cluster
Schematic: Lifelike Mechanical Toad
Schematic: Lil' Smoky
Schematic: Loot-A-Rang
Schematic: Lovingly Crafted Boomstick
Schematic: Major Recombobulator
Schematic: Master Engineer's Goggles
Schematic: Masterwork Target Dummy
Schematic: Mechanical Dragonling
Schematic: Mechanical Squirrel
Schematic: Minor Recombobulator
Schematic: Mithril Heavy-bore Rifle
Schematic: Mithril Mechanical Dragonling
Schematic: Moonsight Rifle
Schematic: No Slip SAF-T Padding
Schematic: Parachute Cloak
Schematic: Pet Bombling
Schematic: Polished Truesilver Gears
Schematic: Pop-Up Shrub
Schematic: Portable Bronze Mortar
Schematic: Powerful Seaforium Charge
Schematic: Purple Rocket Cluster
Schematic: Red Firework
Schematic: Red Rocket Cluster
Schematic: SAF-T Bell
Schematic: SAF-T Bomb
Schematic: SAF-T Bronze Bomb
Schematic: SAF-T Casing
Schematic: SAF-T Clever Dynamite
Schematic: SAF-T Copper Bomb
Schematic: SAF-T Disposable Parachute
Schematic: SAF-T Dynamite
Schematic: SAF-T Emergency Ripper: Everlook
Schematic: SAF-T Jumbo Dynamite
Schematic: SAF-T Nitro Boosts
Schematic: SAF-T Tabs
Schematic: SAF-T Teleport
Schematic: SAF-T Tube
Schematic: SAF-T Ultra Precision Scope
Schematic: Satchel of Bronze Bombs
Schematic: Satchel of Copper Bombs
Schematic: Satchel of Dark Iron Bombs
Schematic: Satchel of Iron Bombs
Schematic: Semisafe Transporter: New Avalon
Schematic: Serrated Strap
Schematic: Shadow Goggles
Schematic: Shafety Sheep
Schematic: Shredder Autosalvage Unit
Schematic: Sludge Suppressor
Schematic: Small Blue Rocket
Schematic: Small Green Rocket
Schematic: Small Purple Rocket
Schematic: Small Red Rocket
Schematic: Small Seaforium Charge
Schematic: Small White Rocket
Schematic: Small Yellow Rocket
Schematic: Snake Burst Firework
Schematic: Sniper Scope
Schematic: Snowmaster 9000
Schematic: Soul Vessel
Schematic: Spellpower Goggles Xtreme
Schematic: Spellpower Goggles Xtreme Plus
Schematic: Stealthman 52
Schematic: Steam Tonk Controller
Schematic: Stuckbutton Goggles
Schematic: Swiftfeather Arrow
Schematic: Swiftstrike Shot
Schematic: Thorium Grenade
Schematic: Thorium Rifle
Schematic: Thorium Shells
Schematic: Thorium Tube
Schematic: Thorium Widget
Schematic: Tru-Trigger Frag Bomb
Schematic: Truesilver Transformer
Schematic: Ultra-Flash Shadow Reflector
Schematic: Ultralight Goblin Glider
Schematic: Ultrasafe Rechargeable Battery
Schematic: Unsanctified Grenade
Schematic: Voice Amplification Modulator
Schematic: Whimsical Waistwrap
Schematic: Whirling Truesilver Gearwall
Schematic: White Rocket Cluster
Schematic: World Enlarger
Schematic: Yellow Rocket Cluster
Scholarly Pendant
Scimitar
Scooby Snack
Scorched Cape
Scorched Ectoplasm
Scorched Leather Pouch
Scorched Rocket Boots
Scorched Spider Fang
Scorching Sash
Scorn's Icy Choker
Scorpashi Sash
Scorpashi Venom
Scorpid Scale
Scorpid Stinger
Scorpid Surprise
Scorpid Worker Tail
Scorpok Pincer
Scourge Banner
Scourge Data
Scourge Shadow Scalpel
Scourge: Undead Menace or Misunderstood?
Scout Ranger's Dagger
Scout's Blade
Scout's Blade
Scout's Blade
Scout's Blade
Scout's Blade
Scout's Cloak
Scout's Dagger
Scout's Medallion
Scout's Medallion
Scout's Medallion
Scout's Medallion
Scout's Medallion
Scout's Tabard
Scout's Tabard
Scouting Spaulders
Scoutmaster's Eye
Scoutmaster's Eyepatch
Scrap Metal
Scrap of Horde Heraldry
Scrap of Paper
Scrap of Parchment
Scrap of Parchment
Scrap of Torn Cloth
Scrapper's Salvage
Scratched Claymore
Scratching Stick
Scrawled Parchment
Scrawny Ursera Claw
Screecher Belt
Scribbled Directions to Sulfur Vents
Scribbled I.O.U.
Scribbled Letter
Scribbled Note
Scrimshank's Surveying Gear
Scroll of Agility
Scroll of Agility II
Scroll of Agility III
Scroll of Agility IV
Scroll of Arcane Accuracy I
Scroll of Arcane Angling
Scroll of Arcane Power I
Scroll of Arcane Protection - Fire I
Scroll of Arcane Protection - Frost I
Scroll of Arcane Recovery I
Scroll of Cat Familiar
Scroll of Celebras
Scroll of Comprehension
Scroll of Confuse Beast
Scroll of Controlled Displacement
Scroll of Cryoblast
Scroll of Frog Familiar
Scroll of Geomancy
Scroll of Greater Cryoblast
Scroll of Imbue Accuracy
Scroll of Imbue Baleflame
Scroll of Imbue Balefrost
Scroll of Imbue Chillknife
Scroll of Imbue Flame
Scroll of Imbue Frost
Scroll of Imbue Greater Flame
Scroll of Imbue Greater Frost
Scroll of Imbue Iceknife
Scroll of Imbue Lesser Flame
Scroll of Imbue Manablade
Scroll of Imbue Precision
Scroll of Imbue Quickening
Scroll of Imbue Spark
Scroll of Imbue Spellbreak
Scroll of Imbue Striking
Scroll of Intellect
Scroll of Intellect II
Scroll of Intellect III
Scroll of Intellect IV
Scroll of Khadgar's Unlocking
Scroll of Lesser Spatial Mending
Scroll of Liminal Passage
Scroll of Messaging
Scroll of Minor Evocation
Scroll of Myzrael
Scroll of Overwhelming Power
Scroll of Polymorph: Odd Melon
Scroll of Protection
Scroll of Protection II
Scroll of Protection III
Scroll of Protection IV
Scroll of Rat Familiar
Scroll of Rebuke Elemental
Scroll of Reintegration
Scroll of Spatial Mending
Scroll of Spirit
Scroll of Spirit II
Scroll of Spirit III
Scroll of Spirit IV
Scroll of Stamina
Scroll of Stamina II
Scroll of Stamina III
Scroll of Stamina IV
Scroll of Strength
Scroll of Strength II
Scroll of Strength III
Scroll of Strength IV
Scroll of the Blade
Scroll of the Saber
Scroll of Wit
Scroll: CHAP BALK WELLES
Scroll: Create Crest of Beckoning
Scroll: Create Crest of Beckoning
Scroll: Create Crest of Beckoning
Scroll: Create Crest of Beckoning
Scroll: Create Scepter of Beckoning
Scroll: Create Scepter of Beckoning
Scroll: Create Scepter of Beckoning
Scroll: Create Scepter of Beckoning
Scroll: Create Signet of Beckoning
Scroll: Create Signet of Beckoning
Scroll: Create Signet of Beckoning
Scroll: Create Signet of Beckoning
Scroll: Create Signet of Beckoning
Scroll: CWAL
Scroll: DOST OREM
Scroll: Essence of Fire
Scroll: Essence of Frost
Scroll: FORGOT HOOF THUD
Scroll: KEEP CLEF FOCI
Scroll: KWYJIBO
Scroll: LOWER PING WHOMEVER
Scroll: OMIT KESA
Scroll: PEATCHY ATTAX
Scroll: RARE SERVICHI RADAR
Scroll: SEENECS FO ROFTS
Scroll: SERELS PATALIS GNEMIND
Scroll: SHOOBEEDOOP
Scroll: STHENIC LUNATE
Scroll: THAW WORDS
Scroll: TOPAZ YORAK
Scroll: UPDOG
Scroll: VOCE WELL
Scroll: WUBBA WUBBA
Scrolls of Blinding Light
Scryer's Key
Scrying Scope
Scrying Scope
Scuffed Cuffs
Scuffed Dagger
Scuffed Shipping Crate
Scum Covered Bag
Scythe of the Unseen Path
Sea Creature Bones
Sea Dog Britches
Sea Giant's Toe Ring
Sea Monster's Head
Sea Turtle Remains
Seadog's Battered Cuffs
Seafire Band
Seaforium Booster
Seaforium Mining Charge
Seahorn's Sealed Letter
Seal of Armorcrafting
Seal of Ravenholdt
Seal of the Damned
Seal of the Expedition
Seal of the Expedition
Seal of the Expedition
Seal of the Expedition
Seal of the Ranger
Seal of the Warden
Seal of the Warrior
Seal of Wrynn
Sealed Apprentice Crate
Sealed Apprentice Crate
Sealed Apprentice Crate
Sealed Apprentice's Writ
Sealed Artisan Crate
Sealed Artisan Crate
Sealed Artisan Crate
Sealed Artisan's Writ
Sealed Azure Bag
Sealed Blood Container
Sealed Company Request
Sealed Craftsman's Writ
Sealed Craftsman's Writ
Sealed Crate
Sealed Description of Thredd's Visitor
Sealed Elite Crate
Sealed Elite Crate
Sealed Elite Crate
Sealed Envelope
Sealed Expert Crate
Sealed Expert Crate
Sealed Expert Crate
Sealed Expert's Writ
Sealed Field Testing Kit
Sealed Folder
Sealed Journeyman Crate
Sealed Journeyman Crate
Sealed Journeyman Crate
Sealed Journeyman's Writ
Sealed Letter
Sealed Letter to Ag'tor
Sealed Letter to Archmage Malin
Sealed Letter to Balthule
Sealed Letter to Elissa
Sealed Note to Advisor Belgrum
Sealed Note to Elling
Sealed Note to Watcher Backus
Sealed Reliquary of Purity
Sealed Research Report
Sealed Research Report
Sealed Research Report
Sealed Research Report
Sealed Research Report
Sealed Research Report
Sealed Venom Container
Seals of the Sin'dorei
Seared Mail Girdle
Seared Mail Vest
Searing Collar
Searing Coral
Searing Golden Blade
Searing Gourd
Searing Heart
Searing Tongue
Searing Totem Scroll
Seasonal Fish Steaks
Seasoned Fighter's Cloak
Seasoned Wolf Kabob
Seaspray Bracers
Seaweed
Seawolf Gloves
Sebacious Poison
Second Mosh'aru Tablet
Second Relic Fragment
Second Sigil Fragment
Secrecy of Plans
Secret Note #1
Secret Note #2
Secret Note #3
Secret Plans: Fiery Flux
Secret Safe Key
Secrets of the Dreamers
Secure Crate
Security DELTA Data Access Card
Sedgeweed Britches
Seed Hybridizer
Seed of Life
Seed of the Ancients
Seed Voucher
Seedtime Hoop
Seeping Gizzard
Seeping Slime Essence
Seer's Fine Stein
Seer's Mantle
Self-locking Ironpaper
Sending Sigil
Senggin Root
Senior Sergeant's Insignia
Senior Sergeant's Insignia
Senior Sergeant's Insignia
Senir's Report
Sentinel Advanced Care Package
Sentinel Basic Care Package
Sentinel Musket
Sentinel Standard Care Package
Sentinel's Belt
Sentinel's Blade
Sentinel's Blade
Sentinel's Blade
Sentinel's Blade
Sentinel's Blade
Sentinel's Boots
Sentinel's Card
Sentinel's Chain Leggings
Sentinel's Gauntlet
Sentinel's Gloves
Sentinel's Guard
Sentinel's Lamellar Legguards
Sentinel's Leather Pants
Sentinel's Libram
Sentinel's Lizardhide Pants
Sentinel's Medallion
Sentinel's Medallion
Sentinel's Medallion
Sentinel's Medallion
Sentinel's Medallion
Sentinel's Pauldrons
Sentinel's Plate
Sentinel's Plate Legguards
Sentinel's Sabatons
Sentinel's Sight
Sentinel's Silk Leggings
Sentinel's Waistguard
Sentinel's Wristguards
Sentry Buckler
Seraph's Strike
Serena's Head
Serenity
Serenity Field
Sergeant Major's Cape
Sergeant Major's Cape
Sergeant Major's Cape
Sergeant Major's Chain Armguards
Sergeant Major's Chain Armguards
Sergeant Major's Dragonhide Armsplints
Sergeant Major's Dragonhide Armsplints
Sergeant Major's Leather Armsplints
Sergeant Major's Leather Armsplints
Sergeant Major's Plate Wristguards
Sergeant Major's Plate Wristguards
Sergeant Major's Silk Cuffs
Sergeant Major's Silk Cuffs
Sergeant's Cape
Sergeant's Cape
Sergeant's Cape
Sergeant's Cloak
Sergeant's Cloak
Sergeant's Cloak
Sergeant's Cloak
Serpent Clasp Belt
Serpentbloom
Serrated Knife
Serrated Petal
Servomechanic Sledgehammer
Sethir's Journal
Settler's Leggings
Seven of Beasts
Seven of Dunes
Seven of Elementals
Seven of Nightmares
Seven of Plagues
Seven of Portals
Seven of Warlords
Seven of Wilds
Severed Bat Claw
Severed Bat Head
Severed Centaur Head
Severed Gnoll Head
Severed Harpy Head
Severed Horn of the Defiler
Severed Kobold Head
Severed Legashi Horn
Severed Murloc Head
Severed Night Elf Head
Severed Owl Head
Severed Pincer
Severed Quilboar Head
Severed Spider Head
Severed Talon
Severed Tiger Head
Severed Troll Head
Severed Voodoo Claw
Severed Wendigo Paw
Sevren's Orders
Sewing Gloves
Sewing Machine
Sha'ni's Nose-Ring
Sha'ni's Ring
Shabby Knot
Shabby Spaulders
Shackle Key
Shackle Key
Shackled Girdle
Shadeleaf
Shadow Boots
Shadow Carving
Shadow Circlet
Shadow Crescent Axe
Shadow Gauntlets
Shadow Gloves
Shadow Goggles
Shadow Gown
Shadow Guard
Shadow Hood
Shadow Hunter Knife
Shadow Leggings
Shadow Lord Fel'dan's Head
Shadow Mantle of the Dawn
Shadow Oil
Shadow Panther Heart
Shadow Protection Potion
Shadow Sash
Shadow Silk
Shadow Sword
Shadowcat Hide
Shadoweave Boots
Shadoweave Gloves
Shadoweave Mask
Shadoweave Pants
Shadoweave Robe
Shadoweave Shoulders
Shadowforge Key
Shadowforge Torch
Shadowgale Pants
Shadowgale Squirrel
Shadowgem
Shadowglen Gift Voucher
Shadowhide Leggings
Shadowhide Pendant
Shadowmaw Claw
Shadowscythe
Shadowshard Fragment
Shadowskin Gloves
Shadowskin Spaulders
Shadowsong Family Signet
Shadowsong Family Signet
Shadowsong's Sorrow
Shadowstalker Scalp
Shadowsworn Note
Shadowtooth Bag
Shadowy Belt
Shadowy Bracers
Shadowy Potion
Shadra's Venom
Shadumbra's Head
Shafety Sheep
Shaky's Payment
Shallow Bindings
Shaman Voodoo Charm
Shard of Crystallized Light
Shard of Light
Shard of Light
Shard of the Defiler
Shard of the Fallen Star
Shard of the Green Flame
Shard of the Splithooves
Shard of Water
Shardtooth E'ko
Shardtooth Meat
Sharp Arrow
Sharp Axe
Sharp Canine
Sharp Claw
Sharp Kitchen Knife
Sharp Shortsword
Sharp Throwing Axe
Sharp Ursera Tooth
Sharpbeak's Feather
Sharpened Letter Opener
Sharpened Silithid Femur
Sharpening Wheel
Sharptalon's Claw
Shattered Eggshells
Shattered Necklace
Shattered Necklace
Shattered Necklace Power Source
Shattered Necklace Ruby
Shattered Necklace Sapphire
Shattered Necklace Topaz
Shattered Orb Fragment
Shattered Pauldron of Rivendare
Shattered Phylactery
Shattered Sword of Marduk
Shatterspear Offering
Shaw's Report
Shawarmageddon
Shawn's Super Special Swami Hat
Shay's Bell
Sheaf of Cards
Sheathed Trol'kalar
Shed Dark Dragonscale
Shed Lizard Skin
Sheen of Zanza
Shellfish
Shen'dorei Magister's Belt
Shen'dorei Magister's Boots
Shen'dorei Magister's Cloak
Shen'dorei Magister's Gloves
Shen'dorei Magister's Helm
Shen'dorei Magister's Leggings
Shen'dorei Magister's Pauldrons
Shen'dorei Magister's Robe
Shen'dorei Magister's Vest
Shen'dorei Peacekeeper's Belt
Shen'dorei Peacekeeper's Boots
Shen'dorei Peacekeeper's Cloak
Shen'dorei Peacekeeper's Gloves
Shen'dorei Peacekeeper's Helm
Shen'dorei Peacekeeper's Leggings
Shen'dorei Peacekeeper's Pauldrons
Shen'dorei Peacekeeper's Robe
Shen'dorei Peacekeeper's Vest
Shen'dorei Signet
Shen'dorei Skyseer's Belt
Shen'dorei Skyseer's Boots
Shen'dorei Skyseer's Cloak
Shen'dorei Skyseer's Gloves
Shen'dorei Skyseer's Helm
Shen'dorei Skyseer's Leggings
Shen'dorei Skyseer's Pauldrons
Shen'dorei Skyseer's Robe
Shen'dorei Skyseer's Vest
Shen'dorei Tabard
Shen'dorei Windwell
Shepherd's Girdle
Shepherd's Gloves
Shield of the Faith
Shield, Lordaeron Guard
Shieldplate Sabatons
Shifter's Belt
Shifting Cloak
Shimmering Amice
Shimmering Basilisk Skin
Shimmering Bracers
Shimmering Frond
Shimmering Grave Dust
Shimmering Molten Mineral
Shimmering Silk Robes
Shimmering Stave
Shimmerweed
Shimmerwine Shanker
Shimmerwine Spirits
Shindrell's Note
Shining Armplates
Shining Boots
Shining Circlet
Shining Gloves
Shining Gown
Shining Leggings
Shining Mithril Boots
Shining Mithril Breastplate
Shining Mithril Gauntlet
Shining Mithril Helm
Shining Mithril Pants
Shining Mithril Pauldrons
Shining Sash
Shining Silver Breastplate
Shinkicker Boots
Shinsollo
Shiny Bauble
Shiny Bracelet
Shiny Dinglehopper
Shiny Dirk
Shiny Fish Scales
Shiny Junk
Shiny Polished Stone
Shiny Red Apple
Shiny Seashell
Shiny War Axe
Ship Schedule
Shipment of Boots
Shipment of Iron
Shipment of Stranglethorn Lumber
Shipment to Farholde Keep
Shipment to Galvan
Shipment to Nethergarde
Shipping Label
Shipping Label
Shipwreck Cache Key
Shipwright's Satchel
Shirt
Shivsprocket's Shiv
Shizzle's Drizzle Blocker
Shizzle's Muzzle
Shizzle's Nozzle Wiper
Shoddy Blunderbuss
Short Cutlass
Short Duskbat Cape
Short Sabre
Short Spear
Short Staff
Short Stout
Short-handled Battle Axe
Shortsword
Shoulderpads of Faith
Shoulderplates of Scaleslaying
Shoulders of Scaleslaying
Shrapnel Blaster
Shredded Parchment
Shredded Work Order
Shredder Autosalvage Unit
Shredder Operating Gloves
Shredder Operating Manual - Chapter 1
Shredder Operating Manual - Chapter 2
Shredder Operating Manual - Chapter 3
Shredder Operating Manual - Page 1
Shredder Operating Manual - Page 10
Shredder Operating Manual - Page 11
Shredder Operating Manual - Page 12
Shredder Operating Manual - Page 2
Shredder Operating Manual - Page 3
Shredder Operating Manual - Page 4
Shredder Operating Manual - Page 5
Shredder Operating Manual - Page 6
Shredder Operating Manual - Page 7
Shredder Operating Manual - Page 8
Shredder Operating Manual - Page 9
Shredder Operation Instructions
Shredder Turbocharger
Shriekling Matriarch's Head
Shriekling Talons
Shrike Bat Fang
Shrine Bauble
Shroud of Infinite Wisdom
Shroud of Unspoken Names
Shrunken Head
Shucking Gloves
SI:7 Disguise Kit
SI:7 Insignia (Fredo)
SI:7 Insignia (Rutger)
SI:7 Insignia (Turyen)
Sickle of Unyielding Strength
Sickly Looking Fish
Sida's Bag
Sidegunner Shottie
Siege Brigade Vest
Sigil Fragment
Sigil of Arathor
Sigil of Ignaeus
Sigil of Strom
Sigil of the Hammer
Sigil of the Keeper
Sigil of Thoradin
Sigil of Trollbane
Sign of the Earth
Signed Field Duty Papers
Signed Procurement Contract
Signed Recruitment Letter
Signet of Akir
Signet of Beckoning: Fire
Signet of Beckoning: Stone
Signet of Beckoning: Thunder
Signet of Beckoning: Water
Signet of Expertise
Signet of the Fallen Defender
Signet of the Unseen Path
Signet of Unyielding Strength
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Signet Ring of the Bronze Dragonflight
Silent Hunter
Silithid Carapace Fragment
Silithid Chitin
Silithid Egg
Silithid Goo
Silithid Heart
Silithid Ichor
Silithid Talon
Silithus Venom Sample
Silixiz's Tower Key
Silk Bandage
Silk Cloth
Silk Headband
Silk Mantle of Gamn
Silk Reagent Bag
Silken Thread
Silksand Star
Silkstream Cuffs
Silky Boots
Silky Circlet
Silky Gloves
Silky Gown
Silky Leggings
Silky Sash
Silver Bar
Silver Contact
Silver Dawning's Lockbox
Silver Dress Robes
Silver Hakkari Bijou
Silver Hook
Silver Necklace
Silver Ore
Silver Piffeny Band
Silver Rod
Silver Scarab
Silver Shafted Arrow
Silver Skeleton Key
Silver Spade
Silver Star
Silver Totem of Aquementas
Silver-lined Bracers
Silver-plated Shotgun
Silver-thread Rod
Silverbane Slicer
Silvered Bronze Boots
Silvered Bronze Breastplate
Silvered Bronze Gauntlets
Silvered Bronze Leggings
Silvered Bronze Shoulders
Silverleaf
Silvermane Stalker Flank
Silvermoon Shimmerwine
Silverrune Greaves
Silverwing Battle Hymn
Silverwing Battle Tabard
Silverwing Sentinel Charm
Silverwing Talisman of Merit
Silvery Claws
Silvery Spinnerets
Silvia's Sword
Simone's Cultivating Hammer
Simone's Head
Simple Bands
Simple Black Dress
Simple Branch
Simple Buckler
Simple Cape
Simple Cord
Simple Dagger
Simple Dress
Simple Flour
Simple Gloves
Simple Kilt
Simple Leather Satchel
Simple Letter
Simple Linen Boots
Simple Linen Pants
Simple Memorandum
Simple Note
Simple Note
Simple Parchment
Simple Parchment
Simple Poultice
Simple Rune
Simple Scroll
Simple Shoes
Simple Sigil
Simple Tablet
Simple Wildflowers
Simple Wood
Sin'dorei Tome of Summoning
Sin'dorei Tome of Summoning
Sinew Thread
Sinew Thread
Singed Cloth Robe
Singed Corestone
Singed Letter
Singed Message
Singed Note
Singed Scale
Singed Scroll Fragment
Singing Blue Crystal
Singing Crystal Shard
Sinister Squashling
Sip of Lemonale
Sister's Half-Key
Six of Beasts
Six of Dunes
Six of Elementals
Six of Nightmares
Six of Plagues
Six of Portals
Six of Warlords
Six of Wilds
Sixth Mosh'aru Tablet
Skeletal Artifact
Skeletal Fragments
Skeletal Hitching Post
Skeletal Steed
Skeletal Steed Reins
Skeleton Finger
Skeleton Key
Skeleton Key Mold
Skilled Handling Gloves
Skin of Dwarven Stout
Skin of Shadow
Skin of Sweet Rum
Skin of the Great Sandworm
Skinning Knife
Skirmisher's Leather Belt
Skirmisher's Leather Gloves
Skirmisher's Mail Belt
Skirmisher's Mail Boots
Skirmisher's Mail Bracers
Skirmisher's Mail Gauntlets
Skirmisher's Mail Sabatons
Skirmisher's Mail Shoulders
Skittering Blood
Skonk's List
Skorn's Hammer
Skorn's Rifle
Skulker's Leather Belt
Skulker's Leather Boots
Skulker's Leather Bracers
Skulker's Leather Gauntlets
Skulker's Leather Gloves
Skulker's Leather Shoes
Skulker's Leather Shoulder
Skulker's Leather Waistguard
Skulker's Shiv
Skull Gift
Skull Hatchet
Skull Key
Skull of Horgus
Skull of Impending Doom
Skull of Korrak
Skull of the Coldbringer
Skull Ring
Skull Wrapping Paper
Skull-Shaped Geode
Skullbasher
Skullchipper
Skullspell Orb
Skullsplitter
Skullsplitter Coin
Skullsplitter Fetish
Skullsplitter Tusk
Skullstone Hammer
Skullthumper
Skyborne Tabard
Skybreaker Bulwark
Skycaller's Leather Belt
Skycaller's Leather Boots
Skycaller's Leather Bracers
Skycaller's Leather Gauntlets
Skycaller's Leather Gloves
Skycaller's Leather Shoes
Skycaller's Leather Shoulders
Skycaller's Leather Waistguard
Skycaller's Mail Belt
Skycaller's Mail Boots
Skycaller's Mail Bracers
Skycaller's Mail Gauntlets
Skycaller's Mail Sabatons
Skycaller's Mail Shoulders
Skychain Belt
Skylord Plume
Skysilk Wristguards
Skywall Souffle
Skywatcher's Vestments
Slab of Carrion Worm Meat
Slagplate Gauntlets
Slagplate Leggings
Slagtree's Lost Tools
Slatemetal Cutlass
Slayer's Crest
Sleek Bat Pelt
Sleepers' Key
Sleeping Robes
Slice of Carrie's Apple Pie
Slidore's Beacon
Slightly Creased Note
Slime Ward - Fel Ash Experimentation Notes
Slimy Bag
Slimy Bone
Slimy Ichor
Slimy Murloc Scale
Slimy Pinecone
Slimy Smoothie
Slippery Dalaran Relic
Slitherskin Mackerel
Sludgy Bits
Slumber Sand
Slushberry Brandy
Small Ammo Pouch
Small Bag of Coins
Small Barnacled Clam
Small Bat Skull
Small Black Pouch
Small Blue Pouch
Small Blue Rocket
Small Brass Key
Small Brilliant Shard
Small Bronze Bomb
Small Brown Pouch
Small Brown-wrapped Package
Small Chest
Small Claw
Small Dagger
Small Egg
Small Flame Sac
Small Furry Paw
Small Glimmering Shard
Small Glowing Shard
Small Green Dagger
Small Green Pouch
Small Green Rocket
Small Knife
Small Leather Ammo Pouch
Small Leather Collar
Small Locked Chest
Small Lustrous Pearl
Small Obsidian Shard
Small Pocket Watch
Small Pumpkin
Small Purple Rocket
Small Quiver
Small Radiant Shard
Small Raptor Tooth
Small Red Pouch
Small Red Rocket
Small Round Shield
Small Sack of Coins
Small Sack of Gems
Small Scorpid Claw
Small Scroll
Small Seaforium Charge
Small Shield
Small Shield
Small Shot Pouch
Small Silk Pack
Small Soul Pouch
Small Spider Leg
Small Stone Shard
Small Targe
Small Targe
Small Throwing Knife
Small Tomahawk
Small Venom Sac
Small White Rocket
Small Wooden Hammer
Small Yellow Rocket
Smelling Salts
Smith's Trousers
Smithing Tuyere
Smoked Bear Meat
Smoked Desert Dumplings
Smoked Redgill
Smoked Sagefish
Smoked Sausage
Smokey's Drape
Smokey's Explosive Launcher
Smokey's Fireshooter
Smokey's Special Compound
Smoking Satchel
Smoky Iron Ingot
Smoky Torch
Smokywood Pastures Extra-Special Gift
Smokywood Pastures Gift Pack
Smokywood Pastures Sampler
Smokywood Pastures Special Gift
Smokywood Satchel
Smokywood Supplies
Smoldering Coal
Smoldering Embers
Smoldering Wand
Smolderweb Carrier
Smooth Boulder
Smooth Cloak
Smooth Leather Armor
Smooth Leather Belt
Smooth Leather Boots
Smooth Leather Bracers
Smooth Leather Gloves
Smooth Leather Helmet
Smooth Leather Pants
Smooth Leather Shoulderpads
Smooth Pebble
Smooth Raptor Skin
Smooth Stone Chip
Smooth Waistband
Smooth Walking Staff
Smotts' Chest
Smotts' Compass
Smotts' Cutlass
Smotts' Pinky Ring
Smouldering Leggings
Smuggled Goods
Smuggler's Spice Blend
Snake Burst Firework
Snakescale Pauldrons
Snapbrook Armor
Snapjaw Crocolisk Skin
Snapped Spider Limb
Snapshot of Gammerita
Snapvine Watermelon
Snargl's Snout
Snarkshaw Spaulders
Snellig's Snuffbox
Snickerfang Jowl
Sniper Scope
Snow Boots
Snowball
Snowman Kit
Snowmaster 9000
Snowy Robe
Snowy Wolf Pup
Snuff
Snufflenose Command Stick
Snufflenose Owner's Manual
Soaring Pamplona
Sodium Nitrate
Soft Banana Bread
Soft Bushy Tail
Soft Cow Doll
Soft Frenzy Flesh
Soft Fur-lined Shoes
Soft Leather Tunic
Soft Nightsaber Pelt
Soft Patch of Fur
Soft Saber Sack
Soft Willow Cape
Soft Wool Belt
Soft Wool Boots
Soft Wool Vest
Soft-shelled Clam
Soft-shelled Clam Meat
Soft-soled Linen Boots
Soggy Boots
Soldier's Cloak
Soldier's Visor
Solenor's Head
Solid Blasting Powder
Solid Blunderbuss
Solid Copper Club
Solid Crystal Leg Shaft
Solid Dynamite
Solid Grinding Stone
Solid Iron Maul
Solid Metal Club
Solid Sharpening Stone
Solid Shot
Solid Stone
Solid Weightstone
Solidified Mana Shard
Solliden's Trousers
Solomon's Comfortable Hat
Solomon's Plea to Bolvar
Solomon's Plea to Darkshire
Solomon's Plea to Farholde
Solomon's Plea to Westfall
Solstice Robe
Somatic Intensifier
Some Rune
Sonya Darkhallow's Gold Coin
Sootfur's Pelt
Soothing Spices
Soothing Turtle Bisque
Sooty Obsidian Core
Sooty Parchment
Soran'ruk Fragment
Sorcerer Sphere
Sorcerer's Belt
Sorcerer's Bindings
Sorcerer's Boots
Sorcerer's Crown
Sorcerer's Gloves
Sorcerer's Leggings
Sorcerer's Mantle
Sorcerer's Robes
Sorrowsong Gloves
Soul Ashes of the Banished
Soul Crystal Relic
Soul Dust
Soul Gem
Soul Gem
Soul of Des'Altek
Soul of Devouring
Soul of Enthralling
Soul of Greed
Soul of Mischief
Soul of the Sea
Soul of the Void
Soul Pouch
Soul Shard
Soul Stained Pike
Soul Vessel
Soulbound Keepsake
Soulbound Keepsake
Souldarite
Soulforge Belt
Soulforge Boots
Soulforge Bracers
Soulforge Breastplate
Soulforge Gauntlets
Soulforge Helm
Soulforge Legplates
Soulforge Spaulders
Soulsplatter Mace
Soulstaff
Soulstone
Soulwoven Epaulets
Southern Watch Gnoll Report
Southern Watch Leggings
Southsea Head Bucket
Southsea Mojo Boots
Southsea Pirate Hat
Southsea Treasure
Southshore Stout
Souvenir Ogre Tooth
Souvenir Sea Shell
Sower's Cloak
Spare Part
Spare Reaper Parts
Spark of the People's Militia
Sparklematic-Wrapped Box
Sparkly Necklace
Sparkmetal Coif
Spaulders of Heroism
Speargrass Cuttings
Special Chicken Feed
Speck of Dream Dust
Speckled Shell Fragment
Speckled Tastyfish
Specklefin Feast
Spectral Bear Cub
Spectral Bear Tabard
Spectral Comb
Spectral Iron Ore
Spectral Magister's Commission
Spectral Spirits
Speedy Racer Goggles
Spell Notes: Advanced Warding
Spell Notes: Arcane Barrage
Spell Notes: Arcane Blast
Spell Notes: Arcane Surge
Spell Notes: Balefire Bolt
Spell Notes: BIVOLG NIMB
Spell Notes: Brain Freeze
Spell Notes: Burnout
Spell Notes: CALE ENCI
Spell Notes: Deep Freeze
Spell Notes: Enlightenment
Spell Notes: Fingers of Frost
Spell Notes: Frozen Orb
Spell Notes: Ice Lance
Spell Notes: Icy Veins
Spell Notes: ILMEGAI SARRBES
Spell Notes: Living Bomb
Spell Notes: Living Flame
Spell Notes: Mass Regeneration
Spell Notes: MILEGIN VALF
Spell Notes: Missile Barrage
Spell Notes: Molten Armor
Spell Notes: Overheat
Spell Notes: Regeneration
Spell Notes: Rewind Time
Spell Notes: RING SEFF OSTROF
Spell Notes: Temporal Anomaly
Spell Notes: TENGI RONEERA
Spell Notes: TERWEM DINI
Spellbinder Belt
Spellbinder Boots
Spellbinder Bracers
Spellbinder Cloak
Spellbinder Gloves
Spellbinder Orb
Spellblasting Potion
Spellcrafter Wand
Spellpower Goggles Xtreme
Spellpower Goggles Xtreme Plus
Spells of Shadow
Spellstone
Spent Voidcore
Spiced Beef Jerky
Spiced Chili Crab
Spiced Wolf Meat
Spicy Beefstick
Spicy Smoothie
Spider Belt
Spider Ichor
Spider Palp
Spider Sausage
Spider Silk Slippers
Spider Web Robe
Spider's Silk
Spidersilk Boots
Spidersilk Pouch
Spidersilk Sack
Spiked Collar
Spiked Collar
Spiked Dagger
Spiked Wooden Plank
Spined Bat Wing
Spinefin Halibut
Spinning Wheel
Spire of Astral Awakening
Spire Spider Egg
Spirit Cloak
Spirit Hunter Headdress
Spirit of Retribution
Spirit of Silverpine Charts
Spirit of Silverpine Log
Spirit of the Faerie Dragon
Spirit of Zanza
Spirit Relic
Spirit-buckle Belt
Spiritcaller Boots
Spiritcaller Gloves
Spiritcaller Kilt
Spiritcaller Mantle
Spitfire Bracers
Spitfire Breastplate
Spitfire Gauntlets
Spittle
Splinter of Atiesh
Splinter of Crystallized Light
Splinter of Nordrassil
Splinter of Nordrassil
Splintered Board
Splintered Log
Splintered Tusk
Splintering Battle Axe
Split Bone Necklace
Spongy Morel
Spool of Light Chartreuse Silk Thread
Spore-covered Tunic
Spotted Hyena Pelt
Spotted Sunfish
Spotted Yellowtail
Spraggle's Canteen
Spraggle's Canteen
Spring Circlet
Spring/Summer Afternoon
Spring/Summer Evening
Spring/Summer Morning
Spring/Summer Night
Sprite Darter Egg
Spritekin Cloak
Sprouted Frond
Spy's Report
Squashed Rabbit Carcass
Squealer's Belt
Squire Cuthbert's Blade
Squire Rowan's Copper Coin
Squire's Boots
Squire's Pants
Squire's Pants
Squire's Seal of the Dawn
Squire's Seal of the Dawn
Squire's Seal of the Dawn
Squire's Shirt
Squire's Shirt
Squirrel Nut
Squirrel Token
Squirrel Token
Squishy Basilisk Eye
Stable Boots
Stable Ectoplasm
Stack of Cards
Staff Head of Atiesh
Staff of Archmage Selwyn
Staff of Archmage Selwyn
Staff of Brutal Cunning
Staff of Command
Staff of Dar'Orahil
Staff of Lore
Staff of Noh'Orahil
Staff of Ohk'zi
Staff of Prehistoria
Staff of Protection
Staff of Revelations
Staff of Soran'ruk
Staff of the Deeproar
Staff of the Mountain
Staff of the Purifier
Stag Lord's Bauble
Stag Meat
Staghide Drape
Stained Ritual Dagger
Stalker Claws
Stalker's Leather Belt
Stalker's Leather Gloves
Stalker's Mail Belt
Stalker's Mail Boots
Stalker's Mail Bracers
Stalker's Mail Gauntlets
Stalker's Mail Sabatons
Stalker's Mail Shoulders
Stalking Pants
Stalwart Helm
Stamped Trousers
Standard Claymore
Standard Issue Flare Gun
Standard Issue Shield
Standard Scope
Star Belt
Star Lotus
Star of Xil'yeh
Star Ruby
Star Wood
Star-Touched Dragonegg
Starbreeze Village Relic
Stargazer Cloak
Starshell
Starsilver Ore
Stave of Equinex
Steadfast Cinch
Steadfast Libram
Steady Bastard Sword
Stealthman 52
Steam Tonk Controller
Steamed Mandu
Steaming Stag Steak
Steamsaw
Steamwheedle Fizzy Spirits
Steamwheedle Grips
Steel Arrowhead
Steel Bar
Steel Breastplate
Steel Lockbox
Steel Plate Helm
Steel Spear
Steel Weapon Chain
Steelcap Shield
Steelgrill's Tools
Steelscale Crushfish
Steelsmith Greaves
Steelsnap's Rib
Stemleaf Bracers
Sterling Chain Armor
Sterling Chain Belt
Sterling Chain Boots
Sterling Chain Bracers
Sterling Chain Cloak
Sterling Chain Gloves
Sterling Chain Pants
Sterling Chain Shoulderpads
Sterling Silver Boots
Sterling Silver Breastplate
Sterling Silver Gauntlet
Sterling Silver Leggings
Sterling Silver Shoulders
Sticky Ichor
Sticky Spider Webbing
Stiff Recurve Bow
Stiletto
Stillwind String
Stinging Mace
Stinglasher's Glands
Stingshot Wand
Stink Bomb Cleaner
Stitches' Femur
Stock Shortsword
Stolen Blasting Powder
Stolen Book
Stolen Enchanting Supplies
Stolen Explosives
Stolen Feed
Stolen Freewind Supplies
Stolen Funds
Stolen Ore
Stolen Shen'dar Supplies
Stolen Shipment
Stolen Silver
Stolen Supplies
Stolen Tool
Stolen Treats
Stolen Wastewander Cowl
Stolen Weapon
Stoley's Bottle
Stoley's Shipment
Stomping Boots
Stonard Stompers
Stone Arrowhead
Stone Buckler
Stone Circle
Stone Club
Stone Gnoll Hammer
Stone Guard's Herald
Stone Guard's Herald
Stone Heart of the Watcher
Stone Key
Stone of Backus
Stone of Brownell
Stone of Goodman
Stone of Kurtz
Stone of Lapidis
Stone of Pierce
Stone of Relu
Stone of the Tides
Stone Scarab
Stone Tomahawk
Stone War Axe
Stoneanvil's Rifle
Stonecloth Branch
Stonelash Flayer Stinger
Stonelash Pincer Stinger
Stonelash Scorpid Stinger
Stonescale Eel
Stonescale Oil
Stoneshaper's Notes
Stoneskin Totem Scroll
Stonesplinter Blade
Stonesplinter Rags
Stonetalon Sap
Stonetalon Supply Bundle
Stonetalon Supply Satchel
Stonewalker's Slippers
Stonewood Hammer
Stonewrought Design
Storehouse Key
Storm Crystal
Storm Gauntlets
Stormbull Well Water
Stormcaller's Diadem
Stormcaller's Footguards
Stormcaller's Hauberk
Stormcaller's Leggings
Stormcaller's Pauldrons
Stormcarver
Stormcloth Boots
Stormcloth Gloves
Stormcloth Headband
Stormcloth Pants
Stormcloth Shoulders
Stormcloth Vest
Stormcrow Egg
Stormfire Gauntlets
Stormheart's Still-beating Heart
Stormpike Assault Orders
Stormpike Banner
Stormpike Battle Charger
Stormpike Battle Plans
Stormpike Battle Standard
Stormpike Battle Tabard
Stormpike Cloth Girdle
Stormpike Commander's Flesh
Stormpike Insignia Rank 1
Stormpike Insignia Rank 2
Stormpike Insignia Rank 3
Stormpike Insignia Rank 4
Stormpike Insignia Rank 5
Stormpike Insignia Rank 6
Stormpike Leather Girdle
Stormpike Lieutenant's Flesh
Stormpike Mail Girdle
Stormpike Plate Girdle
Stormpike Sage's Cloak
Stormpike Sage's Pendant
Stormpike Soldier's Blood
Stormpike Soldier's Cloak
Stormpike Soldier's Flesh
Stormpike Soldier's Pendant
Stormpike Training Collar
Stormpike's Request
Stormrage's Talisman of Seething
Stormrager
Stormrider's Leather Armor
Stormrider's Leather Belt
Stormrider's Leather Boots
Stormrider's Leather Gloves
Stormrider's Leather Helm
Stormrider's Leather Hood
Stormrider's Leather Kilt
Stormrider's Leather Pants
Stormrider's Leather Tunic
Stormseeker's Girdle
Stormshroud Armor
Stormshroud Gloves
Stormshroud Pants
Stormshroud Shoulders
Stormstout
Stormstrike Hammer
Stormwind Armor Marker
Stormwind Brie
Stormwind Chain Gloves
Stormwind Deputy Kit
Stormwind Deputy Kit
Stormwind Gift Collection
Stormwind Guard Leggings
Stormwind Guard's Card
Stormwind Intelligence Seal
Stormwind Library Card
Stormwind Medallion
Stormwind Nougat
Stormwind Pledge Collection
Stormy Galestrider
Stout War Staff
Stoutmantle's Response to Solomon
Strange Copper Boots
Strange Dust
Strange Note
Strange Smelling Powder
Strange Water Globe
Strangely Glyphed Legplates
Strangely Marked Box
Stranglekelp
Stranglethorn Seed
Stranglevine
Strapped Armor
Strapped Belt
Strapped Boots
Strapped Bracers
Strapped Cloak
Strapped Gloves
Strapped Pants
Strapped Shoulderpads
Stratholme Courier's Pouch
Stratholme Holy Water
Stratholme Shadow Jar
Strength of Mugamba
Strength of Mugamba
Strength of Mugamba
Strength of the Treant
Strength of Will
Stretched Leather Trousers
Strider Meat
Strider Stew
Strigid Owl Feather
Striker's Diadem
Striker's Footguards
Striker's Hauberk
Striker's Leggings
Striker's Pauldrons
Striking Hatchet
Stringy Vulture Meat
Stringy Wolf Meat
Striped Yellowtail
Stromgarde Badge
Stromgarde Bracers
Stromgarde Cavalry Leggings
Stromgarde Cuffs
Stromgarde Librarian Leggings
Stromgarde Operative Pants
Strong Anti-Venom
Strong Fishing Pole
Strong Flux
Strong Harpy Feather
Strong Iron Lockbox
Stronghold Gauntlets
Stronghorn Girdle
Stuckbutton Goggles
Studded Belt
Studded Blackjack
Studded Boots
Studded Bracers
Studded Doublet
Studded Gloves
Studded Hat
Studded Leather Harness
Studded Pants
Studded Ring Shield
Student Fodder
Studies in Spirit Speaking
Stuffed Pumpkin
Sturdy Cloth Trousers
Sturdy Dragonmaw Shinbone
Sturdy Female Dwarf Mask
Sturdy Female Gnome Mask
Sturdy Female Human Mask
Sturdy Female Night Elf Mask
Sturdy Female Orc Mask
Sturdy Female Tauren Mask
Sturdy Female Troll Mask
Sturdy Female Undead Mask
Sturdy Junkbox
Sturdy Leather Bracers
Sturdy Locked Chest
Sturdy Lumber
Sturdy Lunchbox
Sturdy Male Dwarf Mask
Sturdy Male Gnome Mask
Sturdy Male Human Mask
Sturdy Male Night Elf Mask
Sturdy Male Orc Mask
Sturdy Male Tauren Mask
Sturdy Male Troll Mask
Sturdy Male Undead Mask
Sturdy Recurve
Sturdy Tree Branch
Styleen's Impeding Scarab
Styleen's Sour Suckerpop
Stylish Black Shirt
Stylish Blue Shirt
Stylish Green Shirt
Stylish Red Shirt
Subdued Dragon's Fang
Substandard Belt Chain
Succubus Summoning Scroll
Succulent Pork Ribs
Sulfuras, Hand of Ragnaros
Sulfuric Acid
Sulfuron Hammer
Sulfuron Ingot
Sulfurous Icon
Sully Balloo's Letter
Summer Gift Package
Summit Drape
Summit Guardian Polearm
Summoner's Salt
Sun-beaten Cloak
Sun-Bleached Bone
Sunburn Spaulders
Sunderbark Vigil
Sundried Driftwood
Sungrass
Sunhammer's Rifle
Sunny Tea
Sunprism Pendant
Sunrise Omelette
Sunscale Feather
Sunscorched Shell
Super Reaper 6000 Blueprints
Super Snapper FX
Super Snuff
Super Sticky Tar
Supercharged Chronoboon Displacer
Superior Discolored Healing Potion
Superior Frenzy Potion
Superior Healing Draught
Superior Healing Potion
Superior Healing Potion
Superior Mana Draught
Superior Mana Potion
Superior Mana Potion
Superior Mender's Potion
Superior Poultice
Superior Spellblasting Potion
Supple Scorpid Belt
Supple Scorpid Boots
Supple Scorpid Bracers
Supple Scorpid Helm
Supple Scorpid Leggings
Supple Scorpid Sabatons
Supple Scorpid Shoulders
Supple Scorpid Vest
Supplies for Sven
Supply Bag
Supply Bag
Supply Bag
Supply Bundle
Supply Crate
Supply Shipment
Supply Shipment
Supply Shipment
Supply Shipment
Supply Shipment
Supply Shipment
Supply Shipment
Supply Shipment
Supply Shipment
Supply Shipment
Supply Shipment
Supply Shipment
Supply Shipment
Supply Shipment: Copper Bars
Surena's Choker
Surfer Shoes
Surgical Spidersilk
Surgical Tourniquet
Surplus Crops
Surveyor's Tunic
Survival Supplies
Survivor Journal
Survivor's Amulet
Survivor's Torch
Suspicious Collection Equipment
Suspicious Industrial Supplies
Suspicious Neutralizing Compound
Suspicious Spare Part
Suspicious Supplies
Sutara's Lasso
Swamp Echo
Swamp Ring
Swampland Trousers
Swampspine Crusher
Swarming Idol
Swarmtender's Cord
Swarmtender's Footpads
Swarmtender's Gloves
Swashbuckler Sash
Sweat-Stained Shirt
Sweet Nectar
Sweet Surprise
Sweetberry
Sweetpaw Jam
Swift Blue Raptor
Swift Boots
Swift Brown Ram
Swift Brown Steed
Swift Empyrean Galestrider
Swift Flight Bracers
Swift Gray Ram
Swift Green Mechanostrider
Swift Olive Raptor
Swift Orange Raptor
Swift Palomino
Swift Razzashi Raptor
Swift Regal Galestrider
Swift Stormy Galestrider
Swift Umber Galestrider
Swift White Mechanostrider
Swift White Ram
Swift White Steed
Swift Yellow Mechanostrider
Swift Zulian Tiger
Swiftfeather Arrow
Swiftfeather Token
Swiftness of Zanza
Swiftness Potion
Swiftness Potion
Swiftness Potion
Swiftrunner Cape
Swiftstrike Shot
Swiftstrike Steak
Swiftthistle
Swim Speed Potion
Swineherd's Staff
Swollen Venom Sac
Swoop Gizzard
Sword of Hammerfall
Swordfeather Cloak
Sylvan Cloak
Sylvan Crown
Sylvan Shortbow
Sylvan Shoulders
Sylvan Vest
Sylvanas Windrunner's Gold Coin
Symbol of Divinity
Symbol of Faith
Symbol of Kings
Symbol of Life
Symbol of Lost Honor
Symbol of Ragnaros
Symbol of the First Owl
Symbol of the Second Owl
Symbol of the Third Owl
Syncretist's Sigil
Syndicate Emblem
Syndicate Man Tracker (MURP)
Syndicate Missive
Syndicate Uniform
Syzygic Icon
Tabar
Tabard of Mastery
Tabard of Stormwind
Tabard of the Argent Dawn
Tabard Project (Aidan)
Tabetha's Instructions
Tabitha's Cuffs
Tablet of Agitating Totem
Tablet of Agitating Totem II
Tablet of Agitating Totem III
Tablet of Agitating Totem IV
Tablet of Astral Recall
Tablet of Beth'Amara
Tablet of Call Spirit
Tablet of Call Spirit II
Tablet of Chain Heal
Tablet of Chain Heal II
Tablet of Chain Heal III
Tablet of Chain Lightning
Tablet of Chain Lightning II
Tablet of Chain Lightning III
Tablet of Chain Lightning IV
Tablet of Creation
Tablet of Cure Disease
Tablet of Disease Cleansing Totem
Tablet of Earth Shock
Tablet of Earth Shock II
Tablet of Earth Shock III
Tablet of Earth Shock IV
Tablet of Earth Shock V
Tablet of Earth Shock VI
Tablet of Earth Shock VII
Tablet of Earthbind Totem
Tablet of Ensnaring Totem
Tablet of Ensnaring Totem II
Tablet of Ethereal Form
Tablet of Ethereal Form II
Tablet of Far Sight
Tablet of Fire Nova Totem
Tablet of Fire Nova Totem II
Tablet of Fire Nova Totem III
Tablet of Fire Nova Totem IV
Tablet of Fire Nova Totem V
Tablet of Fire Resistance
Tablet of Fire Resistance Totem
Tablet of Fire Resistance Totem II
Tablet of Fire Resistance Totem III
Tablet of Flame Shock
Tablet of Flame Shock II
Tablet of Flame Shock III
Tablet of Flame Shock IV
Tablet of Flame Shock V
Tablet of Flame Shock VI
Tablet of Flametongue Totem
Tablet of Flametongue Totem II
Tablet of Flametongue Totem III
Tablet of Flametongue Weapon
Tablet of Flametongue Weapon II
Tablet of Flametongue Weapon III
Tablet of Flametongue Weapon IV
Tablet of Frost Resistance Totem
Tablet of Frost Resistance Totem II
Tablet of Frost Resistance Totem III
Tablet of Frost Shock
Tablet of Frost Shock II
Tablet of Frost Shock III
Tablet of Frost Shock IV
Tablet of Frostbrand Weapon
Tablet of Frostbrand Weapon II
Tablet of Frostbrand Weapon III
Tablet of Ghost Wolf
Tablet of Ghost Wolf II
Tablet of Grace of Air Totem
Tablet of Grace of Air Totem II
Tablet of Grace of Air Totem III
Tablet of Grounding Totem
Tablet of Group Astral Recall
Tablet of Healing Stream Totem II
Tablet of Healing Stream Totem III
Tablet of Healing Stream Totem IV
Tablet of Healing Stream Totem V
Tablet of Healing Totem
Tablet of Healing Totem II
Tablet of Healing Totem III
Tablet of Healing Totem IV
Tablet of Healing Totem V
Tablet of Healing Wave II
Tablet of Healing Wave III
Tablet of Healing Wave IV
Tablet of Healing Wave IX
Tablet of Healing Wave V
Tablet of Healing Wave VI
Tablet of Healing Wave VII
Tablet of Healing Wave VIII
Tablet of Healing Wave X
Tablet of Invisibility Totem
Tablet of Jin'yael
Tablet of Kurniya
Tablet of Lightning Bolt II
Tablet of Lightning Bolt III
Tablet of Lightning Bolt IV
Tablet of Lightning Bolt V
Tablet of Lightning Bolt VI
Tablet of Lightning Bolt VII
Tablet of Lightning Bolt VIII
Tablet of Lightning Shield
Tablet of Lightning Shield II
Tablet of Lightning Shield III
Tablet of Lightning Shield IV
Tablet of Lightning Shield V
Tablet of Lightning Shield VI
Tablet of Lightning Shield VII
Tablet of Lightning Shock
Tablet of Lightning Shock II
Tablet of Lightning Shock III
Tablet of Lightning Storm
Tablet of Lightning Storm II
Tablet of Lightning Storm III
Tablet of Magma Totem
Tablet of Magma Totem II
Tablet of Magma Totem III
Tablet of Magma Totem IV
Tablet of Mana Font Totem
Tablet of Mana Font Totem II
Tablet of Mana Font Totem III
Tablet of Mana Font Totem IV
Tablet of Mana Totem
Tablet of Manipulation
Tablet of Markri
Tablet of Molten Blast
Tablet of Molten Blast II
Tablet of Molten Blast III
Tablet of Molten Blast IV
Tablet of Molten Blast V
Tablet of Molten Blast VI
Tablet of Molten Blast VII
Tablet of Nature Resistance
Tablet of Nature Resistance Totem
Tablet of Nature Resistance Totem II
Tablet of Nature Resistance Totem III
Tablet of Nullify Disease
Tablet of Nullify Disease II
Tablet of Nullify Poison
Tablet of Nullify Poison II
Tablet of Poison Cleansing Totem
Tablet of Power
Tablet of Purge
Tablet of Purge II
Tablet of Rebirth
Tablet of Restoration II
Tablet of Restoration III
Tablet of Restoration IV
Tablet of Restoration V
Tablet of Restoration VI
Tablet of Rockbiter Weapon
Tablet of Rockbiter Weapon II
Tablet of Rockbiter Weapon III
Tablet of Rockbiter Weapon IV
Tablet of Rockbiter Weapon V
Tablet of Ryun'eh
Tablet of Sael'hai
Tablet of Searing Totem II
Tablet of Searing Totem III
Tablet of Searing Totem IV
Tablet of Searing Totem V
Tablet of Searing Totem VI
Tablet of Sentry Totem
Tablet of Sentry Totem
Tablet of Serpent Totem
Tablet of Serpent Totem II
Tablet of Serpent Totem III
Tablet of Serpent Totem IV
Tablet of Serpent Totem V
Tablet of Shock
Tablet of Shock II
Tablet of Shock III
Tablet of Shock IV
Tablet of Shock V
Tablet of Spirit Armor II
Tablet of Spirit Armor III
Tablet of Stoneclaw Totem
Tablet of Stoneclaw Totem II
Tablet of Stoneclaw Totem III
Tablet of Stoneclaw Totem IV
Tablet of Stoneclaw Totem V
Tablet of Stoneclaw Totem VI
Tablet of Stoneskin Totem II
Tablet of Stoneskin Totem III
Tablet of Stoneskin Totem IV
Tablet of Stoneskin Totem V
Tablet of Stoneskin Totem VI
Tablet of Strength of Earth Totem
Tablet of Strength of Earth Totem II
Tablet of Strength of Earth Totem III
Tablet of Strength of Earth Totem IV
Tablet of Strength of Earth Totem V
Tablet of Thunderbolt
Tablet of Thunderclap
Tablet of Thunderclap II
Tablet of Undying Strength
Tablet of Undying Strength II
Tablet of Unyielding Will
Tablet of Unyielding Will II
Tablet of Unyielding Will III
Tablet of Verga
Tablet of Water Breathing
Tablet of Water Walking
Tablet of Will
Tablet of Windfury Totem
Tablet of Windfury Totem II
Tablet of Windfury Totem III
Tablet of Windfury Weapon
Tablet of Windfury Weapon II
Tablet of Windfury Weapon III
Tablet Shard
Tablet Transcript
Tactical Assignment
Tactical Task Briefing I
Tactical Task Briefing II
Tactical Task Briefing III
Tactical Task Briefing III
Tactical Task Briefing IV
Tactical Task Briefing IX
Tactical Task Briefing V
Tactical Task Briefing VI
Tactical Task Briefing VII
Tactical Task Briefing VIII
Tactical Task Briefing X
Taelan's Hammer
Taillasher Egg
Tailoring Certification
Tailoring Sign
Tainted Boar Meat
Tainted Heart
Tainted Keg
Tainted Letter
Tainted Memorandum
Tainted Parchment
Tainted Scroll
Tainted Soul Shard
Tainted Tablet
Tainted Vitriol
Tale of I'lalai in Zandali
Talisman of Arathor
Talisman of Arathor
Talisman of Arathor
Talisman of Arathor
Talisman of Ascendance
Talisman of Binding Fragment
Talisman of Binding Shard
Talisman of Corruption
Talisman of Ephemeral Power
Talisman of Kazdor
Talisman of the Naga Lord
Tallonkai's Jewel
Tallstrider Call
Talon of Tethis
Talons of Wrath
Talonstrike
Talvash's Phial of Scrying
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Taming Rod
Tangy Clam Meat
Tanned Leather Belt
Tanned Leather Boots
Tanned Leather Bracers
Tanned Leather Gloves
Tanned Leather Jerkin
Tanned Leather Pants
Tanning Rack
Tapered Greatsword
Tapered Pants
Tapped Dowsing Widget
Taragaman the Hungerer's Heart
Taretha's Necklace
Targ's Head
Targe Shield
Target Dummy
Tarnished Bastard Sword
Tarnished Chain Belt
Tarnished Chain Boots
Tarnished Chain Bracers
Tarnished Chain Gloves
Tarnished Chain Leggings
Tarnished Chain Vest
Tarnished Highfeather Bangle
Tarnished Horn
Tarnished Silver Necklace
Tarnished Undermine Real
Tasty Lion Steak
Tasty Raptor Bites
Tasty Summer Treat
Tattered Cloth Belt
Tattered Cloth Boots
Tattered Cloth Bracers
Tattered Cloth Gloves
Tattered Cloth Pants
Tattered Cloth Vest
Tattered Hakkari Cape
Tattered Journal
Tattered Manuscript
Tattered Note
Tattered Note
Tattered Note
Tattered Parchment
Tattered Sandals
Tattered Spellbook
Tattered Ursera Feather
Taurajo Headband
Tauren Hoof
Taut Compound Bow
Tazan's Key
Tazan's Logbook
Tazan's Satchel
Tazzik's Sweaty Shirt
Tea with Sugar
Teacher's Sash
Teal Kodo
Tear of Grief
Tear of Mennar
Tear of the Moons
Tear of Theradras
Tear of Theradras
Tear of Theradras
Tear of Tilloa
Tear Stained Handkerchief
Tears of the Hederine
Techbot CPU Shell
Techbot's Memory Core
Tel'Abim Banana
Teldrassil Bird Meat
Teldrassil Treasure Map
Telescopic Lens
Tempered Bracers
Tempest Icon
Temporal Displacer
Tender Crab Meat
Tender Crocolisk Meat
Tender Nightsaber Haunch
Tender Strider Meat
Tender Wolf Meat
Tender Wolf Steak
Tender Wolf Steak
Tenebrous Epiphany
Tenets of the Silver Hand
Tenn's Road-Worn Flute
Ternary Mantle
Teronis' Journal
Tessa's Tonic
Thaddius' Lightning Bolts
Thaelemaches' Talisman
Thandros' Field Report
Thane's Hammer
Tharg's Disk
Tharg's Shoelace
Tharil'zun's Head
Tharnariun's Hope
Thaumaturgy Vessel Lockbox
Thaurissan Family Jewels
Thawpelt Sack
Thazz'ril's Pick
The Agamaggan Scrolls
The All-Seeing Eye of Zuldazar
The Apothecary's Metaphysical Primer
The Arcanist's Cookbook
The Big One
The Black Book
The Book of Ur
The Burrower's Shell
The Coldbringer's Eye
The Collector's Ring
The Collector's Schedule
The Dalaran Digest, Vol. 23
The Deed to Brill
The Deed to Caer Darrow
The Deed to Southshore
The Deed to Tarren Mill
The Embalmer's Heart
The Emerald Dream
The Eye of Az'olgothal
The Eye of Divinity
The Eye of Shadow
The Eye of Zuldazar
The Eye of Zuldazar
The Eye of Zuldazar
The Feast of Winter Veil
The First Tablet of I'lalai
The First Troll Legend
The Forsaken Ally
The Founding of Dalaran
The Fourth Tablet of I'lalai
The Fourth Troll Legend
The Friends We Made Along the Way
The Friz Special
The Frostwolf Artichoke
The General's Response
The Grand Crusader's Command
The Grand Crusader's Command
The Greatest Race of Hunters
The Heart of the Mountain
The Hexxer's Head
The Horde's Hellscream
The Hum Gun
The Immovable Object
The Jewel of the Horizon
The Knight and the Lady
The Legacy Heart
The Lessons of Ta'zo
The Lich's Spellbook
The Light and How to Swing It
The Liminal and the Arcane
The Lobotomizer
The Lost Magic of the Runemasters
The McWeaksauce Classic
The Mystic Studies of Hor'ank
The Nightmare's Corruption
The Pariah's Instructions
The Phylactery of Kel'Thuzad
The Purifier
The Restrained Essence of Sapphiron
The Rock
The Scarlet Key
The Scepter of the Shifting Sands
The Second Tablet of I'lalai
The Second Troll Legend
The Shaft of Tsol
The Shatterer
The Skull of Axtroz
The Skull of Chronalis
The Skull of Scryer
The Skull of Somnus
The Skullcracker
The State of Lakeshire
The Story of Morgan Ladimore
The Story With No Conclusion
The Third Tablet of I'lalai
The Third Troll Legend
The Thunderwood Poker
The Traitor's Heart
The Twin Blades of Azzinoth
The Unstoppable Force
The Velvet Hammer
The Walks of Shaman
The War of the Shifting Sands
Thelsamar Axe
Thendal Apprentice's Boots
Thendal Apprentice's Pants
Thendal Apprentice's Shirt
Thendal Grove Gift Voucher
Thendal Novice's Boots
Thendal Novice's Pants
Thendal Novice's Shirt
Thendal Ranger's Belt
Thendal Ranger's Gloves
Thendal Ranger's Shoes
Thendal Survivalist's Boots
Thendal Survivalist's Pants
Thendal Survivalist's Shirt
Thendal Warrior's Boots
Thendal Warrior's Pants
Thendal Warrior's Shirt
Theradric Crystal Carving
Theramore Advanced Care Package
Theramore Basic Care Package
Theramore Battle Tabard
Theramore Echo
Theramore Gauntlets
Theramore Gauntlets
Theramore Handwraps
Theramore Handwraps
Theramore Medal
Theramore Pauldrons
Theramore Signet
Theramore Signet
Theramore Signet
Theramore Signet
Theramore Standard Care Package
Therazane's Touch
Thermaplugg's Safe Combination
Thermotastic Egg Timer
Thick Armor Kit
Thick Bark Buckler
Thick Bear Fur
Thick Black Claw
Thick Cloak
Thick Cloth Belt
Thick Cloth Bracers
Thick Cloth Gloves
Thick Cloth Pants
Thick Cloth Shoes
Thick Cloth Vest
Thick Furry Mane
Thick Hide
Thick Kodo Hair
Thick Leather
Thick Leather Ammo Pouch
Thick Leather Belt
Thick Leather Boots
Thick Leather Bracers
Thick Leather Gloves
Thick Leather Hat
Thick Leather Pants
Thick Leather Shoulderpads
Thick Leather Tunic
Thick Logs
Thick Murloc Armor
Thick Murloc Scale
Thick Obsidian Breastplate
Thick Ogre's Belt
Thick Scaly Tail
Thick Spider Hair
Thick Spider's Silk
Thick War Axe
Thick Wolfhide
Thick Yeti Fur
Thick Yeti Hide
Thick-shelled Clam
Thicket Hammer
Thicket Raptor Hide
Thicket Raptor Meat
Thieven' Kit
Thieves' Tools
Thin Black Claw
Thin Cloth Armor
Thin Cloth Belt
Thin Cloth Bracers
Thin Cloth Gloves
Thin Cloth Pants
Thin Cloth Shoes
Thin Kodo Leather
Third Mosh'aru Tablet
Third Relic Fragment
Third Sigil Fragment
Thisalee's Whistle
Thistle Tea
Thistlefur Branch
Thistlenettle's Badge
Thistleshrub Dew
Thistlewood Axe
Thistlewood Blade
Thistlewood Bow
Thistlewood Dagger
Thistlewood Maul
Thistlewood Staff
Thomas's Ring
Thomas's Ring
Thorium Armor
Thorium Bar
Thorium Belt
Thorium Boots
Thorium Bracers
Thorium Brotherhood Contract
Thorium Brotherhood Contract
Thorium Cestus
Thorium Greatmace
Thorium Greatsword
Thorium Grenade
Thorium Headed Arrow
Thorium Helm
Thorium Leggings
Thorium Lockbox
Thorium Ore
Thorium Plated Dagger
Thorium Poleaxe
Thorium Rifle
Thorium Shackles
Thorium Shells
Thorium Shield Spike
Thorium Tube
Thorium Widget
Thorn Seed
Thornblade
Thornflinger
Thornling Seed
Thornplated Cord
Thornroot Club
Thornwoven Shield
Thorny Vine
Thra's Friendship Bracelet
Thrall's Gold Coin
Thrash's Trash
Three of Beasts
Three of Dunes
Three of Elementals
Three of Nightmares
Three of Plagues
Three of Portals
Three of Warlords
Three of Wilds
Threshadon Ambergris
Threshadon Claw
Threshadon Fang
Threshadon Tooth
Thresher Eye
Thrice-Damned Effigy
Thrill's Boots, Legs, and Shoulders Set
Thrill's Gloves and Belt Set
Thrill's Helm and Chestpiece Set
Throwing Tomahawk
Thug Boots
Thug Boots
Thug Pants
Thug Pants
Thug Shirt
Thug Shirt
Thuggish Shield
Thule's Head
Thun'grim's Axe
Thun'grim's Dagger
Thun'grim's Instructions
Thun'grim's Mace
Thun'grim's Sword
Thunder Ale
Thunder Applejack
Thunder Bluff Gift Collection
Thunder Bluff Marzipan
Thunder Bluff Pledge Collection
Thunder Lizard Blood
Thunder Lizard Horn
Thunder Lizard Tail
Thunderbrew's Boot Flask
Thunderfury, Blessed Blade of the Windseeker
Thunderhawk Saliva Gland
Thunderhawk Wings
Thunderhorn Cleansing Totem
Thunderhorn Cloak
Thunderhorn's Report
Thundering Charm
Thundering Key
Thunderstomp Stegodon Horn
Thunderstrike
Thundris' Letter
Thurman's Letter
Thurman's Remains
Thurman's Sewing Kit
Ti'ik's Head
Ti'ik's Tattered Trousers
Tiara of the Deep
Tiara of the Oracle
Ticking Present
Tidal Bracers
Tidal Loop
Tidal Totem
Tidebringer's Claw
Tidecrest Blade
Tiger Hide Boots
Tiger Hunter Gloves
Tiger Meat
Tigerseye
Tightly Sealed Trunk
Tigule's Strawberry Ice Cream
Tiller's Vest
Tim's Lost Rib
Timberland Armguards
Timberland Cape
Timberling Seed
Timberling Sprout
Timbermaw Brawlers
Timbermaw Offering of Peace
Timbermaw Prayer Beads
Timbermaw Tunic
Timbermaw War Banner
Timeless Wanderer's Insights
Timolain's Phylactery
Tin Bar
Tin Ore
Tincture of Waking Death
Tinkee's Letter
Tiny Azure Whelpling
Tiny Bronze Key
Tiny Bronze Whelpling
Tiny Copper Key
Tiny Crimson Whelpling
Tiny Emerald Whelpling
Tiny Fang
Tiny Iron Key
Tiny Silver Key
Tirion Fordring's Gold Coin
Tirion's Gift
Tirisfal Pumpkin
Tirisfal Treasure Map
Titan Relic
Titan Relic
Titan Relic
Titan Relic
Titanic Keystone
Titanic Leggings
Toasted Smorc
Toasting Goblet
Tok'kar's Murloc Basher
Tok'kar's Murloc Chopper
Tok'kar's Murloc Shanker
Token of the Wild King
Token of Thievery
Tom's Gift
Tomahawk
Tomb Dust
Tomb Rot
Tomb Weed
Tome of Amplify Magic
Tome of Amplify Magic II
Tome of Amplify Magic III
Tome of Amplify Magic IV
Tome of Arcane Brilliance
Tome of Arcane Domination
Tome of Arcane Explosion
Tome of Arcane Explosion II
Tome of Arcane Explosion III
Tome of Arcane Explosion IV
Tome of Arcane Explosion V
Tome of Arcane Explosion VI
Tome of Arcane Intellect
Tome of Arcane Intellect II
Tome of Arcane Intellect III
Tome of Arcane Intellect IV
Tome of Arcane Intellect V
Tome of Arcane Missiles
Tome of Arcane Missiles II
Tome of Arcane Missiles III
Tome of Arcane Missiles IV
Tome of Arcane Missiles V
Tome of Arcane Missiles VI
Tome of Arcane Missiles VII
Tome of Arcane Missiles VIII
Tome of Blink
Tome of Blink II
Tome of Blizzard
Tome of Blizzard II
Tome of Blizzard III
Tome of Blizzard IV
Tome of Blizzard V
Tome of Blizzard VI
Tome of Chains of Ice
Tome of Chains of Ice II
Tome of Cone of Cold
Tome of Cone of Cold II
Tome of Cone of Cold III
Tome of Cone of Cold IV
Tome of Cone of Cold V
Tome of Conjure Food
Tome of Conjure Food II
Tome of Conjure Food III
Tome of Conjure Food IV
Tome of Conjure Food V
Tome of Conjure Food VI
Tome of Conjure Food VII
Tome of Conjure Mana Gem
Tome of Conjure Mana Gem II
Tome of Conjure Mana Gem III
Tome of Conjure Mana Gem IV
Tome of Conjure Water
Tome of Conjure Water II
Tome of Conjure Water III
Tome of Conjure Water IV
Tome of Conjure Water V
Tome of Conjure Water VI
Tome of Conjure Water VII
Tome of Counterspell
Tome of Dalaran
Tome of Dampen Magic
Tome of Dampen Magic II
Tome of Dampen Magic III
Tome of Dampen Magic IV
Tome of Dampen Magic V
Tome of Detect Magic
Tome of Devouring Shadows
Tome of Divinity
Tome of Divinity
Tome of Enchanted Flare
Tome of Feather Fall
Tome of Fiery Arcana
Tome of Fire Blast
Tome of Fire Blast II
Tome of Fire Blast III
Tome of Fire Blast IV
Tome of Fire Blast V
Tome of Fire Blast VI
Tome of Fire Blast VII
Tome of Fire Ward
Tome of Fire Ward II
Tome of Fire Ward III
Tome of Fire Ward IV
Tome of Fire Ward V
Tome of Fireball
Tome of Fireball II
Tome of Fireball III
Tome of Fireball IV
Tome of Fireball IX
Tome of Fireball V
Tome of Fireball VI
Tome of Fireball VII
Tome of Fireball VIII
Tome of Fireball X
Tome of Fireball XI
Tome of Fireball XII
Tome of Flamestrike
Tome of Flamestrike II
Tome of Flamestrike III
Tome of Flamestrike IV
Tome of Flamestrike V
Tome of Flamestrike VI
Tome of Frost Armor II
Tome of Frost Armor III
Tome of Frost Nova
Tome of Frost Nova II
Tome of Frost Nova III
Tome of Frost Nova IV
Tome of Frost Shield
Tome of Frost Shield II
Tome of Frost Shield III
Tome of Frost Ward
Tome of Frost Ward II
Tome of Frost Ward III
Tome of Frost Ward IV
Tome of Frost Ward V
Tome of Frostbolt
Tome of Frostbolt II
Tome of Frostbolt III
Tome of Frostbolt IV
Tome of Frostbolt IX
Tome of Frostbolt V
Tome of Frostbolt VI
Tome of Frostbolt VII
Tome of Frostbolt VIII
Tome of Frostbolt X
Tome of Frostbolt XI
Tome of Greater Invisibility
Tome of Ice Armor
Tome of Ice Armor II
Tome of Ice Armor III
Tome of Ice Armor IV
Tome of Invisibility
Tome of Justice
Tome of Khadgar's Unlocking
Tome of Khadgar's Unlocking II
Tome of Khadgar's Unlocking III
Tome of Khadgar's Unlocking IV
Tome of Lesser Invisibility
Tome of Mal'cin Vorail
Tome of Mana Shield
Tome of Mana Shield II
Tome of Mana Shield III
Tome of Mana Shield IV
Tome of Mana Shield V
Tome of Mana Shield VI
Tome of Nobility
Tome of Polymorph: Cow
Tome of Polymorph: Pig
Tome of Polymorph: Sheep
Tome of Polymorph: Turtle
Tome of Remove Curse
Tome of Remove Lesser Curse
Tome of Righteousness
Tome of Sacrifice
Tome of Scorch
Tome of Scorch II
Tome of Scorch III
Tome of Scorch IV
Tome of Scorch V
Tome of Scorch VI
Tome of Scorch VII
Tome of Shadow Force
Tome of Sleep
Tome of Sleep II
Tome of Sleep III
Tome of Sleep IV
Tome of Slow
Tome of Slow II
Tome of the Cabal
Tome of the Ice Lord
Tome of Tranquilizing Shot
Tome of Tremayne Family Blacksmithing Techniques
Tome of Twilight
Tome of Valor
Tome of Water Elemental
Tome of Water Elemental II
Tomes of Alterac
Toolbox Key
Tooled Leather Armor
Tooled Leather Belt
Tooled Leather Boots
Tooled Leather Bracers
Tooled Leather Crown
Tooled Leather Epaulets
Tooled Leather Gauntlets
Tooled Leather Pants
Tooth of Morphaz
Top Half of Advanced Armorsmithing: Volume I
Top Half of Advanced Armorsmithing: Volume II
Top Half of Advanced Armorsmithing: Volume III
Top of Gelkak's Key
Top Piece of Lord Valthalak's Amulet
Top-Left Map Piece
Top-Left Map Piece
Top-Left Map Piece
Top-Left Map Piece
Top-Left Map Piece
Top-Right Map Piece
Top-Right Map Piece
Top-Right Map Piece
Top-Right Map Piece
Top-Right Map Piece
Tor'gan's Orb
Torbernite
Torch
Torch of Eternal Flame
Torch of Flame
Torch of Holy Flame
Torch of Light
Torch of Retribution
Torch of the Dormant Flame
Torch of the Eternal Flame
Torchlight Wand
Tork Wrench
Torment Vine
Torn Bear Pelt
Torn Fin Eye
Torn Furry Ear
Torn Insect Wing
Torn Letter
Torn Murloc Fin
Torn Mystical Scroll
Torn Note
Torn Page
Torn Recipe Page
Torn Scroll Fragment
Torn Spell Notes
Torn Spell Notes
Torn Spell Notes
Torn Spell Notes
Tortured Soul
Tortured Soul
Torwa's Pouch
Totem of Ancestral Protection
Totem of Charged Flames
Totem of Flowing Water
Totem of Hawkwind
Totem of Infliction
Totem of Life
Totem of the Storm
Totem of the Storm
Totem of Thunder
Totem of Urgency
Totem of Ursoc
Totem of Ursol
Totem Tote
Totemic Clan Ring
Totemic Leather Armor
Totemic Leather Belt
Totemic Leather Boots
Totemic Leather Gloves
Totemic Leather Helm
Totemic Leather Hood
Totemic Leather Leggings
Totemic Leather Pants
Totemic Leather Tunic
Touch of Frost
Tough Cloak
Tough Condor Meat
Tough Guy's Eyepatch
Tough Hunk of Bread
Tough Jerky
Tough Leather Armor
Tough Leather Belt
Tough Leather Boots
Tough Leather Bracers
Tough Leather Gloves
Tough Leather Pants
Tough Leather Shoulderpads
Tough Scorpid Boots
Tough Scorpid Bracers
Tough Scorpid Breastplate
Tough Scorpid Gloves
Tough Scorpid Helm
Tough Scorpid Leggings
Tough Scorpid Shoulders
Tough Wolf Meat
Toughened Boar Hide
Toughened Leather Armor
Toughened Leather Gloves
Tourmaline Phial
Tower Boots
Tower Shield
Town Meeting Notice
Toxic Essence
Toxic Fogger
Toxic Horror Droplet
Toxin Extractor
Toxin Study
Toy Soldier
Tracker's Pants
Tracker's Signet of Brilliance
Tracker's Signet of Ferocity
Tracker's Signet of Resolve
Tracker's Signet of Vigilance
Tracking Boots
Trader's Ring
Trader's Satchel
Trailblazer Boots
Trainee's Outrider Wolf
Trainee's Sentinel Nightsaber
Traitor's Finger
Tranquil Mechanical Yeti
Tranquil Orb
Tranquil Ring
Tranquil Wristguards
Transformative Cocoon
Translated Letter
Translated Letter from The Embalmer
Translated Tale of I'lalai
Translated Tale of I'lalai
Transmog UI Chest Item
Transmog UI Feet Item
Transmog UI Hand Item
Transmog UI Legs Item
Transmog UI Trim Head Item
Trapclaw's Pincer
Trapped Game
Trapper's Boots
Trapper's Leather Armor
Trapper's Leather Belt
Trapper's Leather Boots
Trapper's Leather Gloves
Trapper's Leather Helm
Trapper's Leather Hood
Trapper's Leather Legguards
Trapper's Leather Pants
Trapper's Leather Tunic
Trapper's Pants
Trapper's Pants
Trapper's Shirt
Trapper's Shirt
Trapper's Workbench
Traveled Gloves
Traveler's Backpack
Traveler's Shawl
Traveler's Symbols
Traveler's Wraps
Treant Muisek
Treant Muisek Vessel
Treasure Trowel 3000
Treat Bag
Treat for Snufflesnout
Treated Ancient Blade
Treated Ancient Blade
Treaty of Understanding
Tree Frog Box
Tree Sprouting Kit
Treetop Leggings
Trelane's Ember Agate
Trelane's Orb
Trelane's Phylactery
Trelane's Wand of Invocation
Tremayne Family Blacksmithing Techniques
Treshala's Pendant
Trevan's Weapon Notes
Triage Bandage
Triage Tea
Triangulation Samophlange
Tribal Belt
Tribal Boots
Tribal Bracers
Tribal Buckler
Tribal Cloak
Tribal Gloves
Tribal Raptor Feathers
Tribal Warrior's Shield
Triple-Brewed Molten Lager
Trogg Brew
Trogg Club
Trogg Dagger
Trogg Hand Axe
Trogg Slicer
Trogg Stone Tooth
Trogg's Lucky Rock
Troll Charm
Troll Sweat
Troll Temper
Troll Tribal Necklace
Troll's Blood Elixir
Troll's Pendant
Troll-hide Bag
Trollbane Conquests
Trophy Belt
Trophy Raptor Skull
Trophy Swoop Quill
Trousers of the Oracle
Troyas' Stave
Tru-Trigger Frag Bomb
Truefaith Gloves
Truefaith Vestments
Truesilver Bar
Truesilver Breastplate
Truesilver Champion
Truesilver Conduit
Truesilver Gauntlets
Truesilver Ore
Truesilver Rod
Truesilver Shafted Arrow
Truesilver Skeleton Key
Truesilver Transformer
Truesong's Hammer
Truncheon
Truskis' Cheesecake Slice
Trusty Sword
Trusty Wrench
Truthbearer
Truthseeker's Bow
Tuft of Bloody Fur
Tuft of Fox Fur
Tuft of Gnome Hair
Tuft of Gorilla Hair
Tuft of Hair
Tuft of Renalard's Fur
Tumbled Crystal
Tundra Boots
Tunnel Rat Ear
Tunneler's Boots
Turquoise Sash
Turtle Box
Turtle Egg (Albino)
Turtle Egg (Hawksbill)
Turtle Egg (Leatherback)
Turtle Egg (Loggerhead)
Turtle Egg (Olive)
Turtle Meat
Turtle Scale
Turtle Scale Bracers
Turtle Scale Breastplate
Turtle Scale Gloves
Turtle Scale Gloves
Turtle Scale Helm
Turtle Scale Leggings
Tusk Ring
Tusks of the Unbroken
Tuxedo Jacket
Tuxedo Pants
Tuxedo Shirt
Twain Random Sword
Twain Random Sword FOO
Twain's Shoulder
Twice Reordered Package
Twice-Spiced Raptor Slice
Twilight Bangle
Twilight Barrier
Twilight Battle Orders
Twilight Boots, Legs, and Shoulders Set
Twilight Carver
Twilight Charm
Twilight Cultist Cowl
Twilight Cultist Mantle
Twilight Cultist Medallion of Station
Twilight Cultist Ring of Lordship
Twilight Cultist Robe
Twilight Finger Bone
Twilight Gloves and Belt Set
Twilight Helm and Chestpiece Set
Twilight Key
Twilight Lexicon - Chapter 1
Twilight Lexicon - Chapter 2
Twilight Lexicon - Chapter 3
Twilight Mine Light
Twilight Missive
Twilight Missive
Twilight Orb
Twilight Overlord Drape
Twilight Page
Twilight Pendant
Twilight Scouting Report
Twilight Tablet Fragment
Twilight Whisker
Twill Belt
Twill Boots
Twill Bracers
Twill Cloak
Twill Cover
Twill Gloves
Twill Pants
Twill Shoulderpads
Twill Vest
Twin Key
Twin's Pact
Twisted Air Totem
Twisted Earth Totem
Twisted Fire Totem
Twisted Nether Wand
Twisted Water Totem
Twisting Essence Jar
Twitching Antenna
Twitching Spider Carcass
Two of Beasts
Two of Dunes
Two of Elementals
Two of Nightmares
Two of Plagues
Two of Portals
Two of Warlords
Two of Wilds
Two-handed Sword
Tyler's Balanced Bobble
Tyrande's Staff
Tyranis' Pendant
U'cha's Pelt
Uber Diablo Stone
Ukko's Ring of Darkness
Ukor's Burden
Ukor's Lost Pack
Ultimate Necromancy Staff
Ultra-Flash Shadow Reflector
Ultralight Goblin Glider
Ultrasafe Rechargeable Battery
Ultrasafe Transporter: Gadgetzan
Umber Galestrider
Umbral Axe
Umbral Dagger
Umbral Mace
Umbral Ore
Umbral Sword
Umbrinoth's Gold Coin
Umi's Mechanical Yeti
Un'Goro Ash
Un'Goro Etherfruit
Un'Goro Gorilla Pelt
Un'Goro Slime Sample
Un'Goro Soil
Un'Goro Stomper Pelt
Un'Goro Tested Sample
Un'Goro Thunderer Pelt
Unadorned Seal of Ascension
Unappetizing Leftovers
Unbalanced Axe
Unbalanced Fighting Stick
Unbalanced Idol
Unbestowed Friendship Bracelet
Uncle's Heroism
Uncloven Satyr Hoof
Uncommon Herb Seeds
Unconscious Dig Rat
Uncracked Chillwind Horn
Uncracked Scarab Shell
Undamaged Hippogryph Feather
Undamaged Venom Sac
Undead Potatoes
Undeath Engine
Undelivered Parcel
Underbelly Whelp Scale
Undercity Cockroach
Undercity Gift Collection
Undercity Library Card
Undercity Mint
Undercity Pledge Collection
Undercity Reservist's Cap
Undermine Clam Chowder
Undermine Satchel
Undertow Legguards
Underwater Mushroom Cap
Unfilled Blue Waterskin
Unfilled Brown Waterskin
Unfilled Red Waterskin
Unfinished Masterwork Sword
Unfinished Skeleton Key
Unfired Ancient Blade
Unfired Plate Gauntlets
Unforged Rune Covered Breastplate
Unforged Seal of Ascension
Unhatched Green Dragon Egg
Unhatched Jubling Egg
Unhatched Sprite Darter Egg
Unholy Icon
Unidentified Artifact
Unidentified Ore
Uninfected Root Sample
Unknown Reward
Unlit Poor Torch
Unlit Torch
Unloaded Zapper
Unmarred Vision of Voodress
Unpainted Mechanostrider
Unpopped Darkmist Eye
Unprepared Sawtooth Flank
Unrefined Ore Sample
Unruptured Stalker Gland
Unsanctified Grenade
Unsettling Vision
Unsigned Field Duty Papers
Unstable Elemental Core
Unstable Microfilament
Unstable Potion
Unstable Trigger
Unstoppable Boots, Legs, and Shoulders Set
Unstoppable Gloves and Belt Set
Unstoppable Helm and Chestpiece Set
Unstudied Artifact
Unsullied Owl Statuette
Untainted Giblets
Untainted Seed
Untainted Soil
Untapped Dowsing Widget
Untested Basilisk Sample
Untested Hyena Sample
Untested Scorpid Sample
Untranslated Journal
Unusual Flask
Unusual Herb Seeds
Unusual Ooze Vial
Unyielding Battle Signet
Upper Map Fragment
Ur's Treatise on Shadow Magic
Urchin's Pants
Urgent Message
Ursa's Embrace
Ursangous's Paw
Ursine Heirloom
Used Monster Sample
Useless Goop
Uthek's Draenethyst Staff
Uthek's Draenethyst Staff
Uthek's Staff
Uther Lightbringer's Gold Coin
Uther's Tribute
Uthil's Cudgel
Vacant Heart
Vaelan's Gift
Vagabond Leggings
Valanaar Chain Gloves
Valdred's Hands
Valdrus Blackthorne's Gold Coin
Valentine's Day Card
Valentine's Day Stationery
Valiant Shortsword
Valiant's Waistguard
Valley Cosh
Valley of Trials Gift Voucher
Valory Family Crest
Vanquished Tentacle of C'Thun
Vargoth's Copper Coin
Veildust Medicine Bag
Veiled Grips
Vejrek's Head
Vek'lor's Diadem
Vek'nilash's Circlet
Velinde's Journal
Velinde's Key
Velvet of Kala'th's Horn
Vengeance
Venom Bottle
Venom Fern Extract
Venom-dripping Heart
Venomhide Hatchling
Venomous Journeys
Venomous Smoothie
Venomous Totem
Venomshroud Orb
Venomspew Cord
Venomspew Footpads
Venomspew Gloves
Venomtail Antidote
Venomtail Poison Sac
Venoxis's Venom Sac
Venture Co Disguise
Venture Co. Documents
Venture Co. Engineering Plans
Venture Co. Ledger
Venture Co. Letters
Venture Co. Work Order
Verdant Leaves
Verdant Note
Verdant Sigil
Verger Greaves
Verigan's Fist
Verimonde's Last Resort
Vermilion Band
Vermilion Necklace
Vermillion Idol
Verna's Westfall Stew Recipe
Verner's Note
Verog's Head
Versicolor Treat
Vertically Composited Patch Hampler
Very Berry Cream
Vessel of Dragon's Blood
Vessel of Rebirth
Vessel of Tainted Blood
Vessel Ward - Fel Ash Experimentation Notes
Vest of the Den Watcher
Vest of The Five Thunders
Vestments of the Oracle
Veteran Adventurer's Belt
Veteran Adventurer's Boots
Veteran Adventurer's Bracer
Veteran Adventurer's Chestpiece
Veteran Adventurer's Cloak
Veteran Adventurer's Gloves
Veteran Adventurer's Hood
Veteran Adventurer's Legguards
Veteran Adventurer's Loyal Companion
Veteran Adventurer's Rucksack
Veteran Adventurer's Shoulderpads
Veteran Boots
Veteran Bracers
Veteran Cloak
Veteran Girdle
Veteran's Boots
Veteran's Chain Belt
Veteran's Chain Helm
Veteran's Chain Leggings
Veteran's Chain Shirt
Veteran's Gloves
Veteran's Silvered Chain Helm
Veteran's Silvered Chain Leggings
Veteran's Silvered Chain Shirt
Vial of Animal Blood
Vial of Blessed Water
Vial of Crystal Water
Vial of Dire Water
Vial of Earth Song Water
Vial of Hatefury Blood
Vial of Innocent Blood
Vial of Phlogiston
Vial of Purest Water
Vial of Spider Venom
Vibrant Flower
Vibrant Plume
Vibrating Eye
Vicious Hook Talon
Vicious Night Web Spider Venom
Vicious Throwing Stars
Vick's VIP Pass
Videre Elixir
Viewing Room Key
Vigilant Buckler
Vile Familiar Head
Vile Fin Battle Axe
Vile Fin Murloc Skin
Vile Fin Oracle Staff
Vile Fin Scale
Vilebranch Coin
Vilebranch Totem
Vimes's Report
Vindael's Spectral Pickaxe
Vindicator's Belt
Vinehedge Cinch
Viny Gloves
Viny Wrappings
Violet Powder
Violet Robes
Violet Satchel
Violet Scale Armor
Violet Tragan
Vipore's Beacon
Viridian Band
Viridian Dye
Viridian Lashling Bud
Virtuous Belt
Virtuous Bracers
Virtuous Crown
Virtuous Gloves
Virtuous Mantle
Virtuous Robe
Virtuous Sandals
Virtuous Skirt
Virulent Blood of Agamaggan
Viscous Venom
Vision Dust
Vision of Voodress
Vision of Voodress
Vision of Voodress
Visionary Buckler
Vital Orb
Vitreous Focuser
Vodouisant's Vigilant Embrace
Voice Amplification Modulator
Voidwalker Summoning Scroll
Volatile Rum
Volcanic Ash
Volcanic Breastplate
Volcanic Hammer
Volcanic Leggings
Volcanic Shoulders
Voltaic Icon
Volunteer's Lucky Seal
Volunteer's Lucky Seal
Voodoo Band
Voodoo Charm
Voodoo Feathers
Voodoo Mantle
Voodoo Offering
Voodoo-Infused Artifact
Vorrel's Wedding Ring
Vosh'gajin's Snakestone
Vuldren Hide Bracers
Vulgara's Head
Vulture Gizzard
Vulture Talon
Vyral's Signet Ring
Wailing Essence
Walking Stick
Wall Shield
Walton's Second-Favorite Gun
Wand of Biting Cold
Wand of Decay
Wand of Holiday Cheer
Wanderer's Broadsword
Wandering Boots
Wanderlust Boots
Wanted Notice
War Hammer
War Horn Mouthpiece
War Maul
War Paint Legguards
War Paint Shoulder Pads
War Paint Wrap
War Painted Cuffs
War Rider Bracers
War Staff
War Torn Bands
War Torn Cape
War Torn Girdle
War Torn Greaves
War Torn Handgrips
Warbear Harness
Warbear Helm
Warbear Leather
Warbear Woolies
Warchief's Orders
Ward of the Defiler
Ward of the Vale
Wardcleaver
Warden's Enchanting Bag
Warden's Herb Bag
Warden's Leather Belt
Warden's Leather Boots
Warden's Leather Bracers
Warden's Leather Gauntlets
Warden's Leather Gloves
Warden's Leather Shoes
Warden's Leather Shoulders
Warden's Leather Waistguard
Warden's Signet of Brilliance
Warden's Signet of Ferocity
Warden's Signet of Resolve
Warden's Signet of Vigilance
Warder's Belt
Warder's Boots
Warder's Gauntlet
Warder's Gloves
Warder's Pauldrons
Warder's Sabatons
Warder's Waistguard
Warder's Wristguards
Warding Candle
Warforged Chestplate
Warglaive of Azzinoth (Left)
Warglaive of Azzinoth (Right)
Warleader's Belt
Warlock Orb 35
Warlord Goretooth's Command
Warlord's Chain Chestpiece
Warlord's Chain Helmet
Warlord's Chain Shoulders
Warlord's Dragonhide Epaulets
Warlord's Dragonhide Hauberk
Warlord's Dragonhide Helmet
Warlord's Dreadweave Hood
Warlord's Dreadweave Mantle
Warlord's Dreadweave Robe
Warlord's Leather Breastplate
Warlord's Leather Helm
Warlord's Leather Spaulders
Warlord's Mail Armor
Warlord's Mail Helm
Warlord's Mail Spaulders
Warlord's Plate Armor
Warlord's Plate Headpiece
Warlord's Plate Shoulders
Warlord's Satin Cowl
Warlord's Satin Mantle
Warlord's Satin Robes
Warlord's Silk Amice
Warlord's Silk Cowl
Warlord's Silk Raiment
Warlords Deck
Warlords Deck
Warm Fur
Warm Winter Robe
Warmed Rumsey Rum with Cream
Warmth of Forgiveness
Warosh's Mojo
Warosh's Scroll
Warped Blade
Warped Cloak
Warped Leather Belt
Warped Leather Boots
Warped Leather Bracers
Warped Leather Gloves
Warped Leather Pants
Warped Leather Vest
Warped Metal Scrap
Warrior's Boots
Warrior's Bracers
Warrior's Buckler
Warrior's Cloak
Warrior's Girdle
Warrior's Gloves
Warrior's Shield
Warsong Axe Shipment
Warsong Battle Drum
Warsong Battle Tabard
Warsong Boots
Warsong Gauntlets
Warsong Gulch Enriched Ration
Warsong Gulch Field Ration
Warsong Gulch Iron Ration
Warsong Gulch Mageweave Bandage
Warsong Gulch Mark of Honor
Warsong Gulch Ribbon of Sacrifice
Warsong Gulch Runecloth Bandage
Warsong Gulch Silk Bandage
Warsong Mark of Honor
Warsong Oil
Warsong Outrider Mark
Warsong Outrider Update
Warsong Report
Warsong Runner Update
Warsong Sash
Warsong Saw Blades
Warsong Scout Update
Wartorn Chain Scrap
Wartorn Cloth Scrap
Wartorn Leather Scrap
Wartorn Plate Scrap
Washte Pawne's Feather
Wastewalker's Gauntlets
Wastewander Cipher
Wastewander Water Pouch
Wastewanderer Rations
Watch Master's Cloak
Watcher's Eye
Watcher's Mail Chest
Watcher's Signet of Brilliance
Watcher's Signet of Ferocity
Watcher's Signet of Resolve
Watcher's Signet of Vigilance
Watcher's Star
Water Elemental Bracers
Water Elemental Core
Water of the Seers
Water Pitcher
Water Sapta
Water Totem
Watered-down Beer
Waterlogged Axe
Waterlogged Crate
Waterlogged Envelope
Waterlogged Saw
Waterlogged Toolbox
Watertight Trunk
Wavefront Necklace
Wavethrasher Scales
Wayfaring Gloves
Waylaid Crate
Waylaid Crate: Apprentice Curiosities
Waylaid Crate: Apprentice Fabrics
Waylaid Crate: Apprentice Herbs
Waylaid Crate: Apprentice Ingots
Waylaid Crate: Apprentice Ore
Waylaid Crate: Apprentice Parts
Waylaid Crate: Apprentice Textiles
Waylaid Crate: Artisan Curiosities
Waylaid Crate: Artisan Fabrics
Waylaid Crate: Artisan Ingots
Waylaid Crate: Artisan Ore
Waylaid Crate: Artisan Parts
Waylaid Crate: Artisan Textiles
Waylaid Crate: Earthly Artisan Herbs
Waylaid Crate: Earthly Expert Herbs
Waylaid Crate: Expert Curiosities
Waylaid Crate: Expert Fabrics
Waylaid Crate: Expert Ingots
Waylaid Crate: Expert Ore
Waylaid Crate: Expert Parts
Waylaid Crate: Expert Textiles
Waylaid Crate: Flowering Artisan Herbs
Waylaid Crate: Flowering Expert Herbs
Waylaid Crate: Journeyman Curiosities
Waylaid Crate: Journeyman Fabrics
Waylaid Crate: Journeyman Herbs
Waylaid Crate: Journeyman Ingots
Waylaid Crate: Journeyman Ore
Waylaid Crate: Journeyman Parts
Waylaid Crate: Journeyman Textiles
Waylaid Herbs
Waylaid Supplies: Barbaric Shoulders
Waylaid Supplies: Big Iron Bombs
Waylaid Supplies: Black Mageweave Headbands
Waylaid Supplies: Brilliant Smallfish
Waylaid Supplies: Bronze Bars
Waylaid Supplies: Brown Linen Pants
Waylaid Supplies: Brown Linen Robes
Waylaid Supplies: Bruiseweed
Waylaid Supplies: Compact Harvest Reaper Kits
Waylaid Supplies: Copper Bars
Waylaid Supplies: Copper Shortswords
Waylaid Supplies: Crimson Silk Pantaloons
Waylaid Supplies: Dark Leather Cloaks
Waylaid Supplies: Deadly Scopes
Waylaid Supplies: Dreamfoil
Waylaid Supplies: Dusky Belts
Waylaid Supplies: Elixir of Firepower
Waylaid Supplies: Elixirs of Agility
Waylaid Supplies: Elixirs of Greater Defense
Waylaid Supplies: Embossed Leather Vests
Waylaid Supplies: Enchanted Thorium Bars
Waylaid Supplies: Fadeleaf
Waylaid Supplies: Fire Oil
Waylaid Supplies: Formal White Shirts
Waylaid Supplies: Frost Leather Cloaks
Waylaid Supplies: Gnomish Rocket Boots
Waylaid Supplies: Goblin Deviled Clams
Waylaid Supplies: Goblin Mortars
Waylaid Supplies: Gold Bars
Waylaid Supplies: Gray Woolen Shirts
Waylaid Supplies: Greater Healing Potions
Waylaid Supplies: Green Iron Bracers
Waylaid Supplies: Guardian Gloves
Waylaid Supplies: Handstitched Leather Belts
Waylaid Supplies: Healing Potions
Waylaid Supplies: Heavy Hide
Waylaid Supplies: Heavy Linen Bandages
Waylaid Supplies: Heavy Mageweave Bandages
Waylaid Supplies: Heavy Mithril Gauntlets
Waylaid Supplies: Heavy Silk Bandages
Waylaid Supplies: Heavy Wool Bandages
Waylaid Supplies: Herb Baked Eggs
Waylaid Supplies: Hi-Explosive Bombs
Waylaid Supplies: Hillman's Shoulders
Waylaid Supplies: Khadgar's Whisker
Waylaid Supplies: Lesser Magic Wands
Waylaid Supplies: Lesser Mana Potions
Waylaid Supplies: Lesser Stoneshield Potions
Waylaid Supplies: Light Leather
Waylaid Supplies: Major Healing Potions
Waylaid Supplies: Massive Iron Axes
Waylaid Supplies: Medium Leather
Waylaid Supplies: Minor Healing Potions
Waylaid Supplies: Minor Mana Oil
Waylaid Supplies: Minor Wizard Oil
Waylaid Supplies: Mithril Bars
Waylaid Supplies: Mithril Blunderbuss
Waylaid Supplies: Mithril Coifs
Waylaid Supplies: Nightfin Soup
Waylaid Supplies: Ornate Spyglasses
Waylaid Supplies: Peacebloom
Waylaid Supplies: Pearl-clasped Cloaks
Waylaid Supplies: Purple Lotus
Waylaid Supplies: Rich Purple Silk Shirts
Waylaid Supplies: Rockscale Cod
Waylaid Supplies: Rough Boomsticks
Waylaid Supplies: Rough Bronze Boots
Waylaid Supplies: Rough Copper Bombs
Waylaid Supplies: Rough Stone
Waylaid Supplies: Rugged Armor Kits
Waylaid Supplies: Rugged Leather
Waylaid Supplies: Runecloth Belts
Waylaid Supplies: Runed Copper Pants
Waylaid Supplies: Runed Silver Rods
Waylaid Supplies: Runic Leather Bracers
Waylaid Supplies: Shadowskin Gloves
Waylaid Supplies: Silver Bars
Waylaid Supplies: Silver Skeleton Keys
Waylaid Supplies: Silverleaf
Waylaid Supplies: Small Bronze Bombs
Waylaid Supplies: Smoked Bear Meat
Waylaid Supplies: Smoked Sagefish
Waylaid Supplies: Solid Grinding Stones
Waylaid Supplies: Soothing Turtle Bisque
Waylaid Supplies: Spiced Wolf Meat
Waylaid Supplies: Spider Sausages
Waylaid Supplies: Sungrass
Waylaid Supplies: Superior Mana Potions
Waylaid Supplies: Swiftthistle
Waylaid Supplies: Tender Wolf Steaks
Waylaid Supplies: Thick Hide
Waylaid Supplies: Thick Leather
Waylaid Supplies: Thorium Bars
Waylaid Supplies: Thorium Belts
Waylaid Supplies: Thorium Grenades
Waylaid Supplies: Thorium Rifles
Waylaid Supplies: Truesilver Bars
Waylaid Supplies: Truesilver Gauntlets
Waylaid Supplies: Turtle Scale Bracers
Waylaid Supplies: Tuxedo Shirts
Waylaid Supplies: Undermine Clam Chowder
Waylaid Supplies: White Bandit Masks
Waylaid Supplies: Wicked Leather Bracers
Waylaid Supplies: Wintersbite
Weak Flux
Weakness Analyzer
Weather-worn Boots
Weatherbeaten Parchment
Weathered Belt
Weathered Deathstalker's Blade
Weathered Necklace
Weathered Night Elf Artifact
Weathered Spine
Weatherworn Parchment
Web-covered Boots
Webbed Cloak
Webbed Diemetradon Scale
Webbed Pants
Webbed Pterrordax Scale
Webwood Egg
Webwood Ichor
Webwood Slicer
Webwood Spider Silk
Webwood Venom Sac
Wedding Dress
Weegli's Barrel
Weevil K. Neevil
Weighted Throwing Axe
Welding Shield
Well Cursed Bone
Well Oiled Cloak
Well Stone
Well Water Sample Kit
Well-stitched Robe
Well-used Sword
Well-Weathered Cloak
Well-Worn Pants
Welldrip Gloves
Wendigo Blood
Wendigo Fur Cloak
Wendigo Mane
Westfall Deed
Westfall Stew
Wheeler's Steed Feed
Whelgar Relic Package
Whelpscale Necklace
Whetted Claymore
Whimsical Waistwrap
Whimsyfin
Whipper Root Tuber
Whipweed Heart
Whirlwind Axe
Whirlwind Heart
Whirlwind Sword
Whirlwind Warhammer
Whirring Bronze Gizmo
Whirring Dalaran Relic
Whisker of Shalla'kal
Whisper
Whispering Horror Residue
Whispering Vest
Whispersilk Leggings
Whistle of the Black War Raptor
Whistle of the Emerald Raptor
Whistle of the Ivory Raptor
Whistle of the Mottled Raptor
Whistle of the Mottled Red Raptor
Whistle of the Turquoise Raptor
Whistle of the Venomhide Ravasaur
Whistle of the Violet Raptor
White Bandit Mask
White Bone Band
White Bone Shredder
White Bone Spear
White Drakeskin Cap
White Kodo
White Leather Bag
White Leather D03 Breastplate
White Leather Jerkin
White Linen Robe
White Linen Shirt
White Mechanostrider Mod A
White Moro'gai Gem
White Murloc Egg
White Night Elf Breastplate
White Punch Card
White Ram
White Ravasaur Claw
White Rocket Cluster
White Sparkler
White Spider Meat
White Stallion
White Stallion Bridle
White Swashbuckler's Shirt
White Tiger Cub
White Traditional Hanbok
White Tuxedo Shirt
White Wedding Dress
White Woolen Dress
Whitemane's Plateau
Whiteout Staff
Whitesoul Helm
Whitestone Oak Lumber
Whittling Knife
Who, What, Where, When, and Die! Five Keys to a Good Inquisition
Wicked Claw
Wicked Leather Armor
Wicked Leather Belt
Wicked Leather Boots
Wicked Leather Bracers
Wicked Leather Gauntlets
Wicked Leather Headband
Wicked Leather Pants
Wicked Leather Shoulders
Wicked Lich's Finger
Wicked Mithril Blade
Wicked Smoothie
Wicked Throwing Dagger
Wide Metal Girdle
Wide-Brimmed Fishing Hat
Widow's Clutch
Wild Berries
Wild Chicken Egg
Wild Harvest
Wild Headdress
Wild Hog Shank
Wild Honey
Wild Leather Armor Kit
Wild Leather Boots
Wild Leather Cloak
Wild Leather Helmet
Wild Leather Leggings
Wild Leather Shoulders
Wild Leather Vest
Wild Magic Essence
Wild Offering
Wild Ricecake
Wild Root
Wild Steelbloom
Wild Thornroot
Wild Wristguards
Wildflower
Wildgore Greatsword
Wildhunter Cloak
Wildkeeper Leggings
Wildkin E'ko
Wildkin Feather
Wildkin Muisek
Wildkin Muisek Vessel
Wildmane Cleansing Totem
Wildmane Well Water
Wilds Deck
Wildthorn Mail
Wildvine
Wildvine Potion
Wildwhisper Draught
Wildwood Chain
Wiley's Note
Will of the Mountain Giant
Will of the Mountain Giant
William's Shipment
Willow Band Hauberk
Willow Branch
Wilted Lashling Bud
Wind Hollow Essence
Wind Rider Staff
Wind-Infused Bough
Wind-Worn Boots
Windblossom Berries
Windblown Kilt
Windblown Short Cloak
Windborne Belt
Windbough Wand
Windfelt Gloves
Windfury Cone
Windfury Talon
Windmistress Gaedress' Amulet
Windseeker Boots
Windseeker's Belt
Windshaped Shield
Windshaper Pendant
Windshaper Ritual Dagger
Windshear Leggings
Windsong Bangles
Windsong Cinch
Windsong Crawler Meat
Windsong Drape
Windstone
Windstone Cluster
Windswept Shortbow
Windswept Slippers
Windtalker's Wristguards
Windtalker's Wristguards
Windtalker's Wristguards
Windwalker's Yari
Wine Ticket
Wine-stained Cloak
Wingborne Boots
Wingcrest Gloves
Winged Beast Staff
Winna's Kitten Carrier
Winter Boots
Winter Kimchi
Winter Veil Cookie
Winter Veil Eggnog
Winter Veil Roast
Winterfall Crate
Winterfall E'ko
Winterfall Firewater
Winterfall Ritual Totem
Winterfall Spirit Beads
Winterhoof Cleansing Totem
Wintersbite
Winterspring Blood Sample
Winterspring Owl Feather
Wisdom of the Timbermaw
Wisdom's Leather Armor
Wisdom's Leather Belt
Wisdom's Leather Boots
Wisdom's Leather Gloves
Wisdom's Leather Helm
Wisdom's Leather Hood
Wisdom's Leather Leggings
Wisdom's Leather Pants
Wisdom's Leather Tunic
Wise Gauntlets
Wise Man's Belt
Wisepaw Totem
Wispy Cloak
Witchdoctor's Dress
Witchmother Arysa's Amulet
Witchwing Talon
Witherbark Coin
Witherbark Medicine Pouch
Witherbark Skull
Witherbark Totem Stick
Witherbark Tusk
Withered Scarf
Withered Scarf
Withered Staff
Witherseed Gloves
Wizard Oil
Wizard's Belt
Wizards' Reagents
Wizardweave Leggings
Wizardweave Robe
Wizardweave Turban
Wizbang's Gunnysack
Wizbang's Gunnysack
Wizbang's Special Brew
Wolf Bracers
Wolf Handler Gloves
Wolf Heart Sample
Wolf Heart Samples
Wolf Jawbone
Wolfhide Belt
Wolfmane Wristguards
Wolfshead Helm
Wolfshead Trophy
Wolfskin Bracers
Wood Bundle
Wood Bundle
Wood Chopper
Wood Frog Box
Wood Pulp
Wooden Buckler
Wooden Figurine
Wooden Figurine
Wooden Key
Wooden Mallet
Wooden Maul
Wooden Shield
Wooden Stock
Wooden Warhammer
Woodland Robes
Woodland Shield
Woodland Tunic
Woodpaw Battle Plans
Woodpaw Gnoll Mane
Woodsman Sword
Woodworker's Axe
Wool Bandage
Wool Cloth
Wool-Stitched Waistband
Woolen Bag
Woolen Bag
Woolen Boots
Woolen Cape
Woolen Reagent Bag
Woolen Tourniquet
Wooly Mittens
Word of Thawing
Words of the High Chief
Worg Carrier
Worgen Bits
Worgen Fang
Worgen Skull
Workshop Key
World Enlarger
World of Wardcraft
Worldcore Fragment
Wormhide Boots
Wormhide Protector
Wormscale Blocker
Wormscale Stompers
Wormwing Pinfeather
Worn Axe
Worn Battleaxe
Worn Bludgeon
Worn Cloak
Worn Dagger
Worn Dragonscale
Worn Fishing Hat
Worn Greatblade
Worn Greatsword
Worn Hatchet
Worn Heater Shield
Worn Hide Cloak
Worn Junkbox
Worn Large Shield
Worn Leather Belt
Worn Leather Book
Worn Leather Boots
Worn Leather Bracers
Worn Leather Gloves
Worn Leather Pants
Worn Leather Vest
Worn Mace
Worn Mail Belt
Worn Mail Boots
Worn Mail Bracers
Worn Mail Gloves
Worn Mail Pants
Worn Mail Vest
Worn Miner's Waistcord
Worn Parchment
Worn Running Shoes
Worn Shortbow
Worn Shortsword
Worn Stone Token
Worn Wooden Buckler
Worn Wooden Shield
Wound Poison
Wound Poison II
Wound Poison III
Wound Poison IV
Woven Belt
Woven Boots
Woven Bracers
Woven Gloves
Woven Ivy Necklace
Woven Pants
Woven Vest
Woven Wand
WoW Token
WoW Token
Wrangling Spaulders
Wrapped Gift
Wrapped Item (PT)
Wrapped Reading Material
Wrappered Gift
Wrapping Paper (PT)
Wrath of Cenarius
Wrathtail Head
Wristguards of Castigation
Wristguards of Elemental Fury
Writ of Safe Passage
Writhing Haunt Cauldron Key
Wushoolay's Charm of Nature
Wushoolay's Charm of Spirits
Wushoolay's Mane
Wyrmtail
Wyvern Taming Wand
Xavian Water Sample
Xorothian Glyphs
Xorothian Stardust
Xylem's Note
Yaely's Mending Tool
Yagyin's Digest
Yashiro's Spirit Bead
Yeh'kinya's Bramble
Yeh'kinya's Scroll
Yellow Dye
Yellow Hakkari Bijou
Yellow Power Crystal
Yellow Punch Card
Yellow Qiraji Resonating Crystal
Yellow Rocket Cluster
Yellow Rose Firework
Yellow Rose Firework
Yellow Sack of Gems
Yelmak's Potion
Yesterday's Leftovers
Yesterday's Pants
Yeti Fur
Yeti Fur Cloak
Yngwe's Axe
Young Crocolisk Skin
Youngster's First Bow
Yowler's Paw
Ysera's Tear
Ysida's Locket
Ysida's Satchel
Zaalanarr Sharp
Zac's Head
Zaeldarr's Head
Zalazane's Head
Zamah's Note
Zandalar Augur's Belt
Zandalar Augur's Bracers
Zandalar Augur's Hauberk
Zandalar Confessor's Bindings
Zandalar Confessor's Mantle
Zandalar Confessor's Wraps
Zandalar Demoniac's Mantle
Zandalar Demoniac's Robe
Zandalar Demoniac's Wraps
Zandalar Freethinker's Armguards
Zandalar Freethinker's Belt
Zandalar Freethinker's Breastplate
Zandalar Haruspex's Belt
Zandalar Haruspex's Bracers
Zandalar Haruspex's Tunic
Zandalar Honor Token
Zandalar Illusionist's Mantle
Zandalar Illusionist's Robe
Zandalar Illusionist's Wraps
Zandalar Madcap's Bracers
Zandalar Madcap's Mantle
Zandalar Madcap's Tunic
Zandalar Predator's Belt
Zandalar Predator's Bracers
Zandalar Predator's Mantle
Zandalar Signet of Might
Zandalar Signet of Mojo
Zandalar Signet of Serenity
Zandalar Vindicator's Armguards
Zandalar Vindicator's Belt
Zandalar Vindicator's Breastplate
Zandalarian Hero Badge
Zandalarian Hero Charm
Zandalarian Hero Medallion
Zandalarian Shadow Mastery Talisman
Zandalarian Shadow Talisman
Zandalarian Shadow Talisman
Zandalarian Shadow Talisman
Zanzil's Mixture
Zargh's Meats
Zarla Ober's Gold Coin
Zarla's Journal
Zayus's Exorcism Censer
Zephrali Armguards
Zephrali Belt
Zephrali Blade
Zephrali Bludgeon
Zephrali Boots
Zephrali Bow
Zephrali Bracers
Zephrali Chain
Zephrali Chainmail
Zephrali Cord
Zephrali Crossbow
Zephrali Cuffs
Zephrali Footwraps
Zephrali Gauntlets
Zephrali Gloves
Zephrali Greatstaff
Zephrali Greatsword
Zephrali Greaves
Zephrali Handwraps
Zephrali Harness
Zephrali Jerkin
Zephrali Knife
Zephrali Leggings
Zephrali Legguards
Zephrali Mitts
Zephrali Pants
Zephrali Shoes
Zephrali Smasher
Zephrali Strap
Zephrali Trousers
Zephrali Vest
Zephrali Wristguards
Zephyrseed
Zergling Leash
Zergling Leash
Zesty Clam Meat
Zhevra Hooves
Zhovur Axe
Ziata'jai Trophy
Zigris' Footlocker
Zila Amanemodas
Zinfizzlex's Portable Shredder Unit
Zinfizzlex's Portable Shredder Unit
Zinge's Purchase Order
Zizplink's Grocery List
Zodiac Gloves
Zombie Skin Boots
Zombie Skin Bracers
Zombie Skin Leggings
Zorbin's Mega-Slicer
Zorbin's Ultra-Shrinker
Zorbin's Water Resistant Hat
Zraedus's Brew
Zukk'ash Carapace
Zukk'ash Resin
Zul'Mamwe Trophy
Zulian Coin
Zulian Mudskunk
Zum'rah's Head
Zweihander
]==]

FIELDS = [==[
252264,1,1,1,15,,,,,,,1000
3041,2,26,31,2,3,26,2
268880,1,,10,,8,,,,,,5
6292,1,,15,15,,23
13917,1,,55,15,,23
13909,1,,55,15
6294,1,,15,15,,23
13910,1,,55,15
6295,1,,15,15,,23
13901,1,,55,15,,23
6309,1,,15,15,,23
13902,1,,55,15,,23
6310,1,,15,15,,23
13911,1,,55,15
1977,1,,1,1,,18
13912,1,,55,15
6311,1,,15,15,,23
13913,1,,55,15
13903,1,,55,15,,23
13904,1,,55,15,,23
6363,1,,25,15,,23
13905,1,,55,15,,23
6364,1,,25,15,,23
13906,1,,55,15,,23
13885,1,,45,15,,23
13886,1,,45,15,,23
13876,1,,45,15
13882,1,,45,15,,23
13883,1,,45,15,,23
13877,1,,45,15
13884,1,,45,15,,23
21028,1,,1,12,,,4
13887,1,,45,15,,23
13878,1,,45,15
13879,1,,45,15
13880,1,,45,15
13907,1,,55,15
13914,1,,55,15,,23
13915,1,,55,15,,23
13908,1,,55,15
13916,1,,55,15,,23
5334,1,,1,12,,,4
260210,3,,56,4,6,14,1
260466,1,20,1,12,,,4
265932,1,35,50,12,,,1
22930,1,,1,12,,,4
22970,1,45,45,12,,,1
939,1,,1,12,,,4
10456,1,,15,15,,,1
9507,1,,1,12,,,4
22945,1,,1,12,,,4
22972,1,45,45,12,,,1
15793,,,1,15,,,,,,,20
1358,1,,1,12,,,4
15902,1,,55,15,,,1
22944,1,,1,12,,,4
22973,1,45,45,12,,,1
11446,1,50,50,12,,,1
268054,2,1,1,12,,,4
11883,1,,56,15,,,1
18513,4,60,1,12,,,1
228695,4,60,1,12,,,1
889,1,,1,12,,,4
921,1,,1,12,,,4
286304,,,1,15,,,,,,,20
6150,,,1,15,,,,,,,20
1175,,,1,15
9358,,,1,15,,,,,,,20
19450,1,,35,15,2,,,,,,,,23811
276897,3,1,38,4,,23,1
22723,1,1,1,12,,,1
2188,1,,1,12,,,4
2839,1,4,4,12,,,1
281282,1,,47,,5
215824,1,,25,5,,,1
11116,2,48,48,15,,,1
220352,1,,50,5,,,1
1381,1,,1,12,,,4
10664,1,45,45,12,,,1
9357,,,1,15,,,,,,,10
216637,1,,1,15,,,,,,,99
5429,,,1,15,,,,,,,5
22946,1,,1,12,,,4
22974,1,45,45,12,,,1
277845,1,1,60,1,,18,1
5335,1,,18,15,,,1
18226,,,1,15,,,,,,,5
9329,1,,1,12,,,4
9629,1,,1,12,,,4
2998,1,,1,12,,,4
6755,1,,25,15,,,1
11107,1,,1,12,,,4
9325,1,,1,12,,,4
22948,1,,1,12,,,4
22975,1,45,45,12,,,1
9307,1,,1,12,,,4
2187,1,,1,12,,,4
228135,1,,60,5,,,1
742,1,,1,12,,,4
3317,1,12,12,12,,,1
18365,,,1,15
916,1,,1,12,,,4
22932,1,,1,12,,,4
22977,1,45,45,12,,,1
18664,1,,1,15
23162,1,1,60,1,,18,1
215816,1,,25,5,,,1
286210,1,1,1,15,,,1
9356,,,1,15,,,,,,,5
254779,2,,12,2,7,13,1
266433,1,,1,12,,,4,,,,8
274720,2,,57,4,3,8,1
271801,3,35,42,2,1,17,1
208682,1,1,1,15,,,1,1024
275958,1,,1,12,,,4,,,,8
277653,1,,1,12,,,4,,,,6
1349,1,,1,12,,,4
276332,2,,57,2,18,26,1
280438,1,16,1,15,4,,1
14115,1,9,14,4,1,9
14116,1,9,14,4,1,16
15971,2,15,20,4,,23,2
14169,1,16,21,4,1,3
20513,2,1,1,12,,,,,,,20
20515,4,1,1,12,,,,,,,20
20514,3,1,1,12,,,,,,,20
20695,3,58,63,4,,2,2
9440,1,,1,12,,,4,,,,20
9441,1,,1,12,,,4,,,,20
9438,1,,1,12,,,4,,,,20
4407,1,20,36,,14,,,,,,5
11284,1,40,45,6,3,24,,,,,200
255945,1,1,1,12,,,4
19227,3,,1,12
221290,3,,1,15
19268,3,,1,12
221298,3,,1,15
221281,3,,1,15
19276,3,,1,12
19258,3,,1,12
221271,3,,1,15
275929,4,,60,12,,,4
234820,1,1,1,12,,,1
6456,,,1,15,,,,,,,10
5959,1,,1,12,,,4,,,,20
3582,2,,18,4,1,16,1
275836,2,,57,2,15,21,1
2487,1,1,4,2,10,17
250506,3,17,22,4,3,8,1
250516,3,12,17,4,3,6,1
250501,3,25,30,4,3,1,1
250496,3,20,25,4,3,7,1
250491,3,15,20,4,3,5,1
250511,3,15,20,4,3,10,1
205364,1,,1,15,,,1,256
208223,1,,1,15,,,1,256
205184,1,1,1,15,,,1
208224,1,1,1,15,,,1
1396,,1,1,4,1,7
57,,1,1,4,1,20
6129,,1,1,4,1,20
16607,2,,5,4,1,20,1,16
6097,1,,1,4,,4
59,1,,1,4,1,8
250531,3,20,25,4,3,1,1
250526,3,25,30,4,3,7,1
250521,3,22,27,4,3,5,1
271880,2,1,1,12,,,4,256
272011,1,1,1,15,,,1
272437,3,60,65,4,,12,1
207631,1,1,1,,8,,,4,,,20
2503,1,3,8,2,10,17
3833,1,,8,4,1,16,1
4883,1,,1,12,,,4
10030,2,43,48,4,1,1,2
2658,1,,1,12,,,4
4392,1,,37,,14,,,,202,185,10
263417,1,,8,4,1,16,1
260167,2,,52,4,2,8,1
10264,2,60,65,4,2,5,2
270887,3,1,1,15,4,,1
270888,3,1,1,15,4,,1
285356,1,,1,12,,,1
285357,1,,1,12,,,1
19566,3,58,63,2,10,17,1
19567,3,48,53,2,10,17,1
19568,3,38,43,2,10,17,1
19569,3,28,33,2,10,17,1
20425,3,18,23,2,10,17,1
19518,3,58,63,4,,11,1
19519,3,48,53,4,,11,1
19520,3,38,43,4,,11,1
19521,3,28,33,4,,11,1
20426,3,18,23,4,,11,1
10686,2,,55,4,6,14,1
19345,4,60,76,4,,12,1,16
286264,,,1,15,,,,,,,20
274616,1,,1,15,,,1
221418,1,,50,,8,,1
7567,1,,1,12,,,4
7568,1,,1,12,,,4
7569,1,,1,12,,,4
7566,1,,1,12,,,4
208005,1,,1,13
4881,1,1,1,12,,,1
3862,1,,1,12,,,4
6249,1,,1,12,,,4,,,,20
20402,2,,60,15,,,1
286009,1,1,1,12,,,4
4788,2,15,20,4,2,8,2
4981,1,,35,1,,18,1
16283,1,,1,12,,,4
21509,1,,10,15,,,1
21510,1,,20,15,,,1
21511,1,,30,15,,,1
21512,1,,40,15,,,1
21513,1,,50,15,,,1
260880,1,,1,12,,,4
238497,1,,60,12,,,4,,,,5
6638,1,,1,,8,,1
5178,1,,30,15,1,,1
273812,1,,1,4,,4,1
273813,1,,1,4,,4,1
273814,1,,1,4,,4,1
273815,1,,1,4,,4
277514,2,1,33,4,1,5,1
4029,1,,1,12,,,4,,,,20
258771,1,,1,15,,,1,,,,20
255658,1,,1,12,,,4,,,,10
271756,1,1,1,4,5,6,1
271757,1,1,1,4,5,8,1
271758,1,1,1,4,5,16,1
271760,1,1,1,4,5,10,1
271761,1,1,1,4,5,1,1
271762,1,1,1,4,5,7,1
271764,1,1,1,4,5,3,1
271759,1,1,1,4,5,20,1
271763,1,1,1,4,5,5,1
20873,3,,61,12,,,,1153,,,250
277234,2,,28,4,3,8,1
3316,1,,1,12,,,4
3318,1,,1,12,,,4
13503,2,45,50,4,,12,1,,171,275
5235,1,,7,2,19,26,1
271621,2,1,1,15,4,,1,,171,300
279990,1,,60,,8,,,,171,300,20
270877,2,1,1,15,4,,1
273310,1,,1,12,,,4
12947,6,,60,4,,11
279048,1,1,1,12,,,4
12467,1,1,1,12,,,4
286265,,,1,15,,,,,,,20
18606,1,,1,,8,,1
21436,1,,1,15,,,1,,,,100
275646,1,,60,12,,,4,,,,20
22262,1,1,1,15,3
270072,2,,40,4,2,10,1
4521,1,,1,12,,,4,,,,20
19307,1,,58,,7,,1,,2942,225,100
19301,1,51,60,,5,,1,,,,20
17642,1,,1,12,,,1,,,,100
3505,1,,1,12,,,4,,,,20
8932,1,45,55,,5,,,,,,20
20560,2,,1,,8,,1,,,,30
11231,1,,1,12,,,4,,,,10
11609,1,,1,12,,,4
269013,1,,60,12,,,4
5098,1,,1,12,,,4,,,,20
209748,1,1,25,12,,,4
209836,1,1,25,12,,,4
228130,2,,60,15,,,1
228131,2,,60,15,,,1
4621,1,,1,12,,,4
17009,1,,1,12,,,4
1923,1,,1,12,,,4
20869,3,,61,12,,,,326,,,250
20606,1,,1,15,,,4,,,,10
4809,1,,1,12,,,4,,,,20
268646,1,,1,12,,,4
5623,1,,1,12,,,4
18152,1,,1,12,,,4
4843,1,,1,12,,,1
260169,2,,52,4,1,3,1
10755,1,,1,12,,,4
16787,1,,1,12,,2,4
272185,2,1,43,4,,2,1
21702,4,60,73,4,,2,1
239704,1,,60,12,,,4
10753,1,,1,12,,,4
10754,1,,1,12,,,4
21529,4,60,77,4,,2,1
17757,1,,1,12,,,4
19491,4,60,65,4,,2,1
22657,4,,60,4,,2,1
21712,4,60,88,4,,2,1
21507,4,60,70,4,,2,1
17758,1,,1,12,,,4
21608,4,60,81,4,,2,1
272184,2,1,43,4,,2,1
24283,,,1,15
5428,,,1,15,,,,,,,5
2794,1,20,20,12,,,1
910,1,,1,12,,,4
2874,1,16,16,12,,,1
8052,1,,1,12,,,4,,,,20
277140,1,,1,12,,,4
279989,1,,60,,8,,,,202,300,20
18609,4,60,75,2,10,17,1,16
5382,1,,1,12,,,4
4672,1,5,10,4,1,6
3289,1,6,11,4,1,8
3642,1,4,9,4,1,9
4671,1,4,9,4,1,16
3290,1,7,12,4,1,10
15944,2,7,12,4,,23,2
281260,2,,50,4,1,6,1
15865,2,,39,4,6,14,1
21224,,,60,15,,,,,,,10
12402,1,,1,12,,,4
276894,1,1,1,12,,,4
264908,1,,1,4,,11,1
21227,,,60,15,,,,,,,10
272313,2,,1,12,,,4
235787,1,,1,12,,,4
272021,3,,60,12,,,4
5338,1,,1,12,,,4
18703,4,60,71,12,,,1,4
21230,1,60,60,15,,,1
21650,4,60,77,2,7,13,1
18707,4,60,71,12,,,1
228659,4,60,71,12,,,1
281352,1,,1,13,,,1
18714,4,60,75,11,2,18,1,4
5424,1,,1,12,,,4
9242,,,1,15
3209,2,,32,2,8,17,1
11023,1,,35,15,2,,,,,,,,10685
12638,1,,1,12,,,4,,,,20
7294,1,,1,12,,,4
10679,1,1,1,12,,,4
286279,,,1,15,,,,,,,20
21690,4,60,75,4,,2,1
21695,4,60,75,4,,11,1
20018,1,,1,12,,,4,,,,20
5936,1,,8,4,2,6,1
19790,3,60,60,15,,,1,1024
17030,1,,30,5,,,,,,,5
3438,1,,8,,8,,1
12900,1,,1,12,,,4
12798,3,58,63,2,,13,2
205948,1,1,1,,8,,,,,,,,402857
1361,1,,1,12,,,4
286307,,,1,15,,,,,,,20
22151,1,,1,12,,,1,,,,5
22152,1,,1,15,,,1
6452,1,,16,,8,,,,,,20
4799,2,18,23,4,1,16,2
20642,2,,47,4,1,5,1
281637,3,,58,4,6,14,1
286266,,,1,15,,,,,,,20
279988,1,,28,,8,,,,164,140,20
2048,1,,5,2,4,21,1
2047,1,,5,2,,21,1
2195,1,,5,2,15,13,1
12446,1,,5,2,3,26,1
5761,1,,5,2,5,17,1
253152,1,,1,12,,,4
228126,2,1,60,,8,,1,16,,,,,402857
213143,2,1,40,,8,,1,16,,,,,402855
278019,2,1,35,4,,11,1
208183,2,,10,15,,,1,,,,6
279395,1,,20,12,,,4
238831,1,1,1,12,,,4
238830,1,1,1,12,,,4
227912,1,,60,12,,,4
3442,1,,12,4,1,6,1
270000,2,,13,4,1,5,1
273816,1,,10,4,1,5,1
55,1,,1,4,1,8
277113,1,,1,1,2,18,1
277115,1,,1,1,6,18,1
1395,,1,1,4,1,7
56,,1,1,4,1,20
6116,,1,1,4,1,20
6140,,1,1,4,1,20
6096,1,,1,4,,4
277114,1,,1,1,7,18,1
248008,2,,12,2,10,17,1
6533,1,,30,,14,,,,356,100,20
6811,1,,20,,8,,,,356,50,20
17333,1,,1,12,,,1
7909,2,,45,7,11,,,,,,20
16608,2,,16,4,2,6,1,1024
15985,2,52,57,4,,23,2
17114,1,,1,12,,,4
14610,1,,1,12,,,4
270080,2,,40,4,2,9,1
20062,1,45,55,,8,,1,,,,20
20063,1,25,35,,8,,1,,,,20
20064,1,35,45,,8,,1,,,,20
20065,1,35,45,,7,,1,,2942,175,20
20559,2,,1,,8,,1,,,,30
20066,1,45,55,,7,,1,,2942,225,20
20067,1,25,35,,7,,1,,2942,125,20
215427,1,1,1,15,,,1
19725,1,,1,12,,,4,,,,20
20231,1,,1,,8,,1
20233,1,,1,,8,,1
20132,1,,20,4,,19,1
20236,1,,1,,8,,1
16040,1,,60,,,,,,202,300,10
275730,2,,61,15,4,,1
12363,2,,60,7,11,,,,,,20
17019,1,,42,15,1,,,,,,20
9155,1,37,47,,2,,,,,,20
248004,1,,1,12,,,4
279987,1,,60,,8,,,,333,300,20
275939,,,1,15,,,,,,,20
19336,4,60,76,4,,12,1,516
18171,2,,60,12,,,1
251961,1,,1,12,,,4
7507,2,,10,4,,23,1,128
17020,1,,56,15,1,,,,,,20
13320,1,,1,12,,,4
4744,2,,39,4,1,9,1
279985,1,,28,,8,,,,333,140,20
20085,1,,1,15,,,4
9514,2,,10,2,10,17,1,128
15931,2,56,61,4,,23,2
260631,1,,15,,5,,,,,,20
209847,1,,25,5,,,1
286267,,,1,15,,,,,,,20
12360,2,,55,7,7,,,,,,20
18753,1,,1,12,,,4
285281,3,49,54,2,16,25,1,,2938,270
21136,1,,1,12,,,4
12790,3,58,63,2,8,17,2
16022,3,50,60,4,,12,2,,202,300
19970,3,,20,2,20,17,1,,356,300
12784,3,58,63,2,1,17,2
16206,1,,55,7,12
15872,2,,55,,8,,,,164,250,20
18330,2,,50,12,,,1
18331,2,,50,12,,,1
18329,2,,50,12,,,1
9417,3,42,47,4,,2,1
270022,2,,20,4,1,5,1
11908,2,,55,4,1,8,1
282400,1,,1,12,,,4
270097,2,,46,4,3,7,1
5394,1,,5,4,2,10,1
2000,2,,35,2,8,17,1
286293,,,1,15,,,,,,,20
19376,4,60,83,4,,11,1
15856,3,,60,4,,2,1
203754,1,,10,5,,,1
203755,1,,10,5,,,1
6219,1,,10,2,14,21,,,202,50
16793,2,,38,4,3,3,1
19024,3,50,55,4,,12,1
18706,2,35,40,4,,12,1
277534,2,,1,15,4,,1
19056,3,53,58,4,1,8,2
12846,1,,1,4,,12,1
12844,2,,1,12,,,1,,,,250
19059,3,56,61,4,1,3,2
12925,1,,1,12,,,4
7950,2,,42,4,2,5,1,8
17422,1,,1,12,,,1,,,,100
21222,,,60,15,,,,,,,10
211447,1,,1,12,,,4
12884,1,,1,,8,,4
286281,,,1,15,,,,,,,20
8836,1,,44,7,9,,,,,,20
277202,3,,58,4,,2,1
206975,1,,1,13
228912,1,,1,13,,,4
5016,2,,35,4,1,7,1
18955,1,,1,12,,,4
286283,,,1,15,,,,,,,20
279415,1,,1,12,,,4
269011,1,,60,12,,,4,,,,20
13262,5,60,76,2,8,17,1
274408,1,,1,12,,,4
269233,1,1,1,12,,,1
5596,1,,11,2,2,15,1
17036,1,,40,15,1,,,,,,20
17310,1,,1,12,,,4
236354,1,,61,15,,,1
236385,1,,61,15,,,1
236396,1,,61,15,,,1
3668,1,30,30,12,,,1
260172,2,,52,2,15,13,1
21135,3,58,63,2,16,25,1
272395,4,60,60,4,2,6,1,8
12564,1,23,23,12,,,1
238899,1,1,1,12,,,4,,,,20
7231,1,,1,12,,,4
227360,4,,55,15,,,1
227338,4,,55,15,,,1
227384,4,,55,15,,,1
206384,2,3,5,4,9,28,1,64,,,,,410102
9516,2,,31,4,1,5,1,128
7511,2,,31,4,1,20,1,128
15987,2,56,61,4,,23,2
238464,1,1,1,12,,,4,,,,5
3515,1,,1,12,,,4
210177,1,,10,5,,,1
6175,1,,1,12,,,4,,,,20
11318,1,,1,12,,,4,,,,20
10466,1,,1,12,,,4
6288,1,,1,12,,,4,,,,20
6287,1,,1,12,,,4
5383,1,,1,12,,,4
22589,5,60,90,2,10,17,1
22630,5,60,90,2,10,17,1
22631,5,60,90,2,10,17,1
22632,5,60,90,2,10,17,1
22737,5,60,60,15,,,1
217347,1,60,60,,8,,,8,,,20
286308,,,1,15,,,,,,,20
12650,1,,1,,8,,1
21140,1,,1,,8
2419,1,32,37,4,3,6
2420,1,32,37,4,3,8
2421,1,32,37,4,3,9
2422,1,32,37,4,3,10
3891,1,32,37,4,3,1
2418,1,32,37,4,3,7
2417,1,32,37,4,3,5
15884,1,,1,12,,,4
3278,,25,30,2,7,21,2
6793,2,,40,4,3,9,1
7610,2,36,41,4,,23,2
18228,,,1,15
286737,1,,8,4,,11,1
286325,1,1,1,12,,,4
190179,1,,1,12,,,4
21389,4,60,88,4,4,5,1,2
21387,4,60,81,4,4,1,1,2
21388,4,60,78,4,4,8,1,2
21390,4,60,81,4,4,7,1,2
21391,4,60,78,4,4,3,1,2
12923,1,,1,12,,,4
10744,2,,51,2,,21,1
262765,1,,20,4,,19,1
12800,2,,60,7,11,,,,,,20
249726,2,,55,7,7,,,,,,20
279265,4,60,65,4,4,7,2
253239,1,,60,12,,,4
204864,2,,10,15,,,1,,,,6
203756,2,,10,15,,,1
203960,2,,10,15,,,1
203961,2,,10,15,,,1
203962,2,,10,15,,,1
260518,1,,1,12,,,4
221318,1,1,50,,8,,1
219449,1,,40,12,,,1
4527,1,,1,12,,,4
4752,1,,1,12,,,4,,,,20
277025,2,5,10,4,2,6,2
277027,2,6,11,4,2,8,2
277023,2,5,10,4,2,9,2
277024,2,6,11,4,2,10,2
277022,2,7,12,4,2,5,2
277050,2,30,35,4,2,1,2
277051,2,30,35,4,2,3,2
277026,2,7,12,4,2,7,2
20866,3,,61,12,,,,140,,,250
20022,1,,1,15,,,4
6740,2,,29,4,2,6,1
7060,2,33,38,4,1,3,2
7052,2,30,35,4,1,6,2
7053,2,30,35,4,1,16,2
4319,2,24,29,4,1,10,2
7048,2,24,29,4,1,1,2
7046,2,23,28,4,1,7,2
4324,2,25,30,4,1,5,2
277019,2,5,10,4,3,6,2
277016,2,7,12,4,3,5,2
277018,2,6,11,4,3,10,2
277021,2,6,11,4,3,8,2
277048,2,30,35,4,3,1,2
277020,2,7,12,4,3,7,2
277049,2,30,35,4,3,3,2
277017,2,5,10,4,3,9,2
277037,2,5,10,4,1,6,2
277054,2,30,35,4,1,1,2
277035,2,5,10,4,1,9,2
277055,2,30,35,4,1,3,2
277036,2,6,11,4,1,10,2
277038,2,7,12,4,1,7,2
277039,2,6,11,4,1,8,2
277034,2,7,12,4,1,5,2
277029,2,5,10,4,2,9,2
277052,2,30,35,4,2,1,2
277053,2,30,35,4,2,3,2
277033,2,6,11,4,2,8,2
277028,2,7,12,4,2,5,2
277030,2,6,11,4,2,10,2
277032,2,7,12,4,2,7,2
277031,2,5,10,4,2,6,2
1706,,,36,15,,,,,,,10
21168,1,,20,15,2,,3
7007,1,,1,12,,,1
8646,1,,1,12,,,1
260212,3,,56,4,1,1,1
271893,,,1,15,,,,,,,10
21670,4,60,76,4,,12,1
273296,1,,1,12,,,4
274413,1,,1,12,,,4
21813,1,1,1,15,,,1
11955,1,,48,15,,,4
269944,1,,60,12,,,4
21041,1,,1,12,,,1
1191,1,,8,,8,,1
202251,1,,8,,8,,1
23215,1,1,1,,8,,1,,,,20
20603,1,,1,15,,,1
259268,1,1,1,12,,,4
3960,1,,1,12,,,4
250618,3,58,63,2,13,13,2
11141,1,,1,12,,,4
13935,1,45,55,,5,,,,,,20
6215,2,,13,2,10,17,1
4025,,40,45,2,2,15
257343,2,,13,2,10,17,1
2946,1,3,8,2,16,25
13819,,54,59,2,1,17
223333,2,,50,12,,,1
3906,1,,1,12,,,4,,,,20
4524,1,,1,12,,,4
213528,1,1,40,15,,,1
7227,1,,1,,8,,4
12301,1,,1,13,,,4
18585,3,,35,4,,11,1
22725,3,,70,4,,11,1
19434,4,60,70,4,,11,1
21182,3,,66,4,,11,1
21179,3,,62,4,,11,1
6678,2,,28,4,,11,1
19403,4,60,75,4,,11,1
21526,4,60,77,4,,11,1
22681,3,,66,4,,11,1
22961,4,60,83,4,,11,1
22680,3,,66,4,,11,1
19138,4,60,78,4,,11,1
288929,4,1,10,4,,11,1
20721,3,60,65,4,,11,2
9642,2,,50,4,,11,1
23031,4,60,83,4,,11,1
3760,2,,32,4,,11,1
17000,2,,62,4,,11,1
22939,4,60,83,4,,11,1
21408,4,60,65,4,,11,1,1024
23038,4,60,85,4,,11,1
21414,4,60,65,4,,11,1,128
21405,4,60,65,4,,11,1,8
1193,1,12,17,4,6,14
17187,1,9,14,4,6,14
10405,1,17,22,4,2,3
263421,1,,7,4,2,5,1
3604,2,,25,11,3,18,1
11843,1,,1,12,,,4
253247,1,,1,12,,,4
21986,1,,1,12,,,1
286011,1,1,1,12,,,4
5420,2,,14,4,1,5,1
4264,2,35,40,4,2,6,2
18948,3,27,32,4,2,9,2
4687,1,9,14,4,1,6
3644,1,7,12,4,1,9
4686,1,7,12,4,1,16
4254,2,25,30,4,2,10,2
5739,2,33,38,4,2,5,2
7916,2,31,36,4,3,8,2
7914,2,27,32,4,3,5,2
7917,2,32,37,4,3,10,2
7915,2,30,35,4,3,1,2
7913,2,27,32,4,3,3,2
5963,2,29,34,4,2,7,2
2578,2,9,14,4,1,5,2
5964,2,30,35,4,2,3,2
4457,1,25,35,,5,,,,,,20
21664,4,60,77,4,,2,1
6555,1,9,14,4,1,16
260348,1,1,1,15,,,1
260349,1,1,1,15,,,1
260350,1,1,1,15,,,1
260351,1,1,1,15,,,1
260357,1,1,1,15,,,1
260352,1,1,1,15,,,1
260353,1,1,1,15,,,1
260354,1,1,1,15,,,1
260356,1,1,1,15,,,1
260358,1,1,1,15,,,1
11889,2,,50,4,4,3,1
5343,2,,18,4,1,16,1
9599,2,,10,4,3,7,1
10656,1,,5,4,3,5,1
5316,2,,25,4,2,5,1
274417,3,53,58,4,,23,1
268677,1,1,60,12,,,4
274373,1,,55,12,,,4
262801,2,,60,1,,18,1
275293,2,,58,2,4,21,1
260179,2,,52,4,2,6,1
268052,1,1,1,12,,,1
5084,1,,1,12,,,4
6801,2,,40,4,1,20,1
2548,1,,1,12,,,4
15044,1,,1,12,,,4
3085,1,,1,12,,,4
2666,1,,1,12,,,4
6194,2,,32,2,,21,1
274744,3,20,25,2,4,21,1
274021,3,1,1,4,5,1,1
281036,1,1,1,12,,,4
5691,1,,1,12,,,4
6781,1,,1,,8,,4
275482,1,,1,12,,,4
6746,2,,40,4,6,14,1
22734,5,,1,12,,,4
5319,1,15,20,4,2,3
279981,1,,4,,8,,,,185,1,20
8394,1,1,1,12,,,,,,,20
11387,,,1,15,,,,,,,5
11385,,,1,15,,,,,,,20
11388,,,1,15,,,,,,,5
213165,1,,25,5,,,1
22296,1,,1,15,3
242224,1,1,1,12,,,4
1194,1,1,4,2,8,17
9607,2,,25,4,6,14,1,2
11395,,,1,15,,,,,,,10
250067,1,45,55,,5,,,,,,20
11394,,,1,15,,,,,,,10
6929,1,,1,,8,,4
5437,1,,1,12,,,4,,,,20
2210,,1,2,4,6,14
6356,1,,8,15
11847,1,,5,4,1,16,1
16882,1,,20,15,,,,,,,,1
2371,1,5,10,4,2,6
2373,1,5,10,4,2,8
2374,1,5,10,4,2,9
2375,1,5,10,4,2,10
2370,1,5,10,4,2,5
2372,1,5,10,4,2,7
1814,,14,19,2,5,17
269757,1,,60,12,,,4,,,,15
926,1,20,25,2,1,17
3279,1,7,12,4,3,8
3280,1,4,9,4,3,9
4668,1,4,9,4,1,16
4669,1,5,10,4,3,6
3281,1,6,11,4,3,10
6526,1,32,37,4,2,5
19526,3,58,63,4,1,16,1
19527,3,48,53,4,1,16,1
19528,3,38,43,4,1,16,1
19529,3,28,33,4,1,16,1
20427,3,18,23,4,1,16,1
3650,1,4,9,4,6,14
2527,1,31,36,2,10,17
20131,1,,20,4,,19,1
208843,1,1,1,,8,,1,1
4849,1,,1,12,,,4,,,,20
4848,1,,1,12,,,4,,,,20
11858,2,,45,4,1,16,1
15224,2,20,25,2,4,13,2
3014,1,,1,12,,,4,,,,20
4920,1,,5,4,1,16,1
4917,1,,5,4,3,7,1
2361,1,1,2,2,5,17
4914,1,,5,4,2,10,1
249425,2,,45,7,7,,,,,,20
208800,1,,10,5,,,1
270338,1,,60,12,,,4
12815,1,,1,12,,,4
14088,1,3,8,4,1,16
14093,1,4,9,4,1,6
14087,1,3,8,4,1,9
14089,1,5,10,4,1,10
15969,2,5,10,4,,23,2
14086,1,5,10,4,1,8
22150,3,,63,4,,2,1
22149,3,,63,4,,2,1
5506,,,1,15,,,,,,,5
16166,1,1,5,,5,,,,,,20
262818,1,,1,12,,,4,,,,30
4795,2,20,25,4,2,9,2
250074,1,25,35,,5,,,,,,20
250070,1,45,55,,5,,,,,,20
4821,2,18,23,4,6,14,2
11409,,,1,15,,,,,,,10
281539,2,,59,4,1,1,1,,,,20
3702,,,1,15,,,,,,,10
11408,,,1,15,,,,,,,10
3173,1,,11,7,8,,,,,,20
274419,3,53,58,2,6,17,1
6185,1,,5,4,1,16,1
2025,1,15,20,2,1,17
268632,1,,1,12,,,4,,,,15
15783,2,,60,2,15,13,1
6722,2,,30,4,3,9,1
22010,3,,65,4,3,6,1
22011,3,,65,4,3,9,1
22061,4,,60,4,3,8,1
22013,4,,60,4,3,1,1
5355,2,,28,4,2,6,1
22015,4,,55,4,3,10,1
22016,3,,65,4,3,3,1
22017,3,,66,4,3,7,1
22060,4,,60,4,3,5,1
19228,4,1,1,12
235278,4,1,1,15
11907,2,,55,2,1,17,1
11906,2,,55,2,4,21,1
15782,2,,60,2,7,13,1
1417,,3,8,2,1,17
3190,1,3,8,2,5,17
3422,1,,30,4,,23
2888,1,1,10,,5,,,,,,20
3565,2,,20,4,1,10,1
4510,1,,1,12,,,4
16408,2,23,23,12,,,1
270090,2,,44,4,1,7,1
5861,1,,1,12,,,4
263973,1,1,1,12,,,1
11910,2,,55,4,4,7,1
277239,2,40,45,4,4,10,1
4650,1,,1,12,,,4
3711,1,,1,12
11120,2,,55,2,4,21,1
5850,1,,1,12,,,4
18635,1,35,45,,5,,,,,,20
3631,1,,1,12,,,4
10682,1,,1,12,,,4
263405,2,,15,4,2,6,1
4131,2,,44,4,2,6,1
22518,4,60,88,4,1,6,1
21994,3,,65,4,4,6,1
21586,4,60,88,4,2,6,1
20216,3,,70,4,2,6,1
260196,2,,55,4,2,6,1
20215,3,,70,4,3,6,1
20213,3,,70,4,4,6,1
18405,4,57,62,4,1,6,2
21312,2,,48,4,3,6,1
21606,4,60,81,4,4,6,1
1154,1,,14,4,3,6,1
7107,2,,33,4,3,6,1
20217,3,,70,4,1,6,1
4882,1,,1,13
270151,1,,1,12,,,4
18608,4,60,75,2,10,17,1,16
260244,2,1,1,12,,,4
280311,2,40,45,4,2,1,1,,202,200
2211,,1,4,4,6,14
5370,,,1,15,,,,,,,5
35,1,1,2,2,10,17
272976,,,1,15,,,,,,,5
3255,1,,1,12,,,4
259891,2,,48,2,3,26,2
981,1,,1,12,,,4
19578,4,60,65,4,4,9,1
19580,4,50,55,4,4,9,1
19581,4,40,45,4,4,9,1
16192,1,,1,12,,,4
3251,1,,1,12,,,1
3250,1,,1,12,,,4
209845,1,,25,5,,,1
276887,2,1,24,2,5,17,1
243299,1,,1,15,,,1
22249,2,,65,1,3,18,2
268647,1,1,1,12,,,1
3730,1,,21,7,8,,,,,,20
3726,1,5,15,,5,,,,,,20
7945,2,41,46,2,4,13,2
4380,1,,33,,,,,,202,140,10
3848,2,15,20,2,15,13,2
4394,1,,43,,,,,,202,190,10
6367,1,25,30,2,20,17,,,356,100
12251,2,32,37,2,10,17,2
8216,2,43,48,4,1,16,2
8201,2,39,44,4,2,1,2
8202,2,42,47,4,2,7,2
8200,2,38,43,4,2,20,2
6927,1,,1,,8,,4
7973,1,,40,7,11
12345,1,,1,12,,,4
12770,1,,1,12,,,4
12652,1,,1,12,,,4
275612,3,53,58,4,2,8,2
275610,3,53,58,4,2,10,2
275611,3,53,58,4,2,6,2
4563,1,4,9,2,4,21
5275,2,,15,4,2,6,1
22519,4,60,88,4,1,9,1
22095,3,,65,4,3,9,1
18563,5,,70,15,,,1,15
18564,5,,70,15,,,1,15
7376,1,,1,12,,,4
7347,1,,1,12,,,4
12522,2,,15,4,2,10,1
7346,1,,1,12,,,4
7345,1,,1,12,,,4
7343,1,,1,12,,,4
232324,3,,1,13,,,1
241190,2,1,1,15,,,1
276275,3,1,1,15,2,,1,,,,,,1299341
18283,3,50,60,,14,,,,,,5
3024,1,21,26,2,3,26
3025,1,31,36,2,3,26
19166,4,60,66,2,15,13,2
18243,4,40,40,15,5,,1,,,1,,,22719
11752,1,,1,12,,,1,,,,5
2788,1,,1,12,,,4
254043,3,40,45,4,1,6,1
20647,2,,59,2,15,21,1
11754,2,,1,12,,,,,,,20
10575,1,,1,15,,,1,,,,10
15416,1,,55,7,6,,,,,,20
16984,4,56,61,4,3,8,2
15050,3,53,58,4,3,5,2
252605,4,56,61,4,3,1,2
15052,3,57,62,4,3,7,2
15051,3,55,60,4,3,3,2
16786,1,,1,12,,,4,,,,20
4612,1,,1,12,,,4,,,,20
2325,1,,40,7,11,,,,,,20
3406,1,,1,12,,,4
254101,3,50,55,4,1,10,1
22194,4,60,70,4,3,10,2
254027,3,35,40,4,1,10,1
10360,1,,30,15,2,,,,,,,,10714
3541,1,1,1,4,2,8
3545,1,1,1,4,2,9
3537,1,1,1,4,2,5
18629,1,,1,12,,,1
13468,2,,60,7,9,,,,,,20
10026,2,41,46,4,1,8,2
10003,2,38,43,4,1,10,2
10024,2,41,46,4,1,1,2
9999,2,36,41,4,1,7,2
10001,2,37,42,4,1,20,2
10027,2,41,46,4,1,3,2
9998,2,36,41,4,1,5,2
18157,2,,1,12,,,4
3522,1,1,1,4,3,5
3526,1,1,1,4,3,10
3529,1,1,1,4,3,1
7971,2,,40,7,11,,,,,,20
21176,5,60,60,15,,,1
13328,4,60,60,15,5,,3,,,1,,,17461
3420,1,,40,4,,23
254113,3,50,55,4,1,8,1
5765,1,,25,1,,18
276063,3,40,40,15,5,,3,,,1,,,1298496
254007,3,30,35,4,1,8,1
2411,3,40,40,15,5,,3,,,1,,,470
21223,,,60,15,,,,,,,10
4336,1,,40,4,,4
276561,1,,1,12,,,1
6834,1,,1,4,1,5
6835,1,,23,4,5,7
9262,1,,40,7,11,,,,,,20
254087,3,47,52,4,1,6,1
18247,4,40,40,15,5,,1,,,1,,,22718
18244,4,40,40,15,5,,1,,,1,,,22720
18241,4,40,40,15,5,,1,,,1,,,22717
4511,2,,40,2,4,21,1
6092,2,,18,4,2,8,1
270094,2,,45,4,2,8,1
7283,2,15,20,4,1,16,2
1302,2,,18,4,2,10,1
7286,1,,1,7,6,,,,,,20
252424,3,10,15,4,2,8,1
20575,2,15,20,4,2,5,2
5239,1,41,46,2,19,26
5919,1,,1,12,,,4
6058,1,,5,4,2,6,1
3163,1,,1,12,,,4,,,,20
2236,3,20,25,2,15,13,2
211845,2,,25,7,11,,,,,,20
19167,4,60,66,2,6,17,2
19168,4,60,70,2,7,13,2
18987,1,55,55,12,,,1
4615,1,,1,12,,,4
273050,1,,1,15,,,,,,,250
276893,1,1,1,12,,,4
6370,1,,15,7,11,,,,,,20
208205,1,1,1,15,,,1,8
22138,1,,1,12,,,4,,,,50
221319,1,1,50,,8,,1
11467,1,,1,12,,,4,,,,50
1445,1,18,23,4,3,3
280839,1,,1,12,,,4,,,,10
5956,1,1,1,2,14,21
271622,2,1,1,15,4,,1,,164,300
270878,2,1,1,15,4,,1
274725,1,,1,12,,,4,,,,20
273772,1,,1,12,,,4,,,,20
270093,2,,45,4,1,1,1
270092,2,,45,2,7,13,1
4138,2,,45,4,3,5,1
12341,1,,1,12,,,4
12342,1,,1,12,,,4
12343,1,,1,12,,,4
4763,2,4,9,2,2,15,2
281628,3,,52,2,7,13,1,2
7298,2,,13,2,15,13,1,8
21395,4,60,70,2,7,21,1,2
275635,1,,1,12,,,4
271796,2,35,38,2,7,13,1
21413,4,60,70,2,7,21,1,128
14550,4,44,49,4,2,9,2
276340,2,,60,4,2,7,1
271425,1,,1,12,,,4,,,,20
276102,2,,42,2,8,17,1
20368,3,60,60,2,2,15,1
24071,3,,69,2,15,13
10648,1,,40,7,11,,,,,,10
8392,1,1,1,12,,,,,,,20
6798,2,,37,2,3,26,1
17111,4,60,68,4,,2,1
11193,2,,57,4,2,5,1
12777,3,51,56,2,7,13,2
2324,1,,5,7,11,,,,,,20
281303,2,,44,4,3,5,1
12769,3,49,54,2,1,17,2
6738,2,,35,2,,21,1
4938,1,,11,2,10,17,1
17404,1,5,15,,5,,,,,,20
18792,1,,1,12,,,4
272407,3,60,65,4,,11,1
4817,2,17,22,2,8,17,2
250592,2,54,59,4,4,6,2
250587,2,47,52,4,4,8,2
250590,2,52,57,4,4,9,2
250594,2,56,61,4,4,5,2
250588,2,49,54,4,4,10,2
250593,2,55,60,4,4,1,2
250591,2,54,59,4,4,7,2
250586,2,47,52,4,4,3,2
21273,4,60,79,2,10,17,1
21275,4,60,79,2,10,17,1
21269,4,60,79,4,6,14,1
21272,4,60,79,2,3,26,1
21244,4,60,79,2,15,13,1
21242,4,60,79,2,,13,1
21268,4,60,79,2,4,13,1
2921,1,10,15,4,,12,,16
13810,1,45,55,,5,,1,,,,20
13813,1,45,55,,8,,1,,,,20
23123,2,50,55,,8,,1,,,,20
7959,3,45,50,2,6,17,2
15708,2,,58,4,2,10,1
5530,1,,34,15,,,,,,,20
8839,1,,47,7,9,,,,,,20
15862,2,,54,2,,13,1
18154,1,,1,,8
6646,1,5,15,15,4,,,,,,20
6643,2,,5,15,4,,1
6647,2,,25,15,4,,1
21163,2,,25,15,4,,1
21243,2,,45,15,4,,1
6644,1,1,5,15,4,,,,,,20
8366,2,,35,15,4,,1
6645,2,,15,15,4,,1
21162,2,,15,15,4,,1
13881,2,,45,15,4,,1
21164,2,,35,15,4,,1
13891,2,,55,15,4,,1
3989,,37,42,4,6,14
11503,1,,1,12,,,4,,,,20
268705,1,1,1,12,,,1
16531,3,58,63,4,3,8,1,4
16530,3,58,63,4,3,10,1,4
22843,3,60,66,4,3,8,1,4
22862,3,60,66,4,3,10,1,4
16494,3,58,63,4,2,8,1,1024
16496,3,58,63,4,2,10,1,1024
22863,3,60,66,4,2,10,1,1024
22852,3,60,66,4,2,8,1,1024
17576,3,58,63,4,1,8,1,256
17577,3,58,63,4,1,10,1,256
22865,3,60,66,4,1,10,1,256
22855,3,60,66,4,1,8,1,256
22864,3,60,66,4,2,10,1,8
16498,3,58,63,4,2,8,1,8
16499,3,58,63,4,2,10,1,8
22856,3,60,66,4,2,8,1,8
22857,3,60,66,4,3,8,1,64
16519,3,58,63,4,3,10,1,64
22867,3,60,66,4,3,10,1,64
16518,3,58,63,4,3,8,1,64
16343,1,40,40,15,,,1,,,1,,,6654
16509,3,58,63,4,4,8,1,1
22868,3,60,66,4,4,10,1,1
16510,3,58,63,4,4,10,1,1
22858,3,60,66,4,4,8,1,1
17616,3,58,63,4,1,8,1,16
17617,3,58,63,4,1,10,1,16
22869,3,60,66,4,1,10,1,16
22859,3,60,66,4,1,8,1,16
16485,3,58,63,4,1,8,1,128
16487,3,58,63,4,1,10,1,128
22870,3,60,66,4,1,10,1,128
22860,3,60,66,4,1,8,1,128
217719,1,,1,15,,,1
5402,1,,1,12
5400,1,,1,12
12938,1,,60,12,,,1,,,,20
285949,1,,1,12,,,4
13523,1,,1,12,,,1
20025,1,,1,12,,,4
5401,1,,1,12
5403,1,,1,12
16663,1,,1,12,,,4
210966,1,1,1,12,,,4,,,,10
231841,4,60,79,12,,,1,2
232312,4,60,79,12,,,1,2
11382,2,,50,7,11,,,,,,20
18595,2,,1,,8,,1
274028,1,,1,12,,,4,,,,20
13140,1,49,49,12,,,1
18023,3,54,59,4,,2,2
3220,1,5,15,,5,,,,,,20
19727,3,,60,7,9,,1
5075,1,,1,12,,,,,,,10
12848,1,,1,12,,,1
12795,3,55,60,2,13,21,1
19688,3,60,65,4,2,5,2
19689,3,60,65,4,2,3,2
253596,1,,1,12,,,4,,,,10
251522,1,,1,12,,,4
251270,1,15,1,12,,,4
4508,2,,42,4,3,5,1
11469,2,,47,4,1,9,1
13546,1,25,35,,5,,,,,,20
4135,2,,35,4,,11,1
22434,1,,1,15,,,4,,,,10
270083,2,,42,4,2,7,1
5204,1,,1,12,,,4,,,,20
256045,,,1,15,,,,,,,5
16190,1,,1,12,,,4
4965,1,,10,2,,21,1
268535,1,16,1,12,,,1
268540,1,,1,12,,,4,,,,20
270108,2,,50,2,5,17,1
22094,1,,1,12,,,4,,,,25
22192,1,,60,,8,,1,,,,5
22193,1,,60,,8,,1,,,,5
275043,3,,45,4,,11,1
236631,1,,1,12,,,4
11316,1,,1,12,,,4,,,,20
11315,1,,1,12,,,1,,,,100
11320,1,,1,12,,,4
12185,3,,60,4,5,1,1
22744,2,1,1,4,5,8,1
3920,1,,1,12,,,4
3921,1,,1,12,,,4
22745,2,1,1,4,5,7,1
22743,2,1,1,4,5,6,1
22742,2,1,1,4,5,5,1
19706,2,,1,12,,,,,,,250
1519,1,,1,12,,,4,,,,20
6850,1,,1,12,,,4,,,,20
3901,1,,1,12,,,4,,,,20
19107,3,,63,2,18,26,1
20610,1,,1,15,,,4,,,,20
274944,2,,40,2,6,17,1
19690,3,60,65,4,3,5,2
19692,3,60,65,4,3,10,2
19691,3,60,65,4,3,3,2
15490,1,9,14,4,1,16
15496,1,16,21,4,3,3
275044,3,,45,4,,11,1
7668,1,,1,15,,,1
3225,2,6,11,2,15,13,2
270107,2,,50,2,2,15,1
4495,1,,1,12,,,4,,,,20
6928,1,,1,12,,,4
3689,1,,1,12,,,4
3688,1,,1,12,,,4
3744,1,,1,12,,,4
3690,1,,1,12,,,4
3691,1,,1,12,,,4
277128,1,,10,12,,,4
20614,1,,1,15,,,4,,,,20
19726,2,,60,7,9,,,,,,20
19684,3,60,65,4,1,8,2
19999,3,60,65,4,1,1,2,,202,300
19683,3,60,65,4,1,7,2
19998,3,60,65,4,2,1,2,,202,300
19682,3,60,65,4,1,5,2
15982,2,46,51,4,,23,2
6298,,,1,15,,,,,,,20
2940,,,1,15,,,,,,,5
3915,1,,1,12,,,4,,,,20
265141,1,,1,12,,,4,,,,10
4876,,,1,15,,,,,,,5
271745,1,,1,15,,,1
219918,1,,1,12,,,4,2
219929,1,,1,12,,,4
219930,1,44,1,12,,,1
254871,1,,1,12,,,4
273658,1,23,23,15,4,,1
273659,1,1,1,12,,,4
269739,,,1,15,,,,,,,10
286405,1,1,1,,8,,,,,,20
271802,3,35,42,2,4,13,1
1823,,17,22,2,4,21
22281,1,,1,4,,20,1
15415,1,,50,7,6,,,,,,20
15048,3,52,57,4,3,5,2
252604,4,56,61,4,3,1,2
20295,3,55,60,4,3,7,2
15049,3,54,59,4,3,3,2
6260,1,,10,7,11,,,,,,20
9312,1,,20,,8,,,,,,5
288336,1,,20,,8,,,,,,5
7942,2,39,44,2,,13,2
19708,3,58,61,12,,,,,,,250
856,1,,15,1,,18
6242,2,9,14,4,1,20,2
2577,1,,10,4,,4
6240,2,7,12,4,1,5,2
8595,3,40,40,15,5,,3,,,1,,,10969
18155,2,,1,12,,,4
20371,1,,20,15,,,,,,,,,24696
6263,2,15,20,4,1,20,2
4611,1,,1,7,11,,,,,,20
11184,1,,1,12,,,,,,,100
9282,1,,1,12,,,4
21218,3,60,60,15,5,,1,,,,,,25953
5044,1,,5,,8
17302,1,,5,,8
5048,1,,5,,8,,,,,,10
17303,1,,5,,8,,,,,,10
21571,1,,1,15,3,,,,,,20
17962,2,,1,15
12361,2,,55,7,11,,,,,,20
21137,4,,1,12,,,4
13332,3,40,40,15,5,,3,,,1,,,17463
8626,1,,10,4,,23
252480,2,53,58,4,2,5,2
252481,2,54,59,4,2,6,2
252559,2,55,60,4,2,9,2
252546,2,48,53,4,2,10,2
252482,2,56,61,4,2,1,2
252478,2,51,56,4,2,7,2
252467,2,47,52,4,2,8,2
252554,2,52,57,4,2,3,2
20607,1,,1,15,,,4,,,,10
12524,1,,1,12,,,4
12558,1,52,52,12,,,1
5876,1,,1,12,,,4,,,,20
273112,2,,60,9,6,,,,171,300,,,1263078
273117,2,,60,9,3,,,,202,300,,,1263083
273086,2,,25,9,4,,,,164,140,,,1263041
273116,2,,60,9,8,,,,333,300,,,1263082
273103,2,,25,9,8,,,,333,140,,,1263056
273102,2,,25,9,5,,,,185,140,,,1262978
273101,2,,40,9,5,,,,185,200,,,1291341
273085,2,,25,9,6,,,,171,140,,,1263005
273098,2,,25,9,,,,,393,140,,,1262985
273119,2,,60,9,9,,,,356,300,,,1262998
273141,2,,25,9,9,,,,356,140,,,1262990
273106,2,,25,9,,,,,182,140,,,1262980
273115,2,,60,9,5,,,,185,300,,,1263067
273087,2,,25,9,5,,,,185,90,,,1283400
273124,2,,60,9,2,,,,197,300,,,1263080
273113,2,,60,9,4,,,,164,300,,,1263073
273122,2,,60,9,,,,,186,300,,,1263071
273118,2,,60,9,7,,,,129,300,,,1263001
273092,2,,25,9,3,,,,202,140,,,1263034
273097,2,,25,9,,,,,186,140,,,1262975
273120,2,,60,9,,,,,182,300,,,1263070
273121,2,,60,9,1,,,,165,300,,,1263079
273099,2,,25,9,2,,,,197,140,,,1263032
273096,2,,25,9,1,,,,165,140,,,1263031
273105,2,,25,9,7,,,,129,140,,,1262996
273109,2,,60,9,,,,,393,300,,,1262982
22144,1,,1,15,3,,,,,,20
12225,1,,10,2,20,17,1,,356,1
275439,2,,57,2,2,15,1
1811,,12,17,2,8,17
4021,,41,46,2,4,21
4824,2,22,27,2,,21,2
2547,1,,5,4,3,10,1
5314,2,,20,4,1,16,1
3172,1,,10,7,8,,,,,,20
2677,1,,14,7,8,,,,,,20
20516,1,,55,,5,,1,,,,5
7095,1,4,9,4,1,8
5206,1,,12,,8,,,,,,10
5525,1,1,10,,5,,,,,,20
250616,2,52,57,2,15,13,2
3426,1,,30,4,,4
7272,1,,1,12,,,4
2996,1,,10,7,5,,,,,,20
4339,1,,45,7,5,,,,,,20
14048,1,,55,7,5,,,,,,20
4305,1,,35,7,5,,,,,,20
2997,1,,25,7,5,,,,,,20
11368,1,,1,12,,,4
5940,1,,12,4,6,14,1
13159,1,,1,12,,,,,,,20
22526,1,,1,12,,,,,,,250
268815,,,1,15,,,,,,,5
20864,2,,1,12,,,,,,,250
3431,2,,25,4,2,5,1
3320,1,4,9,4,1,6
15986,2,55,60,4,,23,2
3440,2,,13,2,5,17,1
3570,2,,16,2,4,21,1
4649,1,,1,12,,,4
273292,1,,1,12,,,4
273290,1,,1,12,,,4
273291,1,,1,12,,,4
22483,4,60,88,4,2,9,1
22476,4,60,92,4,2,5,1
22481,4,60,88,4,2,10,1
22478,4,60,88,4,2,1,1
22477,4,60,88,4,2,7,1
22479,4,60,86,4,2,3,1
23060,4,60,92,4,,11,1,8
22480,4,60,86,4,2,8,1
22482,4,60,88,4,2,6,1
279935,1,,1,12,,,4
279936,1,,5,1,,18,1
2161,1,,1,12,,,4
4223,1,36,36,9,,,,1536,,,,,776
8760,1,26,26,9,,,,1536,,,,,2893
11169,1,,1,12,,,4
1332,1,14,14,9,,,,1536,,,,,2893
191611,4,60,60,12,,,1
191609,3,60,60,12,,,1
191550,1,60,60,12,,,1
191666,3,60,60,12,,,1
191606,2,60,60,12,,,1
191610,3,60,60,12,,,1
191608,3,60,60,12,,,1
191613,4,60,60,12,,,1
191605,2,60,60,12,,,1
191612,4,60,60,12,,,1
191607,3,60,60,12,,,1
191614,4,60,60,12,,,1
191664,3,60,60,12,,,1
1339,1,8,8,9,,,,1536,,,,,339
5147,1,18,18,9,,,,1536,,,,,1062
4225,1,28,28,9,,,,1536,,,,,5195
8900,1,38,38,9,,,,1536,,,,,5196
8773,1,48,48,9,,,,1536,,,,,9852
8795,1,58,58,9,,,,1536,,,,,9853
1328,1,18,18,9,,,,1536,,,,,770
8764,1,30,30,9,,,,1536,,,,,778
8779,1,42,42,9,,,,1536
8790,1,54,54,9,,,,1536,,,,,770
24101,3,60,60,9,,,,1536,,,,,31018
8745,1,8,8,9,,,,1536,,,,,5186
5145,1,8,8,9,,,,1536,,,,,5186
5150,1,14,14,9,,,,1536,,,,,5187
5152,1,20,20,9,,,,1536,,,,,5188
8783,1,50,50,9,,,,1536,,,,,6778
5160,1,26,26,9,,,,1536,,,,,5189
4230,1,32,32,9,,,,1536,,,,,6778
8774,1,38,38,9,,,,1536,,,,,6778
8901,1,44,44,9,,,,1536,,,,,6778
8794,1,56,56,9,,,,1536,,,,,6778
21294,3,60,60,9,,,,1536,,,,,25297
18261,1,,1,12,,,4
8743,1,1,1,9,,,,1536,,,,,1126
5155,1,10,10,9,,,,1536,,,,,5232
5163,1,20,20,9,,,,1536,,,,,6756
5153,1,30,30,9,,,,1536,,,,,5234
8902,1,40,40,9,,,,1536,,,,,5234
8776,1,50,50,9,,,,1536,,,,,5234
8799,1,60,60,9,,,,1536,,,,,5234
1341,1,4,4,9,,,,1536,,,,,8921
1886,1,10,10,9,,,,1536,,,,,8924
1882,1,16,16,9,,,,1536,,,,,8925
4228,1,22,22,9,,,,1536,,,,,8926
8777,1,52,52,9,,,,1536,,,,,8926
8763,1,28,28,9,,,,1536,,,,,8926
8770,1,34,34,9,,,,1536,,,,,8926
8903,1,40,40,9,,,,1536,,,,,8926
8904,1,46,46,9,,,,1536,,,,,8926
8796,1,58,58,9,,,,1536,,,,,8926
5141,1,12,12,9,,,,1536,,,,,8936
8756,1,18,18,9,,,,1536,,,,,8936
8759,1,24,24,9,,,,1536,,,,,8936
8765,1,30,30,9,,,,1536,,,,,8936
8800,1,60,60,9,,,,1536,,,,,8936
8772,1,36,36,9,,,,1536,,,,,8936
8905,1,42,42,9,,,,1536,,,,,8936
8781,1,48,48,9,,,,1536,,,,,8936
8791,1,54,54,9,,,,1536,,,,,8936
5730,1,4,4,9,,,,1536,,,,,774
1334,1,10,10,9,,,,1536,,,,,1058
1877,1,16,16,9,,,,1536,,,,,1430
3088,1,22,22,9,,,,1536,,,,,2090
8785,1,52,52,9,,,,1536,,,,,2090
8762,1,28,28,9,,,,1536,,,,,2090
8771,1,34,34,9,,,,1536,,,,,2090
8778,1,40,40,9,,,,1536,,,,,2090
8906,1,46,46,9,,,,1536,,,,,2090
8797,1,58,58,9,,,,1536,,,,,2090
21296,3,60,60,9,,,,1536,,,,,25299
8758,1,22,22,9,,,,1536
22298,1,,1,15,3
8787,1,22,22,9,,,,1536,,,,,5179
8788,1,38,38,9,,,,1536,,,,,5179
8789,1,54,54,9,,,,1536,,,,,5179
8757,1,20,20,9,,,,1536,,,,,8921
8761,1,26,26,9,,,,1536,,,,,8921
8768,1,34,34,9,,,,1536,,,,,8921
8907,1,42,42,9,,,,1536,,,,,8921
8780,1,50,50,9,,,,1536,,,,,8921
8798,1,58,58,9,,,,1536,,,,,8921
21295,3,60,60,9,,,,1536,,,,,25298
15803,1,,1,12,,,4
5139,1,6,6,9,,,,1536,,,,,467
5148,1,14,14,9,,,,1536,,,,,782
5154,1,24,24,9,,,,1536,,,,,1075
8769,1,34,34,9,,,,1536,,,,,1075
8782,1,44,44,9,,,,1536,,,,,1075
8792,1,54,54,9,,,,1536,,,,,1075
5158,1,30,30,9,,,,1536,,,,,740
8775,1,40,40,9,,,,1536,,,,,740
8786,1,50,50,9,,,,1536,,,,,740
8801,1,60,60,9,,,,1536,,,,,740
8744,1,6,6,9,,,,1536,,,,,5177
5142,1,6,6,9,,,,1536,,,,,5177
5149,1,14,14,9,,,,1536,,,,,5178
5151,1,22,22,9,,,,1536,,,,,5179
5156,1,30,30,9,,,,1536,,,,,5180
4226,1,38,38,9,,,,1536,,,,,6780
8784,1,46,46,9,,,,1536,,,,,6780
8793,1,54,54,9,,,,1536,,,,,6780
17682,3,50,50,9,,,,1536,,,,,21849
17683,3,60,60,9,,,,1536,,,,,21850
2795,1,,1,12,,,4
5352,1,10,20,12,,,1
4122,2,,37,2,4,21,1
17005,2,,27,4,2,5,1
5379,,3,8,2,16,25
7027,2,23,28,4,1,8,2
21600,4,60,81,4,1,8,1
21995,4,,60,4,4,8,1
4325,2,30,35,4,1,8,2
22096,4,,60,4,3,8,1
9658,2,,43,4,1,8,1
270006,2,,17,4,2,8,1
7952,2,,36,4,2,8,1,8
10701,2,,45,4,3,8,1
274748,3,30,35,2,3,26,1
2723,1,1,1,,5,,,,,,20
5440,1,,1,12,,,4
1942,1,,1,12,,,4
274948,2,,42,2,15,21,1
268801,1,,1,12,,,4,,,,20
268825,1,38,1,12,,,1
1451,1,,1,12,,,4
19318,1,55,55,,8,,1,,,,20
273131,2,,60,15,1,,,,,,20
1119,1,,25,,5,,,,,,10
19300,1,35,45,,5,,,,,,20
18779,3,50,60,12
18781,3,50,60,12
18783,3,50,60,12
7500,1,,1,12,,,4
203787,1,1,1,,8
207106,1,1,1,,8,,1
208038,1,1,1,,8,,1
208219,1,1,1,,8,,1
208604,1,1,1,,8,,1
203786,1,1,1,,8
207107,1,1,1,,8,,1
208037,1,1,1,,8,,1
208218,1,1,1,,8,,1
208603,1,1,1,,8,,1
14156,3,,62,1,,18,2
254139,1,,62,1,11,18,2
210763,1,1,1,12,,,1
281927,2,22,27,4,,11,2
12106,2,,60,4,4,5,1
4968,1,,11,4,2,5,1
5351,2,,20,4,,11,1
19697,1,,1,4,,,1
281318,2,,29,4,,23,1
3424,1,,60,4,,23
22206,2,,1,4,,23,1
2562,1,,23,4,,23,1
3423,1,,50,4,,23
263404,2,,13,2,2,15,1
3742,2,,28,2,2,15,1
21812,1,1,1,15,,,1
10695,1,,1,15,,,1
22292,1,,1,15,3
9541,1,,47,15
9539,1,,1,15
220917,1,1,1,12,,,4
22244,2,,30,1,1,18,1,256
9540,1,,1,15
6827,1,,40,15
22291,1,,1,15,3
2220,,18,23,4,6,14
6784,2,,36,4,2,10,1
21604,4,60,81,4,1,9,1
3715,1,,1,12,,,4,,,,20
21584,4,60,88,4,3,9,1
21996,3,,65,4,4,9,1
22667,4,,60,4,1,9,1
4628,1,,1,12,,,4,,,,20
22668,4,,60,4,2,9,1
21594,4,60,88,4,2,9,1
710,1,,14,4,1,9,1
15588,2,,35,4,3,6,1
3303,1,7,12,4,3,9
4680,1,8,13,4,1,16
3304,1,9,14,4,3,10
4681,1,9,14,4,3,6
16873,2,,38,4,2,10,1
275649,2,,59,4,6,14,1
235510,1,1,1,12,,,4
22761,3,60,70,4,2,6,2
22760,3,60,70,4,2,8,2
22759,3,60,70,4,2,1,2
5461,1,,1,12,,,4
5356,2,,27,2,19,26,1
286284,,,1,15,,,,,,,20
20460,1,58,60,15,,,1
20461,1,58,60,15,,,1
20723,2,,62,2,,21,1
15707,2,,58,4,1,6,1
1006,1,,1,12,,,4
250602,2,16,21,2,13,13,2
5941,1,,11,4,3,7,1
257331,1,,10,4,3,9,1
226699,1,,60,12,,,4,,,,20
1182,1,,10,4,3,9,1
5777,1,,5,2,1,17,1
140,1,,1,4,1,8
6125,1,,1,4,,4
252490,3,15,20,4,2,5,1
252428,3,12,17,4,2,6,1
252439,3,17,22,4,2,8,1
252494,3,15,20,4,2,10,1
252512,3,25,30,4,2,1,1
252504,3,20,25,4,2,1,1
252516,3,25,30,4,2,7,1
252500,3,20,25,4,2,7,1
252508,3,22,27,4,2,5,1
139,,1,1,4,1,7
15471,2,,29,4,2,5,1
12051,2,,54,4,3,10,1
22049,1,,1,12,,,1
22050,1,,1,12,,,1
22051,1,,1,12,,,1
22052,1,,1,12,,,1
22056,1,,1,12,,,1
22057,1,,1,12,,,1
22344,1,,1,15,,,1
210186,1,1,25,15,,,1
278119,1,1,5,,5,,,,,,20
263337,2,,13,4,3,10,1
250080,1,5,15,,5,,,,,,20
15404,2,,18,4,3,6,1
21997,4,,60,4,4,5,1
250601,4,56,61,4,4,5,2
13090,3,58,63,4,3,5,1
7081,1,,45,7,10,,,,,,20
11875,2,,54,4,1,9,1
10637,2,,15,4,1,10,1
3738,2,,25,2,10,17,1
15335,2,,14,2,7,13,1
2450,1,,15,7,9,,,,,,20
15823,2,,55,4,3,10,1
1303,2,,20,4,3,10,1
3765,2,,40,4,3,3,1
2424,1,45,50,4,3,6
2426,1,45,50,4,3,8
2427,1,45,50,4,3,9
2428,1,45,50,4,3,10
3894,1,45,50,4,3,1
2425,1,45,50,4,3,7
2423,1,45,50,4,3,5
6532,1,,30,,8,,,,356,100,20
5137,,,1,15,,,,,,,5
15927,2,22,27,4,,23,2
4332,1,,27,4,,4
10499,2,,35,4,1,1,2,,202,175
14103,2,50,55,4,1,16,2
14101,2,49,54,4,1,10,2
14104,2,53,58,4,1,7,2
14100,2,49,54,4,1,20,2
11229,2,,32,4,3,6,1
242270,3,1,1,,8,,1,,333,280
242271,3,1,1,,8,,1,,333,280
242362,3,1,1,,8,,1,,333,280
242269,3,1,1,,8,,1,,333,280
12607,3,,1,7,6,,,,,,20
277206,2,,41,4,1,16,1
9362,2,,31,4,,11,1
20748,1,45,55,,8
12253,2,36,41,4,1,16,2
6826,,,1,15,,,,,,,10
6290,1,1,10,,5,,,,,,20
22228,1,,1,12,,,4
249385,3,55,60,2,19,26,1
20749,1,45,55,,8
278186,1,,60,12,,,4,,,,20
1402,1,2,12,,8
213583,2,1,1,12,,,1,256
206389,2,3,5,4,9,28,1,64,,,,,410093
12104,2,,60,4,2,5,1
270305,1,,1,12,,,4,,,,20
274971,1,25,35,,5,,,,,,20
274941,2,,40,4,1,20,1
4593,1,15,25,,5,,,,,,20
4850,1,,1,12,,,4
4770,1,,1,12,,,4,,,,20
5085,1,,1,12,,,4,,,,20
275833,2,,57,4,1,16,1
274942,2,,40,4,2,5,1
1686,,,1,15,,,,,,,10
4459,,,1,15,,,,,,,10
221324,1,,1,13,,,1
6445,,,1,15,,,,,,,5
274917,1,2,12,,14,,,,,,5
2479,1,1,4,2,1,17
12247,2,27,32,2,15,13,2
3781,,29,34,2,8,17
2520,1,31,36,2,7,21
3378,,16,21,4,1,6
3379,,17,22,4,1,9
1774,,19,24,4,1,16
1775,,20,25,4,1,10
1776,,16,21,4,1,7
1772,,18,23,4,1,8
1777,,17,22,4,1,3
1778,,18,23,4,1,5
16310,1,,1,12,,,4
281272,2,,10,4,3,9,1
11146,1,,1,12,,,4
5566,,,1,15,,,,,,,5
3909,1,,1,12,,,4
3673,,,1,15,,,,,,,100
11384,,,1,15,,,,,,,20
11390,,,1,15,,,,,,,20
6439,,,1,15,,,,,,,5
9719,3,,38,15,4,,,,164,190
4878,,,1,15
3171,,,1,15,,,,,,,5
286010,1,1,1,12,,,4
813,,,1,15,,,,,,,5
273876,2,,13,4,1,10,1
258773,1,,1,12,,,,,,,5
7135,,,1,12,,,,,,,20
1630,,,1,15,,,,,,,5
5446,,,1,15,,,,,,,20
7073,,,1,15,,,,,,,5
282028,1,,1,12,,,4,,,,20
220914,,1,1,15,,,1,1
215441,2,,40,12,,,4
18230,,,1,15,,,,,,,5
16747,,,1,15,,,,,,,20
5376,,,1,15,,,,,,,5
9335,,,1,15,,,,,,,5
11142,1,,1,12,,,4
4867,,,1,15,,,,,,,5
20499,,,55,15,,,,,,,20
4880,,,1,15,,,,,,,5
11111,1,,37,12
268507,1,,1,12,,,4,,,,250
271872,1,,1,12,,,4
6083,1,,1,12,,,4,,,,20
4703,1,,1,12,,,4,,,,20
1222,,,1,15,,,,,,,10
3769,,,1,15,,,,,,,5
243065,2,,1,15,,,1
20763,,,1,15,,,,,,,5
6651,1,7,12,2,4,13
5115,,,1,15,,,,,,,5
221975,2,,40,15,,,1
2849,2,18,23,2,,13,2
2841,1,,20,7,7,,,,,,20
7958,2,22,27,2,1,17,2
250603,2,20,25,2,6,17,2
4753,1,,1,12,,,4,,,,20
4382,1,,29,7,1,,,,,,20
7957,2,21,26,2,8,17,2
19713,3,58,61,12,,,,,,,250
8502,2,,20,15
2848,2,17,22,2,4,13
20861,2,,1,12,,,,,,,250
2850,2,19,24,2,7,13,2
4371,1,,21,7,1,,,,,,20
7956,2,20,25,2,5,17,2
272019,3,,60,12,,,4
277136,2,,1,13,,,1
12283,1,,1,12,,,4,,,,20
275620,3,53,58,4,3,6,2
275619,3,53,58,4,3,10,2
275621,3,53,58,4,3,8,2
210212,1,,1,13,,,1
280794,1,,30,15,2,,,,,,,,1309730
5656,3,40,40,15,5,,3,,,1,,,458
875,1,1,1,15,,,,,,,,,458
15290,3,40,40,15,5,,3,,,1,,,18990
4498,1,,15,1,,18
4343,2,5,10,4,1,7,2
6238,2,5,10,4,1,20,2
4344,1,,7,4,,4
2568,1,3,8,4,1,5
5872,3,40,40,15,5,,3,,,1,,,6899
13333,3,40,40,15,5,,3,,,1,,,17464
10361,1,,30,15,2,,,,,,,,10716
19803,2,,45,15,,,1,,,,20
2453,1,,20,7,9,,,,,,20
9602,2,,10,2,8,17,1
18957,2,,10,2,7,13,1
7129,2,,31,4,3,10,1,1
7133,3,,30,4,3,5,1,1
7130,2,,31,4,3,1,1,1
7132,2,,29,4,3,7,1,1
15464,2,,28,2,5,17,1
274961,2,,39,4,,11,1
253710,1,,1,12,,,4
20770,,,1,15,,,,,,,10
9451,1,15,25,,5,,,,,,20
23164,1,,1,,8,,1,,,,20
14170,1,17,22,4,1,3
208768,1,1,1,15,,,1,8
15912,2,18,23,4,,23,2
22746,2,,1,15,,,1
5311,2,,21,4,2,8,1
6523,1,12,17,4,2,5
1557,2,,20,4,6,14,1
7101,,,1,15,,,,,,,5
1825,,23,28,2,4,21
13821,,52,57,2,5,17
2523,1,30,35,2,1,17
206376,2,3,5,4,9,28,1,64,,,,,410098
4028,1,,1,12,,,4
6193,1,,1,12,,,4
268192,1,,1,12,,,4
268549,1,,1,12,,,4
269997,1,1,1,12,,,4
22284,1,,1,15,3
743,1,,1,12,,,4
3347,1,,1,12,,,4
278080,1,,1,12,,,4
281042,1,,1,15,4,,1,,,,20
7626,1,1,1,12,,,4
20020,1,,1,12,,,4
268536,1,,1,12,,,4,,,,20
278079,1,,1,12,,,4
281041,1,,1,15,4,,1,,,,20
16282,1,,1,,8,,4
269718,1,,1,12,,,4
270339,1,,1,12,,,4
267263,1,1,1,12,,,4
15314,1,,1,,8,,4
16783,1,,1,12,,,4,,,,20
277651,1,,15,15,,,1
13872,1,,1,12,,,4,,,,20
4859,1,,1,12,,,4
6844,1,,1,12,,,4,,,,20
23247,1,,1,15,,,,,,,20
4479,1,25,35,,8,,,,,,10
11751,1,,1,12,,,1,,,,5
223337,2,,50,12,,,1
6436,1,,1,12,,,1
4483,1,,1,13,,,4
259357,1,1,1,15,,,1
4988,2,,50,4,,11,1
4787,,,1,15,,,,,,,5
2617,1,32,37,4,1,20
6845,1,,1,12,,,4,,,,20
5249,2,,40,2,19,26,1
190308,1,,1,12,,,4
272433,3,60,65,4,9,28,1
5210,1,20,25,2,19,26
3499,1,,1,13,,,4
4694,1,17,22,4,3,3
15324,2,51,56,2,3,26,2
4665,1,3,8,4,1,16
3158,1,,12,4,2,9,1
4666,1,4,9,4,2,6
2963,1,4,9,4,2,8
3200,1,3,8,4,2,9
2964,1,5,10,4,2,10
3675,,,1,15,,23,,,,,5
281356,1,,1,15,,,1,,,,5
274418,3,53,58,4,6,14,1
262803,1,,1,12,,,4,,,,8
21611,4,60,81,4,1,9,1
226526,1,1,1,12,,,1
22236,1,,1,,8,,1,,,,20
556,,,1,15,,,,,,,5
3882,,,1,15,,,,,,,10
7847,1,,1,12,,,4,,,,20
1464,,,1,15,,,,,,,5
3404,1,,35,7,8,,,,,,20
9258,1,,1,12,,,1
273883,1,,1,12,,,4
21031,1,45,55,,5,,,,,,20
12384,1,,1,12,,,1
8073,1,1,1,12,,,4
11583,1,,1,12,,,4,,,,10
11584,1,,5,,5,,,,,,20
9758,1,7,12,4,3,6
9759,1,8,13,4,3,8
9760,1,7,12,4,3,9
9761,1,6,11,4,1,16
9762,1,8,13,4,3,10
8179,1,1,6,2,2,15
12263,1,,1,12,,,4
18643,1,,1,12,,,4
9654,2,,50,2,19,26,1
269244,1,,60,12,,,4,,,,5
249874,1,25,35,,5,,,,,,20
3374,,9,14,4,1,6
3375,,7,12,4,1,9
1497,,9,14,4,1,16
1498,,10,15,4,1,10
1499,,6,11,4,1,7
1495,,8,13,4,1,8
1501,,8,13,4,1,5
8723,1,,1,12,,,4
4546,1,,37,,8,,1
22595,1,1,1,15,,,4
4825,2,24,29,2,,13,2
2113,1,,1,12,,,4
3585,2,,22,4,2,5,1
279979,1,,4,,8,,,,393,20,20
19020,1,,1,12,,,4
14650,1,1,1,12,,,4
279978,1,,4,,8,,,,165,20,20
10547,1,,8,2,15,13,1
260623,1,25,35,,5,,,,,,20
3080,1,,1,12,,,4
7807,1,1,5,,5,,,,,,20
20390,1,,55,,8,,1,,,,20
17344,1,1,5,,5,,,,,,20
20389,1,,55,,8,,1,,,,20
5398,1,,5,4,2,7,1
7308,1,,1,12,,,4
3376,,13,18,4,1,6
3377,,14,19,4,1,9
1766,,13,18,4,1,16
1767,,14,19,4,1,10
277977,1,,6,1,,18,1
1768,,15,20,4,1,7
4870,1,,1,12,,,4,,,,20
1764,,12,17,4,1,8
1769,,15,20,4,1,3
1770,,12,17,4,1,5
4124,2,,40,4,2,1,1
21397,4,60,67,4,1,16,1,2
216618,1,1,1,15,,,1
275994,1,1,1,12,,,4
16789,2,,36,2,19,26,1
16788,2,,36,4,6,14,1
3343,1,,15,1,,18,1
270257,2,,15,15,,,1
276694,2,,15,2,3,26,1
3344,2,,15,4,1,6,1
3342,1,,15,4,,4,1
1357,1,10,10,12
5882,1,,1,12,,,4
9249,2,,1,13
209608,1,,1,13,,,1
23083,1,,1,15,2,,,,,,,,28871
20929,4,,1,12,,,1,79
267244,1,1,1,12,,,4
4098,1,45,45,12
21921,1,1,1,15,,,4
21191,1,1,1,15,,,1
22264,1,1,1,15,,,4
19530,3,58,63,4,1,16,1
19531,3,48,53,4,1,16,1
19532,3,38,43,4,1,16,1
19533,3,28,33,4,1,16,1
20428,3,18,23,4,1,16,1
272398,4,60,60,4,2,6,1,1024
281310,2,,30,4,2,7,1
280330,1,1,1,12,,,4
1415,,4,9,2,4,21
239021,1,1,1,9,5,,1,,185,280
12213,1,5,15,,5,,,,,,20
278122,1,45,55,,5,,,,,,20
17118,1,,1,12,,,4
254432,2,1,1,15,,,,,,,100
24281,,,1,15,,,,,,,5
23716,1,,1,4,,12,1
2636,1,,1,12,,,4,,,,20
280390,1,,1,12,,,1
280391,1,,1,12,,,4,,,,20
4610,1,,1,12,,,4,,,,20
18591,1,,1,12,,,4
6812,1,,1,,8,,4
279390,1,,1,12,,,4
22288,1,,1,15,3
2696,1,,1,12,,,4
1941,1,,1,12,,,4
276068,1,1,1,12,,,4
6843,1,,1,12,,,4
3086,1,,1,12,,,4
8491,1,,20,15,2,,,,,,,,10675
8485,1,,20,15,2,,,,,,,,10673
8486,1,,20,15,2,,,,,,,,10674
11903,1,,40,15,2,,3,,,,,,15648
8487,1,,20,15,2,,,,,,,,10676
8490,1,,20,15,2,,,,,,,,10677
8488,1,,20,15,2,,,,,,,,10678
8489,1,,20,15,2,,,,,,,,10679
5329,,,1,15,,,,,,,20
4027,1,,1,12,,,4
5097,1,,1,12,,,4
10592,1,30,40,,2,,,,,,20
10501,2,,44,4,1,1,2,,202,220
5340,2,,15,2,10,17,1
250951,1,45,5,,1,,,,,,20
19140,4,60,71,4,,11,1
288930,4,1,10,4,,11,1
860,1,,13,4,1,8,1
1822,,18,23,2,10,17
17703,1,,1,12,,,4
17702,1,,1,12,,,4
7515,3,,40,4,,23,1,640
9517,3,,40,2,10,17,1,128
11511,1,,1,12,,,4
11887,1,,1,15,,,1
20802,2,,1,12,,,1,,,,20
22251,2,,55,1,2,18,2
20800,2,,1,12,,,1,,,,20
15710,1,,1,12,,,4
15208,1,,1,12,,,4
11516,1,,1,12,,,1,,,,100
20703,3,,63,4,2,7,1
20704,3,,63,4,2,7,1
20701,3,,63,4,3,7,1
20702,3,,63,4,3,7,1
20699,3,,63,4,4,7,1
20700,3,,63,4,4,7,1
20705,3,,63,4,1,7,1
20706,3,,63,4,1,7,1
20707,3,,63,4,1,7,1
20801,2,,1,12,,,1,,,,20
269900,2,1,1,15,4
5030,1,,1,12,,,4,,,,20
6067,1,,1,12,,,4,,,,20
274490,2,35,40,4,2,8,2
271794,2,35,38,2,6,17,1
8587,1,,1,12,,,4,,,,20
10740,2,,53,4,4,7,1
279380,1,,1,12,,,4
3452,2,,22,2,10,17,1
8423,1,,1,,8,,1
6789,2,35,42,4,1,16,1
4692,1,7,12,4,1,16
11856,2,,45,2,15,13,1
278083,1,,1,12,,,4
281044,1,,1,15,4,,1,,,,20
270082,2,,42,4,1,5,1
3445,1,,12,2,15,13,1
3311,1,10,15,4,2,8
4693,1,9,14,4,2,6
3312,1,8,13,4,2,9
269025,2,,1,12,,,1,,,,20
3443,1,,10,2,,21,1
15804,2,,56,4,1,16,1
7907,1,,16,15,,,1
249409,2,,25,7,11,,,,,,20
280544,4,60,60,15,5,,1,,,1,,,1309208
7426,2,25,30,4,,11,2
7427,2,26,31,4,,2,2
9648,2,,48,4,1,16,1
847,1,12,17,4,3,5
1845,1,12,17,4,3,6
849,1,12,17,4,3,8
1846,1,12,17,4,3,9
850,1,12,17,4,3,10
848,1,12,17,4,3,7
4645,1,,1,12,,,4
23125,3,55,60,4,,2,1
270302,1,1,1,12,,,4
18950,1,45,1,12,,,1
23251,3,60,71,4,3,1,1,4
16528,3,58,63,4,3,3,1,4
23252,3,60,71,4,3,3,1,4
23253,3,60,71,4,2,1,1,1024
16503,3,58,63,4,2,1,1,1024
23254,3,60,71,4,2,3,1,1024
16501,3,58,63,4,2,3,1,1024
23255,3,60,71,4,1,1,1,256
17570,3,58,63,4,1,1,1,256
17573,3,58,63,4,1,3,1,256
23256,3,60,71,4,1,3,1,256
16506,3,58,63,4,2,1,1,8
23257,3,60,71,4,2,1,1,8
16507,3,58,63,4,2,3,1,8
23258,3,60,71,4,2,3,1,8
250598,4,56,61,4,4,7,2
23259,3,60,71,4,3,1,1,64
16521,3,58,63,4,3,1,1,64
23260,3,60,71,4,3,3,1,64
16524,3,58,63,4,3,3,1,64
16514,3,58,63,4,4,1,1,1
23244,3,60,71,4,4,1,1,1
16516,3,58,63,4,4,3,1,1
23243,3,60,71,4,4,3,1,1
17610,3,58,63,4,1,1,1,16
23261,3,60,71,4,1,1,1,16
23262,3,60,71,4,1,3,1,16
17613,3,58,63,4,1,3,1,16
23263,3,60,71,4,1,1,1,128
16489,3,58,63,4,1,1,1,128
23264,3,60,71,4,1,3,1,128
16492,3,58,63,4,1,3,1,128
19881,1,,1,12,,,4,,,,20
272406,3,60,65,4,,11,1
271898,1,,1,12,,,4
11860,2,,46,2,19,26,1
250612,2,43,48,2,1,17,2
7249,1,,1,12,,,4,,,,20
5125,,,1,15,,,,,,,5
252575,2,46,51,4,3,6,2
252602,2,56,61,4,3,8,2
252593,2,51,56,4,3,9,2
252596,2,51,56,4,3,10,2
252581,2,48,53,4,3,1,2
252600,2,54,59,4,3,7,2
252583,2,50,55,4,3,3,2
252598,2,52,57,4,3,5,2
1199,1,,8,,8,,1
251723,1,1,1,15,,,1
277665,1,,1,12,,,4,,,,5
216636,1,,1,12,,,1
15472,1,4,9,4,3,6
15474,1,3,8,4,3,9
15473,1,5,10,4,3,8
15475,1,3,8,4,1,16
15476,1,5,10,4,3,10
18749,1,,1,12,,,4,2
276784,1,,1,12,,,4,2
18799,1,,1,12,,,1
15478,1,3,8,4,6,14
4937,1,,9,4,6,14,1
219759,1,,25,12,,,1
21504,4,60,70,4,,2,1
6839,1,,1,12,,,4,,,,20
19127,2,,50,4,2,5,1
205864,1,1,1,15,,,1,2
5092,1,18,23,2,19,26,1
225954,2,1,60,15,,,1,128
5250,2,,28,2,19,26,1
2679,1,1,10,,5,,,,,,20
19222,1,,1,,5,,,,,,10
2778,,8,13,2,3,26
268829,,1,1,4,5,1,1
273636,1,35,45,7,11,,,,356,275
9638,2,,50,4,3,9,1
15702,2,,55,4,,11,1
15703,2,,55,4,1,16,1
4926,1,11,11,12,,,1
4600,1,25,35,,5,,,,,,20
7247,1,,1,15,,,4
20602,1,,1,15,,,1
5655,3,40,40,15,5,,3,,,1,,,6648
6721,2,,24,4,3,5,1
5362,,,1,15,,,,,,,5
208854,2,,10,15,,,1,128
11110,1,,1,15,2,,1,,,,,,13548
10459,1,,1,12,,,4
2476,1,,1,12,,,4,,,,20
10704,2,,46,2,19,26,1
281241,1,,1,12,,,4,,,,20
12434,1,,1,12,,,,,,,20
12623,1,,1,12,,,4,,,,10
12468,,1,53,2,19,26
275711,3,,61,4,1,16,1
205942,1,1,1,,8,,,,,,,,402848
21024,1,,60,7,8,,,,,,20
15423,1,,50,7,6,,,,,,20
15073,2,50,55,4,2,8,2
15074,2,48,53,4,2,10,2
15072,2,51,56,4,2,7,2
15075,2,53,58,4,2,5,2
3169,,,1,15,,,,,,,10
771,,,1,15,,,,,,,5
251927,,,1,15,,,,,,,5
7074,,,1,15,,,,,,,5
4097,,,1,15,,,,,,,10
15798,,,1,15,,,,,,,20
1813,,13,18,2,10,17
3168,,,1,15,,,,,,,5
263184,,,1,15,,,,,,,10
7808,1,1,5,,5,,,,,,20
265750,1,,1,12,,,4
2561,1,,1,12,,,4
18814,4,60,78,4,,2,1
288926,4,1,10,4,,2,1
4112,2,,44,4,,2,1
21505,4,60,70,4,,2,1
11868,2,,53,4,,11,1
276070,1,,1,12,,,4
276886,2,1,24,2,7,21,1
18509,4,57,62,4,1,16,2
19157,4,60,70,4,3,10,2
18182,2,,60,12,,,1
2615,1,24,29,4,1,20
184937,1,,60,,8,,,,,,10
212160,1,,60,,8,,,,,,10
4559,1,,1,12,,,4
3926,1,,1,12,,,4
769,1,,5,7,8,,,,,,20
2085,,,15,15,,,,,,,5
263403,2,,11,4,3,6,1
5328,2,,15,4,3,6,1
23379,2,,58,,8,,1
21989,1,,1,12,,,4
5242,2,,16,2,19,26,1
10044,2,44,49,4,1,8,2
14044,2,50,55,4,1,16,2
14043,2,49,54,4,1,10,2
270118,3,,54,4,1,5,1
12256,2,44,49,4,1,7,2
14045,2,51,56,4,1,7,2
10042,2,40,45,4,1,20,2
14042,2,47,52,4,1,5,2
19432,4,60,75,4,,11,1
22514,4,60,88,4,1,1,1
3864,2,,40,7,11,,,,,,20
271811,3,1,43,4,3,3,1
5526,1,5,15,,5,,,,,,20
250081,1,45,55,,5,,,,,,20
5503,1,,14,7,8,,,,,,20
16971,1,40,45,,5,,,,,,20
15400,1,,14,4,3,9,1
280308,2,30,35,4,3,6,1,,202,175
8683,1,1,1,12,,,1,,,,20
6145,1,,1,12,,,4
3437,1,,8,4,3,6,1
239225,1,,1,12,,,4
206385,2,3,5,4,9,28,1,64,,,,,410107
5690,1,,1,12,,,4
276338,2,,57,2,13,13,1
249697,1,,1,12,,,4
20863,2,,1,12,,,,,,,250
1198,1,10,15,2,8,17
11913,2,,55,4,3,1,1
16891,2,,21,2,7,13,1
4874,,,1,15,,,,,,,5
12642,1,,1,12,,,4
275647,2,,59,2,15,21,1
5218,1,,1,12,,,4
270276,2,,51,4,,12,1
270275,2,,51,4,,12,1
1851,1,,24,,8
16894,2,,21,2,10,17,1
281048,1,1,1,12,,,4
282285,1,1,1,,8,,1
2029,1,15,20,2,,13
5622,2,,22,4,,11,1
250332,1,45,45,,2,,,,,,20
255717,1,,26,7,11,,,,,,20
3521,1,,1,12,,,4
4972,1,,10,4,3,8,1
260184,3,,55,4,4,6,1
6739,2,,29,2,2,15,1
211471,1,,1,13
12349,1,,1,12,,,4
13507,1,1,1,12,,,4
15466,2,,28,4,6,14,1
277233,2,40,45,4,3,7,1
6832,3,,42,4,1,16,1
21583,4,60,88,4,1,16,1
279270,4,60,65,4,1,16,2,1088
14134,3,50,55,4,1,16,2
275050,2,,46,4,1,16,1
277205,3,,35,4,1,16,1
2902,2,,30,4,1,16,1
21710,4,60,88,4,1,16,1
21400,4,60,67,4,1,16,1,64
20073,4,60,65,4,1,16,1
286427,2,,15,4,1,16,1
3511,2,,15,4,1,16,1
21403,4,60,67,4,1,16,1,4
21409,4,60,67,4,1,16,1,1024
21406,4,60,67,4,1,16,1,8
18413,3,57,62,4,1,16,2
274955,2,,42,4,,2,1
2724,1,,1,12,,,4
213709,1,1,1,15,,,1,,,,3
11874,2,,56,4,2,3,1
279275,2,17,1,12,,,1
277001,2,5,10,4,2,6,2
277003,2,6,11,4,2,8,2
276999,2,5,10,4,2,9,2
277000,2,6,11,4,2,10,2
276998,2,7,12,4,2,5,2
277042,2,30,35,4,2,1,2
277043,2,30,35,4,2,3,2
277002,2,7,12,4,2,7,2
276995,2,5,10,4,3,6,2
276992,2,7,12,4,3,5,2
276994,2,6,11,4,3,10,2
276997,2,6,11,4,3,8,2
277040,2,30,35,4,3,1,2
276996,2,7,12,4,3,7,2
277041,2,30,35,4,3,3,2
276993,2,5,10,4,3,9,2
277013,2,5,10,4,1,6,2
277046,2,30,35,4,1,1,2
277011,2,5,10,4,1,9,2
277047,2,30,35,4,1,3,2
277012,2,6,11,4,1,10,2
277014,2,7,12,4,1,7,2
277015,2,6,11,4,1,8,2
277010,2,7,12,4,1,5,2
277005,2,5,10,4,2,9,2
277044,2,30,35,4,2,1,2
277045,2,30,35,4,2,3,2
277009,2,6,11,4,2,8,2
277004,2,7,12,4,2,5,2
277006,2,6,11,4,2,10,2
277008,2,7,12,4,2,7,2
277007,2,5,10,4,2,6,2
13820,,49,54,2,4,21
5869,1,,1,12,,,4
2130,1,1,3,2,4,13
21570,1,,1,15,3
13509,2,55,60,,8,,1
275625,3,53,58,4,4,10,2
275627,3,53,58,4,4,8,2
275626,3,53,58,4,4,6,2
15448,1,,1,12,,,4
3857,1,,30,7,7,,,,,,20
286358,1,1,1,12,,,4
255667,1,1,1,12,,,4,,,,50
4364,1,,15,7,1,,,,,,20
4365,1,,20,,,,,,202,75,20
4096,1,,1,15,,,,,,,10
3478,1,,20,7,7,,,,,,20
2863,1,5,15,,8,,,,,,20
24231,,,1,15,,,,,,,20
2836,1,,15,7,7,,,,,,20
2320,1,,5,7,5,,,,,,20
3240,1,5,15,,8,,,,,,20
17693,1,,1,12,,,4
5302,2,,20,4,6,14,1
17006,2,,27,4,3,7,1
10393,1,,30,15,2,,,,,,,,10688
221547,1,1,43,12,,,4
8976,1,32,32,9,,,,528,,,,,6074
8960,1,14,14,9,,,,528,,,,,6074
18357,3,54,60,12,,,,1
1095,1,18,18,9,,,,528,,,,,527
4282,1,36,36,9,,,,528,,,,,988
4274,1,36,36,9,,,,528
1109,1,30,30,9,,,,528,,,,,605
8955,1,8,8,9,,,,528,,,,,139
8965,1,20,20,9,,,,528,,,,,602
8975,1,30,30,9,,,,528,,,,,1006
8989,1,40,40,9,,,,528,,,,,996
9007,1,50,50,9,,,,528,,,,,996
9029,1,60,60,9,,,,528,,,,,996
8964,1,20,20,9,,,,528,,,,,602
8969,1,26,26,9,,,,528,,,,,6076
8978,1,32,32,9,,,,528,,,,,6077
8983,1,38,38,9,,,,528,,,,,6060
8999,1,44,44,9,,,,528,,,,,1006
9010,1,50,50,9,,,,528,,,,,996
9022,1,56,56,9,,,,528,,,,,996
3118,1,40,40,9,,,,528,,,,,2060
9001,1,46,46,9,,,,528,,,,,2060
9013,1,52,52,9,,,,528,,,,,2060
9025,1,58,58,9,,,,528,,,,,1006
21284,3,60,60,9,,,,528,,,,,25314
4273,1,16,16,9,,,,528,,,,,2054
4268,1,22,22,9,,,,528,,,,,2055
4270,1,28,28,9,,,,528,,,,,6063
1648,1,34,34,9,,,,528,,,,,6064
4272,1,30,30,9,,,,528
8987,1,40,40,9,,,,528,,,,,996
9017,1,54,54,9,,,,528,,,,,2060
1091,1,6,6,9,,,,528,,,,,591
1100,1,14,14,9,,,,528,,,,,598
3120,1,22,22,9,,,,528,,,,,984
4271,1,30,30,9,,,,528,,,,,1004
4284,1,38,38,9,,,,528,,,,,6060
9003,1,46,46,9,,,,528,,,,,2060
9016,1,54,54,9,,,,528,,,,,2060
8954,1,1,1,9,,,,528,,,,,1244
1112,1,12,12,9,,,,528,,,,,1244
3123,1,24,24,9,,,,528,,,,,1245
4285,1,36,36,9,,,,528,,,,,2791
9004,1,48,48,9,,,,528,,,,,2791
9034,1,60,60,9,,,,528,,,,,996
3113,1,6,6,9,,,,528,,,,,17
3116,1,12,12,9,,,,528,,,,,592
3122,1,18,18,9,,,,528,,,,,600
4280,1,24,24,9,,,,528,,,,,3747
9018,1,54,54,9,,,,528,,,,,2060
3119,1,30,30,9,,,,528,,,,,6065
1651,1,36,36,9,,,,528,,,,,6066
8995,1,42,42,9,,,,528,,,,,6063
9006,1,48,48,9,,,,528,,,,,2791
9035,1,60,60,9,,,,528,,,,,996
1086,1,12,12,9,,,,528,,,,,588
4266,1,20,20,9,,,,528,,,,,602
3124,1,30,30,9,,,,528,,,,,1006
8991,1,40,40,9,,,,528,,,,,996
9009,1,50,50,9,,,,528,,,,,996
9033,1,60,60,9,,,,528,,,,,996
1092,1,4,4,9,,,,528,,,,,2052
1102,1,10,10,9,,,,528,,,,,2053
3121,1,34,34,9,,,,528,,,,,1706
8968,1,24,24,9,,,,528,,,,,3747
8977,1,32,32,9,,,,528,,,,,6077
8988,1,40,40,9,,,,528,,,,,996
9005,1,48,48,9,,,,528,,,,,2791
9021,1,56,56,9,,,,528,,,,,996
8958,1,10,10,9,,,,528,,,,,606
8962,1,16,16,9,,,,528,,,,,606
8967,1,22,22,9,,,,528,,,,,2096
8972,1,28,28,9,,,,528,,,,,6063
9027,1,58,58,9,,,,528,,,,,1006
8980,1,34,34,9,,,,528,,,,,6064
8990,1,40,40,9,,,,528,,,,,996
9002,1,46,46,9,,,,528,,,,,2060
9015,1,52,52,9,,,,528,,,,,2060
8974,1,30,30,9,,,,528,,,,,1006
8997,1,44,44,9,,,,528,,,,,1006
9024,1,58,58,9,,,,528,,,,,1006
4275,1,38,38,9,,,,528,,,,,606
8963,1,20,20,9,,,,528,,,,,602
8981,1,36,36,9,,,,528,,,,,2791
9014,1,52,52,9,,,,528,,,,,2060
1085,1,22,22,9,,,,528,,,,,2096
8998,1,44,44,9,,,,528,,,,,1006
1089,1,14,14,9,,,,528,,,,,528
4287,1,32,32,9,,,,528,,,,,552
4269,1,30,30,9,,,,528,,,,,596
4286,1,40,40,9,,,,528,,,,,996
9008,1,50,50,9,,,,528,,,,,996
9032,1,60,60,9,,,,528,,,,,996
21287,3,60,60,9,,,,528,,,,,25316
8961,1,14,14,9,,,,528,,,,,6074
8971,1,28,28,9,,,,528,,,,,6063
8992,1,42,42,9,,,,528,,,,,6063
9020,1,56,56,9,,,,528,,,,,996
1093,1,22,22,9,,,,528,,,,,2782
4288,1,38,38,9,,,,528
1084,1,8,8,9,,,,528,,,,,139
1088,1,14,14,9,,,,528,,,,,6074
1108,1,20,20,9,,,,528,,,,,6075
3115,1,26,26,9,,,,528,,,,,6076
9019,1,56,56,9,,,,528,,,,,996
1101,1,32,32,9,,,,528,,,,,6077
1105,1,38,38,9,,,,528,,,,,6078
9000,1,44,44,9,,,,528,,,,,1006
9012,1,50,50,9,,,,528,,,,,996
21285,3,60,60,9,,,,528,,,,,25315
1090,1,10,10,9,,,,528,,,,,2006
1657,1,26,26,9,,,,528,,,,,2010
8996,1,42,42,9,,,,528,,,,,6063
9026,1,58,58,9,,,,528,,,,,1006
8966,1,20,20,9,,,,528,,,,,602
8986,1,40,40,9,,,,528,,,,,996
9031,1,60,60,9,,,,528,,,,,996
4281,1,30,30,9,,,,528,,,,,976
8993,1,42,42,9,,,,528,,,,,6063
9023,1,56,56,9,,,,528,,,,,996
3114,1,24,24,9,,,,528
4277,1,36,36,9,,,,528
4267,1,20,20,9,,,,528
4276,1,32,32,9,,,,528
1087,1,4,4,9,,,,528,,,,,589
1096,1,10,10,9,,,,528,,,,,594
1641,1,18,18,9,,,,528,,,,,970
1658,1,26,26,9,,,,528,,,,,992
4279,1,34,34,9,,,,528,,,,,2767
8994,1,42,42,9,,,,528,,,,,6063
9011,1,50,50,9,,,,528,,,,,996
9028,1,58,58,9,,,,528,,,,,1006
1111,1,6,6,9,,,,528,,,,,700
1676,1,20,20,9,,,,528,,,,,1090
4283,1,40,40,9,,,,528
17413,3,48,48,9,,,,528,,,,,21562
17414,3,60,60,9,,,,528,,,,,21564
22393,3,60,60,9,,,,528,,,,,27683
4846,1,,1,12,,,4
22097,4,,60,4,3,1,1
21100,1,,1,12,,,1,,,,100
284583,1,1,1,15,4,,1
284584,1,1,1,15,4,,1
284585,1,1,1,15,4,,1
284586,1,1,1,15,4,,1
5079,2,35,40,4,,12,2
20648,3,,63,2,4,21,1
219401,1,,25,15,,,,,,,20
6063,1,,8,4,3,10,1
274758,2,50,55,4,4,5,1
3103,2,,12,2,5,17,1
14647,1,1,1,12,,,4
17542,1,,1,12,,,4,,,,20
4550,2,,46,4,,11,1
12241,1,,1,12,,,4,,,,20
279937,1,,1,12,,,4
279939,1,,5,1,,18,1
4129,2,,44,4,6,14,1
281631,1,,1,4,,19,1
12287,1,,1,12,,,4
21833,1,,1,15,3
10048,2,14,19,4,1,7,2
21528,2,,60,15,,,1
10684,1,,25,,8,,1
21534,1,,1,12,,,4
21535,1,,1,12,,,4
21533,1,,1,12,,,4
20808,1,,1,15,,,1
18839,1,35,45,,8,,1,,,,5
18841,1,41,51,,8,,1,,,,5
21246,2,58,60,12,,,1
21749,2,60,60,12,,,1
21247,2,58,60,12,,,1
21750,2,60,60,12,,,1
20942,2,60,60,12,,,1
21248,2,60,60,12,,,1
21253,2,60,60,12,,,1
21249,2,60,60,12,,,1
21250,2,60,60,12,,,1
21251,2,60,60,12,,,1
21252,2,60,60,12,,,1
21255,2,60,60,12,,,1
21256,2,60,60,12,,,1
20941,2,60,60,12,,,1
5236,1,29,34,2,19,26
8174,2,35,40,4,2,1,2
252661,1,,1,12,,,4
265475,1,,1,12,,,4
16339,1,60,60,15,,,1,,,1,,,16082
1356,1,,1,12,,,4,,,,10
16059,1,,20,4,,4
3428,1,,20,4,,4
16060,1,,20,4,,4
1511,,8,13,2,7,21
268415,2,,5,7,9,,,,,,20
260807,1,40,45,,8,,,4,202,225,5
4974,2,,12,2,15,13,1
1009,2,,13,2,4,21,1
4391,1,30,35,,14,,,,202,175,5
5535,1,,1,12,,,4
5264,1,,1,12
216616,1,,1,12,,,4
211779,1,1,1,5,,,1,128,,,5
211809,1,1,1,12,,,4,128,,,5
268298,1,,60,12,,,4
278796,,,1,15,,,,,,,20
18286,,,1,15,,,,,,,20
15864,2,,39,4,1,9,1
277231,2,40,45,4,3,10,1
228980,1,40,50,,15
210967,1,1,1,15,,,1,8
1113,1,5,15,,5,,,,,,20
22895,1,55,65,,5,,,,,,20
8079,1,55,65,,5,,,,,,20
2288,1,5,15,,5,,,,,,20
8077,1,35,45,,5,,,,,,20
5349,1,1,5,,5,,,,,,20
1487,1,25,35,,5,,,,,,20
2136,1,15,25,,5,,,,,,20
1114,1,15,25,,5,,,,,,20
8075,1,35,45,,5,,,,,,20
8078,1,45,55,,5,,,,,,20
3772,1,25,35,,5,,,,,,20
8076,1,45,55,,5,,,,,,20
5350,1,1,5,,5,,,,,,20
220353,1,,50,5,,,1
15918,2,33,38,4,,23,2
21331,4,60,88,4,4,5,1,1
21329,4,60,81,4,4,1,1,1
21333,4,60,78,4,4,8,1,1
254392,1,,1,12,,,4
21332,4,60,81,4,4,7,1,1
21330,4,60,78,4,4,3,1,1
276468,1,1,1,15,,,,,,,20
9570,1,,1,12,,,4
3790,1,30,35,4,,12,,16
9563,1,,1,12,,,4
282423,1,,1,12
23122,2,50,55,,8,,1,,,,20
5244,2,,30,2,19,26,1
12018,3,,54,4,3,1,1
5089,1,,1,13,,,4
6676,2,,27,4,6,14,1
19160,1,,1,4,,19,1
5088,1,,1,12,,,1
2682,1,1,10,,5,,,,,,20
13927,1,35,45,,5,,,,,,20
279957,1,,28,,8,,,,185,140,20
270879,2,1,1,15,4,,1
253259,1,,60,15,,,1
2845,1,4,9,2,,13
2840,1,,10,7,7,,,,,,20
3488,2,8,13,2,1,17,2
2853,1,2,7,4,3,9
2851,2,6,11,4,3,6,2
3469,2,4,10,4,3,8,2
2852,2,4,10,4,3,7,2
3471,2,5,10,4,3,5,2
7955,2,6,11,2,8,17,2
7166,2,6,11,2,15,13,2
2844,1,4,9,2,4,13
4363,1,,13,7,1,,,,,,20
2770,1,,10,7,7,,,,,,20
275701,2,,58,2,10,17,1
6217,1,,5,7,12
2847,2,4,10,2,7,13,2
4361,1,,10,7,1,,,,,,20
5000,2,21,26,4,,11,2
5590,1,,11,4,1,9,1
22098,3,,65,4,3,6,1
18251,3,50,60,,6,,,,,,10
21342,4,,60,1,1,18,2,256
18412,1,,1,12,,,4
17012,1,,60,7,6,,,,,,20
18282,4,60,65,2,3,26,2
7075,1,,45,7,10,,,,,,20
22527,1,,1,12,,,,,,,250
19162,4,60,70,4,2,6,2
16982,4,54,59,4,2,8,2
6313,1,,1,12,,,4
259893,1,1,1,15,,,1
271810,3,1,43,4,1,16,1
4613,1,30,30,12,,,1
213736,2,40,1,12,,,1
5664,1,,1,12,,,4,,,,20
5681,1,,1,12,,,4
7812,1,,1,12,,,4
12907,1,,1,12,,,4
15103,1,,50,15,,,4
277179,3,,1,15,4,,1
20724,2,,62,2,10,17,1
221345,3,50,45,12,,,1
227379,4,,55,15,,,1
5952,1,,1,12,,,4,,,,20
276909,,,1,15,,,1
277172,3,,1,15,4,,1
235899,1,1,1,12,,,1
277174,3,,1,15,4,,1
253017,1,50,60,12,,,1,,,,10
12234,1,,1,12,,,4,,,,20
5389,1,,1,12,,,4
277154,1,60,1,15,4,,1
227354,4,,55,15,,,1
269008,1,,60,12,,,4,,,,20
227401,4,,55,15,,,1
6995,1,,1,12,,,4
205863,1,1,1,15,,,,2
281657,3,36,41,4,,2,1
277178,3,,1,15,4,,1
11515,1,,1,12,,,1,,,,20
277175,3,,1,15,4,,1
268582,1,,1,12,,,4,,,,20
12782,3,53,58,2,8,17,1
12843,2,,1,12,,,1,,,,250
4056,1,35,35,12
214435,1,,1,13,,,1,128
4802,1,,1,12,,,4,,,,20
15939,2,54,59,4,,23,2
260452,1,,1,12,,,4
281251,2,,24,4,2,9,1
5585,1,,1,12,,,4,,,,20
5738,1,,15,15,,,4
5737,1,,1,12,,,1
6166,1,,1,12,,,4,,,,20
2673,1,,10,7,8,,,,,,20
271432,1,,1,12,,,4,,,,20
2684,1,5,15,,5,,,,,,20
211527,3,1,40,15,,,1
5851,1,,1,13,,,4
2683,1,5,15,,5,,,,,,20
209027,1,1,1,,8,,1,1028
10651,,,1,12,,,,,,,20
4775,,,1,15,,,,,,,5
285279,2,17,22,2,16,25,1
2212,,1,6,4,6,14
279046,,,1,15,,,,,,,20
3179,,,1,15,,,,,,,10
4757,,,1,15,,,,,,,5
2122,1,1,5,4,2,6
2123,1,1,5,4,2,8
2124,1,1,5,4,2,9
2125,1,1,5,4,2,10
2126,1,1,5,4,2,7
2127,1,1,5,4,2,5
22949,1,1,1,12,,,4
9334,,,1,15,,,,,,,10
275997,1,1,1,12,,,4,,,,6
2773,,3,8,2,2,15
5877,1,28,28,12,,,1
5268,,,1,15,,,,,,,5
1352,1,12,22,12
208848,1,1,1,15,,,1,1
1414,,4,9,2,5,17
257224,,,1,15,,,,,,,20
19102,3,60,65,2,10,17,1
8068,1,15,20,6,3,24,,,,,200
8067,1,5,10,6,3,24,,,,,200
8069,1,30,35,6,3,24,,,,,200
2218,2,,13,2,15,13,1
4393,2,32,37,4,1,1,2,,202,185
22625,1,55,60,12
22609,1,55,60,12
22600,1,55,60,12
22621,1,55,60,12
22615,1,55,60,12
22613,1,55,60,12
22620,1,55,60,12
22619,1,55,60,12
22603,1,55,60,12
22601,1,55,60,12
22624,1,55,60,12
22618,1,55,60,12
22617,1,55,60,12
22623,1,55,60,12
22604,1,55,60,12
22606,1,55,60,12
22611,1,55,60,12
22610,1,55,60,12
22612,1,55,60,12
22608,1,55,60,12
22626,1,55,60,12
22622,1,55,60,12
22614,1,55,60,12
22616,1,55,60,12
22602,1,55,60,12
22607,1,55,60,12
22605,1,55,60,12
264081,3,10,1,,8
264132,3,10,1,,8
264049,3,10,1,,8
264045,3,10,1,,8
264036,3,10,1,,8
264027,3,10,1,,8
264100,3,10,1,,8
264101,3,10,1,,8
264110,3,10,1,,8
264072,3,10,1,,8
264048,3,10,1,,8
264060,3,10,1,,8
264084,3,10,1,,8
264157,3,10,1,,8
264148,3,10,1,,8
264114,3,10,1,,8
264053,3,10,1,,8
264092,3,10,1,,8
264037,3,10,1,,8
264082,3,10,1,,8
264106,3,10,1,,8
264091,3,10,1,,8
264044,3,10,1,,8
264041,3,10,1,,8
264130,3,10,1,,8
264124,3,10,1,,8
264119,3,10,1,,8
264019,3,10,1,,8
264117,3,10,1,,8
264094,3,10,1,,8
264115,3,10,1,,8
264133,3,10,1,,8
264066,3,10,1,,8
264018,3,10,1,,8
264016,3,10,1,,8
264011,3,10,1,,8
264012,3,10,1,,8
264108,3,10,1,,8
264030,3,10,1,,8
264156,3,10,1,,8
264139,3,10,1,,8
264039,3,10,1,,8
264087,3,10,1,,8
264063,3,10,1,,8
264086,3,10,1,,8
264121,3,10,1,,8
264015,3,10,1,,8
264056,3,10,1,,8
264151,3,10,1,,8
264159,3,10,1,,8
264120,3,10,1,,8
264137,3,10,1,,8
264035,3,10,1,,8
264138,3,10,1,,8
264083,3,10,1,,8
264065,3,10,1,,8
264021,3,10,1,,8
264074,3,10,1,,8
264078,3,10,1,,8
264144,3,10,1,,8
264061,3,10,1,,8
264054,3,10,1,,8
264118,3,10,1,,8
264028,3,10,1,,8
264026,3,10,1,,8
264135,3,10,1,,8
264093,3,10,1,,8
264089,3,10,1,,8
264024,3,10,1,,8
264038,3,10,1,,8
264079,3,10,1,,8
264043,3,10,1,,8
264149,3,10,1,,8
264040,3,10,1,,8
264131,3,10,1,,8
264129,3,10,1,,8
264069,3,10,1,,8
264022,3,10,1,,8
264057,3,10,1,,8
264013,3,10,1,,8
264058,3,10,1,,8
264017,3,10,1,,8
264047,3,10,1,,8
264136,3,10,1,,8
264122,3,10,1,,8
264104,3,10,1,,8
264123,3,10,1,,8
264062,3,10,1,,8
264134,3,10,1,,8
264080,3,10,1,,8
264090,3,10,1,,8
264032,3,10,1,,8
264088,3,10,1,,8
264128,3,10,1,,8
264031,3,10,1,,8
264073,3,10,1,,8
264059,3,10,1,,8
264099,3,10,1,,8
264112,3,10,1,,8
264127,3,10,1,,8
264071,3,10,1,,8
264029,3,10,1,,8
264020,3,10,1,,8
264051,3,10,1,,8
264042,3,10,1,,8
264116,3,10,1,,8
264033,3,10,1,,8
264097,3,10,1,,8
264126,3,10,1,,8
264125,3,10,1,,8
264111,3,10,1,,8
264046,3,10,1,,8
264052,3,10,1,,8
264025,3,10,1,,8
264153,3,10,1,,8
264154,3,10,1,,8
264150,3,10,1,,8
264146,3,10,1,,8
264034,3,10,1,,8
264064,3,10,1,,8
264014,3,10,1,,8
264105,3,10,1,,8
264158,3,10,1,,8
264107,3,10,1,,8
264023,3,10,1,,8
264050,3,10,1,,8
264141,3,10,1,,8
264075,3,10,1,,8
264160,3,10,1,,8
264055,3,10,1,,8
264109,3,10,1,,8
264068,3,10,1,,8
264070,3,10,1,,8
264098,3,10,1,,8
264103,3,10,1,,8
264142,3,10,1,,8
264077,3,10,1,,8
264140,3,10,1,,8
264102,3,10,1,,8
264155,3,10,1,,8
264085,3,10,1,,8
264145,3,10,1,,8
264113,3,10,1,,8
264147,3,10,1,,8
264143,3,10,1,,8
264076,3,10,1,,8
264095,3,10,1,,8
264096,3,10,1,,8
264067,3,10,1,,8
264152,3,10,1,,8
2886,1,,5,7,8,,,,,,20
5593,1,,11,4,6,14,1
7846,1,,1,12,,,4,,,,20
11919,2,,55,4,4,8,1
11265,3,,42,2,5,17,1
286355,1,1,1,12,,,4
5849,1,,1,12,,,4
250725,1,,60,12,,,4
11113,1,,1,12,,,4
15848,1,,1,12,,,4
9462,1,,1,12,,,4
1284,1,,1,12,,,4
7646,1,,1,12,,,4
2712,1,,1,12,,,4
6091,1,,1,12,,,4
278194,1,,10,12,,,4
213371,2,,40,7,11,,1,,,,20
5880,1,,1,,8,,4
2675,1,,13,7,8,,,,,,20
5385,1,,1,12,,,4,,,,20
2674,1,,13,7,8,,,,,,20
4888,1,,1,12,,,4,,,,20
271650,1,,1,12,,,4,,,,20
276200,2,40,45,4,4,10,1
21920,1,1,1,15,,,4
3477,1,,1,12,,,4
2896,1,,34,15,1,,,8,40,150,10
2895,1,,22,15,1,,,8,40,100,10
2927,1,,40,15,1,,,8,40,190,10
21669,4,60,76,4,2,1,1
216950,1,,1,12,,,1
275441,2,,57,2,2,15,1
2522,1,30,35,2,,21
18249,1,,1,13,,,1
2044,2,,35,2,,21,1
20416,1,,1,12,,,,,,,20
20419,1,,1,12,,,,,,,20
20418,1,,1,12,,,,,,,20
20420,1,,1,12,,,,,,,20
6223,2,,35,4,6,14,1
277258,3,40,45,4,6,14,1
268579,1,,1,15,4,,1
275521,1,,1,15,4,,1
3990,,51,56,4,6,14
2451,1,45,50,4,6,14
4481,1,25,35,,8,,,,,,10
4484,1,,1,13,,,4
209849,1,,25,5,,,1
276720,2,,22,4,3,3,1
239764,1,1,1,12,,,4
280099,1,1,1,12,,,4
239148,4,1,1,1,,18,2
13351,1,,1,12,,,4
6986,,,40,15,,,,,,,10
7055,2,30,35,4,1,6,2
7056,2,31,36,4,1,16,2
7064,2,37,42,4,1,10,2
7062,2,34,39,4,1,7,2
7063,2,36,41,4,1,20,2
7059,2,33,38,4,1,3,2
7058,2,32,37,4,1,5,2
10392,1,,30,15,2,,,,,,,,10717
3775,1,20,20,,8,,,8,,,20
3776,1,50,50,,8,,,8,,,20
1081,1,,15,7,8,,,,,,20
252031,1,1,5,,5,,,,,,20
12224,1,1,10,,5,,,,,,20
5479,1,5,15,,5,,,,,,20
247826,1,7,1,12,,,1
3936,,37,42,4,1,6
3937,,41,46,4,1,8
3938,,39,44,4,1,9
3939,,42,47,4,1,16
3940,,43,48,4,1,10
8749,,38,43,4,1,1
3941,,40,45,4,1,7
3942,,44,49,4,1,3
3943,,38,43,4,1,5
3664,1,15,25,,5,,,,,,20
2924,1,,14,7,8,,,,,,20
2925,1,,1,12,,,4,,,,20
271720,3,25,30,4,1,16,1
3662,1,5,15,,5,,,,,,20
2939,1,,1,12,,,4
1388,1,1,3,2,10,17
3380,,25,30,4,1,6
3381,,23,28,4,1,9
1782,,25,30,4,1,16
277216,2,40,45,4,1,6,1
1783,,21,26,4,1,10
1784,,22,27,4,1,7
1780,,24,29,4,1,8
1785,,23,28,4,1,3
1786,,24,29,4,1,5
12708,1,,1,12,,,4
275832,2,,57,4,2,5,1
285953,1,,1,12,,,4
20489,1,,1,12,,,4
23323,1,,1,4,1,1,1
3554,1,,1,12,,,4
1412,,2,7,2,8,17
1512,,7,12,2,1,17
6079,1,,1,12,,,4,,,,20
2611,1,,1,12,,,4,,,,20
21037,1,,1,15,,,1
5427,,,1,15,,,,,,,5
4405,1,5,12,,14,,,,,,5
3111,1,1,3,2,16,25
247883,2,,10,7,12
6069,1,,1,12,,,4,,,,20
263931,1,1,1,12,,,4
12842,1,52,52,12,,,1
282006,1,1,1,,8,,1
4100,,,1,15,,,,,,,10
282419,1,,1,12
4519,1,,1,12,,,4
19306,1,35,45,,5,,,,,,20
3758,2,,33,4,3,6,1
250507,3,17,22,4,3,8,1
250517,3,12,17,4,3,6,1
250502,3,25,30,4,3,1,1
250497,3,20,25,4,3,7,1
250492,3,15,20,4,3,5,1
250512,3,15,20,4,3,10,1
239147,3,1,1,1,,18,2
250532,3,20,25,4,3,1,1
250527,3,25,30,4,3,7,1
250522,3,22,27,4,3,5,1
13303,1,,1,13,,,,,,,20
5451,,,1,15,,,,,,,20
4022,,45,50,2,5,17
15406,2,,17,4,3,8,1
9332,,,1,15,,,,,,,20
277214,2,,35,4,1,9,1
22525,1,,1,12,,,,,,,250
22440,4,60,86,4,3,8,1
22442,4,60,88,4,3,6,1
22441,4,60,88,4,3,10,1
22438,4,60,88,4,3,1,1
22437,4,60,88,4,3,7,1
22439,4,60,86,4,3,3,1
22436,4,60,92,4,3,5,1
22443,4,60,88,4,3,9,1
3447,1,,8,4,3,8,1
1703,1,25,35,,8,,,,,,10
15784,2,,59,4,1,3,1
269990,1,,1,12,,,4
11566,1,,55,12,,,1,,,,20
20710,3,,63,4,4,8,1
11563,1,,55,12,,,1,,,,20
23684,1,,60,,7,,,,2942,225,20
280459,1,,1,12,,,1
1256,1,,1,12,,,4,,,,20
20711,3,,63,4,4,8,1
13347,2,,1,12,,12,4
5185,1,,1,12,,,4
11482,1,,1,12,,,4
11562,1,,55,12,,,1,,,,20
20862,2,,1,12,,,,,,,250
11567,1,,55,12,,,1,,,,20
273654,2,,29,4,1,16,1
20465,1,,1,12,,,4
8925,1,,35,7,11,,,,,,20
11564,1,,55,12,,,1,,,,20
11565,1,,55,12,,,1,,,,20
281261,2,,55,4,2,6,1
281262,2,,55,4,3,6,1
19960,1,,1,12
5675,1,,1,12,,,4,,,,20
239013,5,,60,7,,,1,,,,20
273181,1,,1,12,,,4,,,,10
10714,1,,1,12,,,4,,,,20
278797,,,1,15,,,,,,,20
260881,1,,1,12,,,4
18285,,,1,15,,,,,,,20
10839,1,,1,15
10840,1,,1,15
276158,,,1,15,,,,,,,20
231909,4,,1,13,,,1,1024
271611,1,,1,12,,,4
7341,1,,20,4,,11
2492,1,2,7,2,4,13
10712,1,,1,12,,,4
9360,1,,1,,5
9361,1,,1,,5
9265,2,,45,12
9275,1,,1,12,,,4
9254,1,40,40,12
2142,1,22,27,4,2,6
2143,1,22,27,4,2,8
2144,1,22,27,4,2,9
2145,1,22,27,4,2,10
2146,1,22,27,4,2,7
2141,1,22,27,4,2,5
263308,2,,11,4,3,8,1
267091,1,,1,12,,,4,,,,15
15826,1,,1,12,,,4
4599,1,35,45,,5,,,,,,20
4236,1,,30,7,6,,,,,,20
236,1,17,22,4,2,5
1849,1,17,22,4,2,6
238,1,17,22,4,2,8
1850,1,17,22,4,2,9
239,1,17,22,4,2,10
237,1,17,22,4,2,7
4231,1,,10,7,6,,,,,,20
4233,1,,20,7,6,,,,,,20
15407,1,,50,7,6,,,,,,20
276339,2,,57,4,2,7,1
8172,1,,40,7,6,,,,,,20
216945,1,,1,12,,,1
3665,1,15,25,,5,,,,,,20
271670,2,,33,4,,11,1
11105,1,,1,12,,,4
274928,2,,39,2,,13,1
23022,1,,1,15
276637,1,1,1,,8,,1
2944,2,26,31,4,,23,4
1701,,,1,15,,,,,,,5
279507,1,22,22,2,15,22,4,,,,20
1696,,,1,15,,,,,,,5
257333,1,,10,2,7,21,1
4590,,,1,15,,,,,,,5
15396,2,,14,2,15,13,1
9601,1,,12,4,2,8,1
11085,1,,1,13,,,4,,,,20
281680,2,1,60,15,4,,1
172070,1,1,1,15,,,1
851,1,10,15,2,7,13
272408,3,60,65,4,,11,1
203723,1,1,1,15,,,1,8
203726,2,,1,,8,,,8
277197,1,,15,12,,,4,,,,20
7425,1,,1,12,,,4
21194,3,,62,1,1,18,2
21193,3,,62,1,1,18,2
21195,3,,62,1,1,18,2
21313,3,,62,1,1,18,2
922,1,21,26,2,8,17
271769,2,,33,4,1,6,1
1325,1,,1,12,,,4
277515,2,1,33,2,15,13,1
21404,4,60,70,2,15,13,1,8
281257,2,,16,2,15,13,1
3509,1,,1,12,,,4,,,,20
5544,1,,1,12,,,4
7293,1,,1,12,,,4,,,,20
3354,1,,1,12,,,4,,,,20
277507,2,,1,13,,,1
414,1,5,15,,5,,,,,,20
7309,1,,1,12,,,4
5110,1,13,18,4,1,20
6312,1,,1,12,,,4
12739,1,,1,12,,,1
13475,2,,55,4,,11,1
12738,1,,1,12,,,1
13195,1,,1,12,,,4
280417,1,,1,12,,,4,,,,100
5447,,,1,15,,,,,,,20
266252,1,,1,12,,,4,,,,20
280399,1,1,2,2,7,21
226405,2,,60,15,,,1
236414,2,,60,15,,,1
272151,2,,60,15,,,1
6304,,,1,15
6306,,,1,15
6305,,,1,15
16790,1,17,17,15,,,1
286309,,,1,15,,,,,,,20
276785,1,,1,12,,,4
3082,1,,1,12,,,4
12248,2,29,34,2,15,13,2
22237,1,,1,,8,,1,,,,20
12003,1,,55,,5,,,,,,20
21134,4,60,84,2,1,17,1
13896,1,,30,4,,20
270071,2,,40,2,5,17,1
211528,1,1,1,,8,,1,16
11325,1,,1,,8,,,,,,20
11944,,,1,15
11371,1,,50,7,7,,,,,,20
16005,1,,57,,,,,,202,285,10
20039,4,60,70,4,4,8,2
17014,4,54,59,4,4,9,2
278161,1,,1,12,,,4,,,,20
17016,3,60,65,2,,13,2
11468,1,,1,12,,,4,,,,20
19164,4,60,70,4,4,10,2
19148,4,60,66,4,4,1,2
5108,1,27,32,4,2,5
17013,4,55,60,4,4,7,2
208838,2,,20,15,,,1,,,,,1
11606,2,51,56,4,3,5,2
274268,1,1,1,12,,,1
210138,1,1,1,,8,,,,,,20
11099,1,,55,7,7,,,,,,10
11370,1,,50,7,7,,,,,,20
18943,1,,1,12,,,4,,,,20
11604,3,54,59,4,4,5,1
11608,3,50,55,2,5,17,2
17015,3,60,65,2,7,13,2
18945,1,,1,12,,,,,,,100
16004,3,50,55,2,3,26,2
11945,2,48,53,4,,11,1
22528,1,,1,12,,,,,,,250
6847,1,,1,12,,,4
11605,2,53,58,4,4,3,2
11607,3,52,57,2,1,17,2
11197,1,,1,13
4249,2,20,25,4,2,6,2
252425,3,10,15,4,2,8,1
2316,2,17,22,4,1,16,2
4248,2,21,26,4,2,10,2
5961,2,18,23,4,2,7,2
4252,2,23,28,4,2,3,2
2317,2,15,20,4,2,5,2
6490,1,,1,12
278029,,,1,15,,,,,,,20
20520,2,,55,7,11,,,,,,20
4333,1,,31,4,,4
265839,4,60,60,15,5,,3,,,1,,,1277330
21585,4,60,88,4,1,10,1
10822,1,,30,15,2,,,,,,,,10695
260186,2,,55,2,8,17,1
232436,1,45,55,,8,,,,,,20
13888,1,45,55,7,8,,,,,,20
2858,1,,1,12,,,4,,,,20
278243,1,,1,12,,,4,,,,6
22002,3,,65,4,2,6,1
22003,4,,60,4,2,8,1
22004,3,,65,4,2,9,1
22005,4,,60,4,2,1,1
22006,4,,55,4,2,10,1
22007,3,,66,4,2,7,1
22008,3,,65,4,2,3,1
22009,4,,60,4,2,5,1
15980,2,41,46,4,,23,2
19288,4,60,66,4,,12,1
19287,4,60,66,4,,12,1
19289,4,60,66,4,,12,1
19290,4,60,66,4,,12,1
19223,1,1,5,,5,,,,,,20
19422,1,,1,12,,,1
19295,1,,20,4,,23
19303,3,50,55,4,,2,1
19302,3,50,55,4,,11,1
19221,1,,1,,5,,,,,,10
19291,1,,45,1,,18
18880,1,,1,12,,,4
20550,3,58,63,4,4,5,2
20549,3,58,63,4,4,10,2
20551,3,58,63,4,4,1,2
270044,2,,35,4,2,3,1
12238,1,5,15,,5,,,,,,20
19693,3,60,65,4,4,5,2
19694,3,60,65,4,4,7,2
3157,1,,1,12,,,4,,,,20
19695,3,60,65,4,4,3,2
12802,3,55,60,2,6,17,2
285173,1,,1,,8,,1
4132,2,,37,4,3,9,1
285171,1,,1,,8,,1
276502,1,,20,4,,19,1
4136,2,,42,4,3,8,1
4133,2,,37,4,1,9,1
20495,1,,1,12,,,4
272055,1,45,55,,8,,1,,,,20
272053,1,25,35,,8,,1,,,,20
272054,1,35,45,,8,,1,,,,20
272057,1,35,45,,7,,1,,2942,175,20
274895,2,,1,,8,,1,,,,30
272058,1,45,55,,7,,1,,2942,225,20
272056,1,25,35,,7,,1,,2942,125,20
272105,4,60,65,4,2,3,1
4137,2,,42,4,1,8,1
272068,3,58,63,4,,11,1
272069,3,48,53,4,,11,1
272070,3,38,43,4,,11,1
272071,3,28,33,4,,11,1
285172,1,,1,,8,,1
18146,1,1,60,12,,,1,,,,100
272059,3,33,38,4,,12,1
272061,3,48,53,4,,12,1
272072,3,58,63,4,,2,1
272073,3,48,53,4,,2,1
272074,3,38,43,4,,2,1
272075,3,28,33,4,,2,1
5821,2,,24,4,2,8,1
12358,1,,1,12,,,4
4114,2,,42,4,1,16,1
21527,4,60,77,4,1,20,1
3446,2,,13,2,10,17,1
2070,1,1,5,,5,,,,,,20
22133,1,1,1,15,3
21030,1,35,45,,5,,,,,,20
20496,1,,1,12,,,4
22290,1,,1,15,3
279394,1,,1,12,,,4
3701,1,,1,12,,,4
5462,1,,1,12,,,1
2903,2,,15,2,2,15,1
2904,2,,16,2,3,26,1
3572,2,,17,2,7,13,1
272025,3,,60,12,,,4
12954,1,,1,12,,,4
252483,4,56,61,4,2,5,2
227371,4,,55,15,,,1
227346,4,,55,15,,,1
227393,4,,55,15,,,1
19052,3,53,58,4,2,8,2
12774,3,50,55,2,,13,2
12368,1,,1,12,,,4
4033,1,45,50,4,,12,,16
12625,3,53,58,4,4,3,2
9663,2,,45,4,3,5,1
239698,1,1,1,12,,,4,,,,200
7944,2,43,48,2,7,13,2
6783,1,,1,12,,,4
4369,2,16,21,2,3,26,2
3490,2,20,25,2,15,13,2
2892,1,30,30,,8,,,8,,,20
2893,1,38,38,,8,,,8,,,20
8984,1,46,46,,8,,,8,,,20
8985,1,54,54,,8,,,8,,,20
20844,1,60,60,,8,,,8,,,20
10546,1,30,42,,14,,,,,,5
3137,1,22,27,2,16,25
3295,1,1,3,2,7,21
3293,1,1,3,2,,21
3294,1,1,3,2,4,21
3296,1,1,3,2,15,13
5945,1,,1,12,,,4
3761,2,,32,4,6,14,1
235785,1,,1,13,,,4
275296,2,,58,2,3,26,1
21377,1,,1,12,,,1,,,,250
272936,1,,1,12,,,4
20741,1,45,45,15,,,1
263439,1,,1,12,,,1,,,,250
5270,1,,1,12,,,4,,,,20
5172,1,,30,15,1
248822,2,,60,7,9,,,,,,20
19784,3,60,60,15,,,1,8
191656,4,1,1,,8,,1
21126,4,60,84,2,15,13,1
13335,3,60,60,15,5,,1,,,,,,17481
20385,1,,1,12,,,4
21359,4,60,78,4,2,8,1,8
21360,4,60,81,4,2,1,1,8
21362,4,60,81,4,2,7,1,8
21361,4,60,78,4,2,3,1,8
21364,4,60,88,4,2,5,1,8
3276,1,,5,4,6,14,1
20068,4,60,65,4,1,16,1
14651,1,1,1,12,,,4
22070,3,,65,4,1,6,1
22071,3,,65,4,1,9,1
22072,3,,66,4,1,7,1
22073,3,,65,4,1,3,1
22074,4,,60,4,1,1,1
22075,4,,60,4,1,20,1
22076,4,,60,4,1,8,1
22077,4,,55,4,1,10,1
3252,1,,1,12,,,4
3455,1,,11,2,7,13,1
5173,1,,30,15,1,,,8,,,20
216880,1,1,40,,8,,,16
221545,1,1,43,12,,,4
5107,1,,14,4,,4
274745,2,30,35,4,3,10,1
20405,1,,1,12
20469,1,,1,15,,,1
20541,1,,1,12,,,,,,,20
20545,1,,1,12,,,,,,,20
20552,1,,1,12,,,,,,,20
20676,1,,1,12,,,,,,,20
20677,1,,1,12,,,,,,,20
20678,1,,1,12,,,,,,,20
20679,1,,1,12,,,,,,,20
3674,,,1,15,,,,,,,5
210568,1,1,1,15,,,1
3518,1,,1,12,,,4
11943,,,1,15
19225,1,45,55,,5,,,,,,20
8953,1,45,55,,5,,,,,,20
15789,2,,56,4,1,16,1
19109,3,58,63,4,,11,1
19121,3,,51,4,1,16,1
259890,2,,48,4,1,8,1
10506,2,,46,4,1,1,2,,202,230
4429,1,,1,12,,,4
5570,1,,1,12,,,4,,,,20
21184,4,,62,4,4,9,1
8150,1,,40,7,6,,,,,,20
17119,1,5,15,,5,,,,,,20
6082,1,,1,12,,,4
208607,1,1,1,,8,,,4,,,20
270014,2,,20,4,2,7,1
9311,1,,1,,8
274743,3,20,25,4,,23,1
5459,2,,13,2,,21,1
268873,4,55,62,4,,12,1
21326,4,,62,4,,12,1
6579,1,19,24,4,3,3
263431,2,,10,4,6,14,1
263338,2,,13,4,2,9,1
272440,3,60,65,4,,12,1
252434,3,15,20,4,2,5,1
252430,3,12,17,4,2,6,1
252441,3,17,22,4,2,8,1
252496,3,15,20,4,2,10,1
252455,3,25,30,4,2,1,1
252447,3,20,25,4,2,1,1
252457,3,25,30,4,2,7,1
252445,3,20,25,4,2,7,1
252450,3,22,27,4,2,5,1
215815,1,,25,5,,,1
5918,1,,1,12,,,4
5947,1,,1,12,,,4
5397,1,,1,13,,,1
1077,2,21,26,4,,11,2
6846,1,,1,12,,,4
7675,1,1,1,12,,,4
7923,1,,1,13,,,4
20228,1,,1,,8,,1
20229,1,,1,,8,,1
20150,3,58,63,4,3,6,1
20151,3,48,53,4,3,6,1
20152,3,28,33,4,2,6,1
20153,3,40,43,4,3,6,1
20154,3,58,63,4,3,8,1
20155,3,48,53,4,3,8,1
20156,3,40,43,4,3,8,1
20157,3,28,33,4,2,8,1
20158,4,60,65,4,3,3,1
20159,3,58,63,4,1,8,1
20160,3,48,53,4,1,8,1
20161,3,38,43,4,1,8,1
20162,3,28,33,4,1,8,1
20163,3,58,63,4,1,6,1
20164,3,28,33,4,1,6,1
20165,3,48,53,4,1,6,1
20166,3,38,43,4,1,6,1
20222,1,45,55,,8,,1,,,,20
20176,4,60,65,4,1,3,1
20223,1,25,35,,8,,1,,,,20
20224,1,35,45,,8,,1,,,,20
20177,3,58,63,4,4,6,1
20178,3,28,33,4,3,6,1
20179,3,48,53,4,4,6,1
20180,3,40,43,4,4,6,1
20181,3,58,63,4,4,8,1
20182,3,28,33,4,3,8,1
20183,3,40,43,4,4,8,1
20185,3,48,53,4,4,8,1
20184,4,60,65,4,4,3,1
20186,3,58,63,4,2,8,1
20187,3,38,43,4,2,8,1
20188,3,28,33,4,2,8,1
20189,3,48,53,4,2,8,1
20190,3,58,63,4,2,6,1
20191,3,28,33,4,2,6,1
20192,3,38,43,4,2,6,1
20193,3,48,53,4,2,6,1
20194,4,60,65,4,2,3,1
20167,3,58,63,4,2,8,1
20168,3,38,43,4,2,8,1
20169,3,28,33,4,2,8,1
20170,3,48,53,4,2,8,1
20171,3,58,63,4,2,6,1
20172,3,28,33,4,2,6,1
20173,3,38,43,4,2,6,1
20174,3,48,53,4,2,6,1
20175,4,60,65,4,2,3,1
20232,1,35,45,,7,,1,,2942,175,20
20195,3,58,63,4,3,6,1
20196,3,48,53,4,3,6,1
20197,3,28,33,4,2,6,1
20198,3,40,43,4,3,6,1
20199,3,58,63,4,3,8,1
20200,3,40,43,4,3,8,1
20201,3,28,33,4,2,8,1
20202,3,48,53,4,3,8,1
20203,4,60,65,4,3,3,1
20204,3,58,63,4,4,6,1
20205,3,48,53,4,4,6,1
20206,3,40,43,4,4,6,1
20207,3,28,33,4,3,6,1
20208,3,58,63,4,4,8,1
20209,3,40,43,4,4,8,1
20210,3,28,33,4,3,8,1
20211,3,48,53,4,4,8,1
20212,4,60,65,4,4,3,1
20234,1,45,55,,7,,1,,2942,225,20
20235,1,25,35,,7,,1,,2942,125,20
20230,1,,1,,8,,1
20072,3,58,63,4,,12,1
21115,3,48,53,4,,12,1
21116,3,38,43,4,,12,1
21120,3,28,33,4,,12,1
3987,,48,53,4,6,14
2766,,24,29,2,15,13
16659,2,,27,4,2,6,1
7269,1,,1,12,,,4
3234,1,,1,12,,,4
16006,1,,58,7,1,,,,,,20
5802,1,,1,12,,,4
5636,,,25,15,,,,,,,10
6302,,,1,15,,,,,,,5
11416,,,1,15,,,,,,,10
4607,1,25,35,,5,,,,,,20
7674,1,1,1,12,,,4
211487,2,1,1,,8,,1
5322,2,,26,2,5,17,1
13542,1,,1,12,,,4
252678,1,,60,12,,,4,,,,20
10959,2,,55,1,,18,1
3536,1,1,1,4,3,1
12849,2,,61,12,,,1
14523,1,,1,12,,,4
4854,1,6,11,4,1,16,1
21144,1,,1,12,,,4
10779,2,,60,4,,12,1
275742,2,,59,2,6,17,1
270033,2,,27,4,2,9,1
238644,1,,60,12,,,4,,,,10
16583,1,,60,15,1,,,,,,5
234819,4,60,71,4,2,10,1
12662,2,,50,7,11,,1,,,,20
215817,1,,25,5,,,1
248821,1,,60,7,9,,,,,,20
276900,2,1,54,4,,2,1
15992,1,,50,7,1,,,,,,20
18641,1,,45,,,,,,202,250,20
12644,1,,45,7,7,,,,,,20
232433,1,50,70,,8,,,,2942,300,20
12404,1,35,45,,8,,,,,,20
11305,2,30,35,2,2,15,2
12365,1,,45,7,7,,,,,,20
12643,1,35,45,,8,,,,,,20
1166,1,1,5,4,6,14
17183,1,1,3,4,6,14
6351,1,,15,15,4
280313,2,40,45,4,4,1,1,,202,200
8009,1,,1,12,,,4,,,,20
286647,1,1,1,12,,,4
286648,1,1,1,12,,,4
230909,4,1,71,12,,,1,128
230949,4,1,71,12,,,1,128
275630,2,,58,4,,23,1
281268,1,,9,4,,11,1
231796,4,1,71,12,,,1,256
231795,4,1,71,12,,,1,256
231793,4,1,71,12,,,1,256
231794,4,1,71,12,,,1,256
279263,4,60,65,4,4,8,2
251931,,,1,15,,,,,,,10
3031,1,30,35,6,2,24,,,,,200
2514,1,3,8,6,2,24,,,,,200
3029,1,15,20,6,2,24,,,,,200
901,1,1,1,15
220053,2,,1,12,,,1
220054,2,,1,12,,,1
220055,2,,1,12,,,1
220056,2,,1,12,,,1
220061,2,,1,12,,,1
220057,2,,1,12,,,1
220058,2,,1,12,,,1
220059,2,,1,12,,,1
220060,2,,1,12,,,1
220062,2,,1,12,,,1
220063,2,,1,12,,,1
220064,2,,1,12,,,1
220065,2,,1,12,,,1
220066,2,,1,12,,,1
220067,2,,1,12,,,1
220068,2,,1,12,,,1
220069,2,,1,12,,,1
220070,2,,1,12,,,1
219963,2,,1,12,,,1
219965,2,,1,12,,,1
219983,2,,1,12,,,1
219984,2,,1,12,,,1
219989,2,,1,12,,,1
219985,2,,1,12,,,1
219986,2,,1,12,,,1
219987,2,,1,12,,,1
219988,2,,1,12,,,1
219990,2,,1,12,,,1
219991,2,,1,12,,,1
219992,2,,1,12,,,1
219993,2,,1,12,,,1
219994,2,,1,12,,,1
219995,2,,1,12,,,1
219996,2,,1,12,,,1
219997,2,,1,12,,,1
219998,2,,1,12,,,1
220089,2,,1,12,,,1
220090,2,,1,12,,,1
220091,2,,1,12,,,1
220092,2,,1,12,,,1
220097,2,,1,12,,,1
220093,2,,1,12,,,1
220094,2,,1,12,,,1
220095,2,,1,12,,,1
220096,2,,1,12,,,1
220098,2,,1,12,,,1
220099,2,,1,12,,,1
220100,2,,1,12,,,1
220101,2,,1,12,,,1
220102,2,,1,12,,,1
220103,2,,1,12,,,1
220104,2,,1,12,,,1
220105,2,,1,12,,,1
220106,2,,1,12,,,1
220071,2,,1,12,,,1
220072,2,,1,12,,,1
220073,2,,1,12,,,1
220074,2,,1,12,,,1
220079,2,,1,12,,,1
220075,2,,1,12,,,1
220076,2,,1,12,,,1
220077,2,,1,12,,,1
220078,2,,1,12,,,1
220080,2,,1,12,,,1
220081,2,,1,12,,,1
220082,2,,1,12,,,1
220083,2,,1,12,,,1
220084,2,,1,12,,,1
220085,2,,1,12,,,1
220086,2,,1,12,,,1
220087,2,,1,12,,,1
220088,2,,1,12,,,1
1275,2,,25,4,3,5,1
13330,1,1,1,1,,18
22370,4,60,60,15,,,1,400
22369,4,60,60,15,,,1,400
22365,4,60,60,15,,,1,1094
22355,4,60,60,15,,,1,9
22349,4,60,60,15,,,1,9
22367,4,60,60,15,,,1,400
22357,4,60,60,15,,,1,9
22363,4,60,60,15,,,1,1094
22371,4,60,60,15,,,1,400
22364,4,60,60,15,,,1,1094
22360,4,60,60,15,,,1,1094
22353,4,60,60,15,,,1,9
22366,4,60,60,15,,,1,400
22359,4,60,60,15,,,1,1094
22352,4,60,60,15,,,1,9
22354,4,60,60,15,,,1,9
22351,4,60,60,15,,,1,400
22358,4,60,60,15,,,1,9
22372,4,60,60,15,,,1,400
22368,4,60,60,15,,,1,400
22361,4,60,60,15,,,1,1094
22350,4,60,60,15,,,1,1094
22356,4,60,60,15,,,1,9
22362,4,60,60,15,,,1,1094
20717,3,,63,4,1,10,1
271799,2,35,38,2,15,21,1
278191,1,,60,12,,,4,,,,20
15457,2,,28,4,1,3,1
226546,1,1,1,4,,12,1
20650,2,,60,4,4,10,1
20713,3,,63,4,3,10,1
271809,2,1,43,4,,11,1
271798,2,35,38,4,6,14,1
21141,,,1,12,,,4
6496,1,,1,12
277208,2,,45,4,,11,1
6522,1,,15,,5,,,,,,20
6443,1,,1,12,,,4,,,,20
918,1,,25,1,,18,1
6470,1,,1,7,6,,,,,,20
6468,3,18,23,4,2,6,2
6466,2,13,18,4,1,16,2
6467,2,16,21,4,2,10,2
22432,1,,1,12,,,4,,,,20
20003,3,,52,2,13,21,1
20005,3,,52,2,13,22,1
15063,3,53,58,4,2,10,2
15417,1,,50,7,6,,,,,,20
15062,3,55,60,4,2,7,2
2831,1,,1,12,,,4
286017,1,1,1,12,,,4,,,,6
19806,2,,45,15,,,1,,,,20
13584,3,,20,15,,,1,,,,,,17708
281168,3,,20,15,,,1,,,,,,1310329
10049,2,,25,2,15,13,1,256
2194,3,20,25,2,4,13,2
4845,1,,1,12,,,1
21130,1,,1,15,,,1
264360,1,,1,12,,,4,,,,10
23578,1,49,59,,1,,,,,,10
5051,1,,1,12,,,,,,,20
5478,1,15,25,,5,,,,,,20
5059,1,,1,12,,,4
286200,1,1,1,12,,,4
22892,1,1,1,12,,,4,,,,10
6182,1,5,10,4,,23
18984,2,,55,15,4,,3,,202,260
260823,2,60,60,15,4,,3,,202,300
11114,1,,1,12,,,4,,,,20
279171,1,,1,12,,,4
893,,,1,15,,,,,,,10
210053,1,1,1,12,,,4,,,,20
285951,1,,1,12,,,4
21023,1,45,55,,5,,,,,,20
2139,1,1,3,2,15,13
6625,1,,1,12,,,4
271732,2,,33,4,2,9,1
4851,1,1,1,12,,,1
4936,1,,8,4,1,8,1
275838,2,,58,4,,2,1
5458,1,,10,4,1,6,1
2781,,13,18,2,3,26
2843,1,,1,12,,,4,,,,20
5121,,,1,15,,,,,,,5
1835,1,1,5,4,2,6
210,1,1,5,4,2,8
1836,1,1,5,4,2,9
714,1,1,5,4,2,10
209,1,1,5,4,2,7
85,1,1,5,4,2,5
2591,,,9,15,,,,,,,5
2609,1,,1,12,,,4
2610,1,,1,12,,,4
271812,3,1,43,4,1,1,1
266251,1,,1,12,,,4,,,,20
11462,1,,1,12,,,4
7351,1,6,11,4,1,8
7350,1,5,10,4,1,9
6514,1,5,10,4,1,16
6515,1,6,11,4,1,10
6513,1,5,10,4,1,6
15932,2,7,12,4,,23,2
241652,1,,1,7,11,,,,,,20
4814,,,1,15,,,,,,,5
247240,1,12,22,,1,,,,,,5
3164,1,,1,12,,,4,,,,10
4388,1,,32,,14,,,,,160
17309,1,,1,12,,,4,,,,20
209031,1,1,1,15,,,1,8
273308,1,,1,12,,,4
221976,2,40,40,15,,,1
276202,2,40,45,4,,11,1
20769,1,,55,15,2,,,,,,,,25162
277226,2,,28,4,2,8,1
276782,1,1,1,2,14,21,4
239005,1,,1,12,,,4
246948,1,45,45,,2,,,,,,20
18746,1,,1,12,,,4
227370,4,,55,15,,,1
227345,4,,55,15,,,1
227392,4,,55,15,,,1
5455,1,,1,12,,,4
5456,1,,1,12,,,4
8548,1,,1,,8,,4
3897,1,,1,12,,,4
274041,1,,1,15
12778,1,,1,12
18234,,,1,15,,,,,,,5
6626,1,,1,12,,,4
7627,1,,1,,8,,4
19325,4,55,60,4,,11,1
21615,4,60,81,4,1,1,1
21563,4,60,60,4,,11,1
13702,1,,1,12,,,4,,,,20
21337,4,60,81,4,1,1,1,256
21338,4,60,78,4,1,8,1,256
21335,4,60,78,4,1,3,1,256
21334,4,60,88,4,1,20,1,256
21336,4,60,81,4,1,7,1,256
12352,1,,1,12,,,4
18630,1,,1,12,,,1
22348,3,,65,2,5,17,1
6252,1,,1,12,,,4,,,,20
249473,3,50,55,4,,12,1
213452,2,1,1,15,,,1,2
281359,1,,1,13,,,1,,,,5
19018,5,60,80,12,,,1
927,1,19,24,2,,13
3808,,29,34,4,3,6
3809,,27,32,4,3,8
3810,,33,38,4,3,9
8748,,25,30,4,3,1
3812,,31,36,4,3,10
3813,,30,35,4,3,7
3814,,34,39,4,3,3
3815,,28,33,4,3,5
2499,1,4,9,2,1,17
4962,1,,8,4,2,10,1
277241,2,40,45,4,4,7,1
3811,,32,37,4,1,16
2613,1,8,13,4,1,20
4314,2,17,22,4,1,3,2
263428,1,,6,2,19,26,1
12284,1,,1,12
21103,4,,1,15,,,1
21104,4,,1,15,,,1
21105,4,,1,15,,,1
21106,4,,1,15,,,1
21107,4,,1,15,,,1
21108,4,,1,15,,,1
21109,4,,1,15,,,1
21110,4,,1,15,,,1
21111,1,,1,12,,,1
6071,1,,1,12,,,4,,,,20
256057,1,,1,12,,,4
6190,1,,1,12,,,4
6668,2,,27,4,2,8,1
12217,1,25,35,,5,,,,,,20
250953,1,35,45,,1,,,,,,20
10742,2,,51,4,1,7,1
20622,4,60,71,4,,2,1
280369,1,1,1,12,,,4,,,,30
281307,2,,31,4,6,14,1
284844,1,,1,12,,,4
7131,1,,1,12,,,4,,,,20
3337,1,,1,12,,,4,,,,20
8367,3,46,51,4,3,5,2
8347,3,40,45,4,3,10,2
270114,2,,51,4,2,7,1
209872,1,1,25,15,,,1
209874,1,1,25,15,,,1
209873,1,1,25,15,,,1
18403,4,,65,4,,11,1
12143,1,,1,13,,,4
232414,4,60,79,12,,,4,1
271771,1,,1,12,,,4
279291,1,,1,12,,,4
19406,4,60,75,4,,12,1
21531,4,60,77,4,,2,1
16309,3,50,63,4,,2,1
10743,2,,51,4,3,1,1
8685,1,,1,12
272413,3,60,65,4,1,16,1
21394,4,60,67,4,1,16,1,1
21415,4,60,67,4,1,16,1,128
5405,1,,5,4,1,16,1
9233,1,40,50,,2,,,,,,20
3828,1,29,39,,2,,,,,,20
9154,1,36,46,,2,,,,,,20
9197,1,38,48,,2,,,,,,20
18294,1,35,45,,2,,,,,,20
5996,1,8,18,,2,,,,,,20
8827,1,24,34,,2,,,,,,20
10445,1,1,1,12,,,4
3556,2,,30,4,1,1,1,768
22423,4,60,88,4,4,9,1
22416,4,60,92,4,4,5,1
22421,4,60,88,4,4,10,1
22418,4,60,88,4,4,1,1
22417,4,60,88,4,4,7,1
22419,4,60,86,4,4,3,1
22420,4,60,86,4,4,8,1
22422,4,60,88,4,4,6,1
11176,1,,45,7,12,,,,,,20
221470,3,1,1,12,,,,,,,20
229894,2,,1,12,,,1,,,,20
221192,2,,1,15,4,,1
219446,1,,40,15,,,,,,,20
219447,1,,40,12,,,1
219402,1,,25,15,,,,,,,20
249234,2,43,48,2,19,26,2
219448,1,,40,12,,,1
4829,2,24,29,4,1,6,2
13463,1,,54,7,9,,,,,,20
221973,2,,40,15,,,1,256
227768,1,,1,12,,,4
12190,1,35,45,,1,,,,,,5
219491,1,,50,12,,,1
221972,2,,40,15,,,1,256
219444,1,,40,15,,,,,,,20
20381,2,,63,7,6,,,,,,20
20380,4,60,68,4,3,5,2
249454,3,45,50,2,10,17,1
221191,3,,1,13,,,1
221971,2,,40,15,,,1,256
22492,4,60,86,4,2,8,1
22494,4,60,88,4,2,6,1
22493,4,60,88,4,2,10,1
22490,4,60,88,4,2,1,1
22489,4,60,88,4,2,7,1
22491,4,60,86,4,2,3,1
22488,4,60,92,4,2,5,1
22495,4,60,88,4,2,9,1
4961,1,,10,2,10,17,1
10041,3,45,50,4,1,1,2
10019,3,40,45,4,1,10,2
10021,3,40,45,4,1,5,2
6666,2,,22,4,3,8,1
6836,1,,1,4,1,8
6293,,,1,15,,,,,,,10
8948,1,45,55,,5,,,,,,20
19936,,,1,15,,,,,,,10
5068,1,,1,12,,,4
16660,2,,27,4,6,14,1
7094,1,5,10,2,10,17
246165,2,,13,2,5,17,1
272127,1,,1,12,,,4
4585,,,1,15,,,,,,,5
3152,1,,9,4,2,10,1
272973,1,,1,12,,,4,,,,3
21532,4,60,77,4,2,8,1
238802,1,,1,13,,,4
22226,1,,1,12,,,4
277986,1,,1,12,,,4,,,,20
279991,1,,1,12,,,4,,,,20
4873,,,1,15,,,,,,,5
5317,2,,25,4,2,5,1
2687,1,5,15,,5,,,,,,20
5364,,,1,15,,,,,,,5
4872,,,1,15,,,,,,,5
19595,4,60,65,4,1,9,1
19596,4,50,55,4,1,9,1
19597,4,40,45,4,1,9,1
6737,2,,35,4,1,7,1
15399,2,,14,4,2,6,1
277256,2,40,45,2,19,26,1
277211,2,,46,4,1,1,1
20485,1,,1,12,,,4
1384,1,1,3,2,7,21
16888,1,,1,12,,,4
6438,,,1,15,,,,,,,5
537,,,1,15,,,,,,,5
1201,1,5,10,4,6,14
3467,1,,1,13,,,4
4779,,,1,15,,,,,,,10
277661,1,7,1,12,,,1
208192,1,1,1,15
208220,1,1,1,,8,,1,8
221289,4,1,1,15
20715,3,,63,4,2,8,1
14390,1,,1,4,1,6
14384,1,,1,4,1,8
14394,1,,1,2,2,15
14383,1,,1,4,1,9
14382,1,,1,4,1,5
14385,1,,1,4,1,16
14387,1,,1,4,1,10
14386,1,,1,4,1,1
14388,1,,1,4,1,7
14393,1,,1,4,6,14
14389,3,,1,4,1,3
14392,1,,1,2,10,17
14391,1,,1,2,7,13
6189,2,,24,4,3,3,1
15935,2,29,34,4,,23,2
274286,1,,1,12,,,4
10439,1,,1,12,,,4
207590,1,1,1,15
262764,1,,20,4,,19,1
4892,1,,1,12,,,4,,,,20
207110,1,1,1,,8,,1,8
9519,2,,36,4,1,8,1
5211,1,20,25,2,19,26
2876,1,,1,12,,,4,,,,20
3264,1,,1,12,,,4,,,,20
278242,1,,1,12,,,4,,,,8
20086,2,,52,2,16,25,1
286214,1,1,1,12,,,4,,,,20
16994,2,,60,4,2,10,1
16995,2,,60,4,2,3,1
15936,2,50,55,4,,23,2
7387,2,34,39,4,2,6,2
7390,2,35,40,4,2,8,2
7378,2,32,37,4,2,9,2
2250,1,,1,12,,,4
7374,2,30,35,4,2,5,2
7373,2,28,33,4,2,7,2
5669,1,,1,12,,,4
2928,1,,20,15,1,,,8,,,20
8924,1,,30,15,1,,,8,,,20
4921,1,,5,4,2,7,1
15455,2,,37,4,1,20,1
238681,1,60,60,,8,,1
2036,2,,18,4,2,10,1
4987,2,,45,2,7,13,1
18206,1,,1,12,,,1,,,,100
79,1,,5,4,1,7,1
6187,2,,17,4,6,14,1
3567,2,,19,2,3,26,1
5241,2,,18,2,19,26,1
4504,2,,31,4,1,16,1
274289,1,,1,12,,,4,,,,20
22173,1,,1,15,3,,,,,,20
6176,1,,5,4,6,14,1
61,1,,5,4,2,7,1
422,1,15,25,,5,,,,,,20
269502,2,53,58,4,4,5,2
275891,,,1,15,,,,,,,20
3339,1,,1,12,,,4
270868,3,1,1,15,4,,1
2907,2,,20,2,1,17,1
206381,2,1,1,4,9,28,1,64,,,,,410094
7970,1,,1,,8,,1
4591,,,1,15,,,,,,,5
280803,1,,30,15,2,,,,,,,,10705
3639,1,,1,12,,,4
6635,1,,1,,8,,1
5175,1,,4,15,1,,1
21318,2,,58,4,1,10,1
21311,2,,48,4,1,5,1
21185,4,,62,4,,23,1
9661,2,,43,4,6,14,1
7352,2,22,27,4,2,3,2
253999,2,30,35,4,1,7,2
208758,2,1,10,,8,,1,64,,,,,410107
20525,3,,52,4,,12,1
7061,2,34,39,4,1,6,2
254019,2,35,40,4,1,9,2
254017,2,34,39,4,1,10,2
254015,2,32,37,4,1,1,2
254033,2,36,41,4,1,3,2
254013,2,31,36,4,1,8,2
7051,2,29,34,4,1,5,2
254093,2,49,54,4,1,8,2
254077,2,47,52,4,1,6,2
254137,2,56,61,4,1,1,2
254131,2,55,60,4,1,9,2
254075,2,47,52,4,1,10,2
254125,2,53,58,4,1,7,2
254119,2,52,57,4,1,3,2
254121,2,54,59,4,1,5,2
21183,3,,66,4,1,5,1
2449,1,,5,7,9,,,,,,20
17073,4,60,66,2,5,17,1
288900,4,1,10,2,5,17,1
22468,4,60,86,4,3,8,1
22470,4,60,88,4,3,6,1
22469,4,60,88,4,3,10,1
22466,4,60,88,4,3,1,1
22465,4,60,88,4,3,7,1
22467,4,60,86,4,3,3,1
22464,4,60,92,4,3,5,1
22471,4,60,88,4,3,9,1
272022,3,,60,12,,,4
21180,4,,66,4,,12,1
21187,3,,62,4,1,16,1
7809,1,,30,4,,20
268346,1,,1,12,,,4,,,,20
8432,1,1,1,,8,,1
19170,4,60,70,2,4,13,2
7947,2,46,51,2,15,13,2
1410,1,,1,12,,,4
5100,1,,1,12,,,4
226207,1,1,1,15,,,1
226208,1,1,1,15,,,1
226209,1,1,1,15,,,1
226210,1,1,1,15,,,1
226211,1,1,1,15,,,1
226212,1,1,1,15,,,1
226213,1,1,1,15,,,1
206985,2,3,5,,8,,1,64,,,,,410103
210589,2,1,1,,8,,1,64,,,,,410099
226214,1,1,1,15,,,1
211940,3,59,64,2,6,17,1
21946,1,,1,12,,,1
13354,1,,1,12,,,1,,,,20
9528,1,,1,12,,,4
269327,,1,1,2,6,17
1566,2,,17,2,8,17,1
17704,2,33,38,2,,13,2
251485,2,,24,2,15,13,1
7334,2,,28,4,1,20,1
6285,1,,1,12,,,4
13289,1,,1,12,,26,4
8647,1,,1,12,,,1
17198,1,1,10,,5,,,,,,20
10465,1,,50,12,,,4
12144,1,,1,13,,,1
12286,1,,1,12
19236,3,,1,12
221297,3,,1,15
19275,3,,1,12
221306,3,,1,15
221288,3,,1,15
19284,3,,1,12
19265,3,,1,12
221279,3,,1,15
286328,,,1,15,,,,,,,20
6620,1,,1,12
1183,1,,10,4,1,9,1
280608,1,1,1,12,,,4,,,,12
13149,1,,1,,8,,1
4105,1,,1,12,,,4,,,,20
20015,,,1,15,,,,,,,10
7609,2,30,35,4,,23,2
5776,1,,5,2,10,17,1
21745,1,,1,,8,,1,,,,20
263332,2,,13,4,1,20,1
23435,1,1,1,,8,,1,,,,20
13305,1,,1,13,,,,,,,20
281586,3,1,60,2,4,21,1
279254,4,60,65,4,2,7,2
279252,4,60,65,4,2,6,2
4473,1,,1,12,,,4
19100,3,60,65,2,15,13,1
6718,1,,1,12,,,4,,,,20
263425,1,,10,4,1,9,1
17126,1,24,1,12,,,4,520
15940,2,57,62,4,,23,2
5321,2,,20,2,7,13,1
11420,,,1,15,,,,,,,10
7069,1,,25,7,10,,,,,,20
281371,2,,61,15,4,,1
209058,1,1,1,15,,,1,384
7067,1,,25,7,10,,,,,,20
220510,1,1,1,12,,,4,64,,,3
7068,1,,25,7,10,,,,,,20
18567,1,,60,7,7,,,,,,10
20682,4,60,65,4,,11,1
213558,1,1,1,12
11267,1,,1,12,,,4
18262,2,50,60,,8,,,,,,20
287980,2,1,60,,8,,1,,,,20
7070,1,,25,7,10,,,,,,20
280696,3,1,40,4,6,14,1
19267,4,1,1,12
235276,4,1,1,15
17771,5,,60,7,7,,,,,,20
18562,4,,60,7,7,,,,,,20
257342,2,,13,4,3,7,1
4835,2,25,30,4,3,3,2
8949,1,27,37,,2,,,,,,20
13453,1,45,55,,2,,,,,,20
210708,1,20,25,,8,,,,,,5
250328,1,55,55,,2,,,,,,20
8951,1,29,39,,2,,,,,,20
250350,1,55,55,,2,,,,,,20
6373,1,18,28,,2,,,,,,20
250334,1,45,45,,2,,,,,,20
17708,1,28,38,,2,,,,,,20
6662,1,8,18,,2,,,,,,20
9187,1,38,48,,2,,,,,,20
13445,1,43,53,,2,,,,,,20
250335,1,55,55,,2,,,,,,20
9179,1,37,47,,2,,,,,,20
250347,1,55,55,,2,,,,,,20
9206,1,48,48,,2,,,,,,20
21546,1,40,50,,2,,,,,,20
210712,1,1,1,,8,,1
250354,1,45,45,,2,,,,,,20
3390,1,18,28,,2,,,,,,20
3389,1,16,26,,2,,,,,,20
3825,1,25,35,,2,,,,,,20
250353,1,25,25,,2,,,,,,20
250345,1,25,25,,2,,,,,,20
2457,1,2,12,,2,,,,,,20
5997,1,1,5,,2,,,,,,20
247755,1,1,5,,2,,,,,,20
2458,1,2,12,,2,,,,,,20
250344,1,5,5,,2,,,,,,20
2454,1,1,5,,2,,,,,,20
250343,1,55,55,,2,,,,,,20
3391,1,20,30,,2,,,,,,20
3497,1,,1,12,,,4
250338,1,55,55,,2,,,,,,20
9264,1,40,50,,2,,,,,,20
250346,1,45,45,,2,,,,,,20
250349,1,45,45,,2,,,,,,20
3495,1,,1,12,,,4
250351,1,55,55,,2,,,,,,20
13452,1,46,56,,2,,,,,,20
250337,1,55,55,,2,,,,,,20
250329,1,55,55,,2,,,,,,20
13447,1,38,44,,2,,,,,,20
250348,1,55,55,,2,,,,,,20
250336,1,55,55,,2,,,,,,20
3383,1,10,20,,2,,,,,,20
286310,,,1,15,,,,,,,20
247862,1,7,1,12,,,1
260182,2,,52,4,2,6,1
219490,1,,50,12,,,1
15968,2,59,64,4,,23,2
21536,1,,1,15,3,,,,,,20
21713,1,,1
21540,2,40,40,15,,,1
5493,1,,1,12,,,4
6966,2,,15,2,,21,1,1
272401,4,60,60,4,2,6,1,1024
6969,2,,15,2,15,13,1,1
6968,2,,15,2,4,21,1,1
6808,1,,1,12,,,4,,,,20
6967,2,,15,2,7,21,1,1
6809,1,,1,12,,,4
269501,2,55,60,4,1,9,2
5330,1,,1,12,,,4,,,,20
4492,1,,1,12,,,4,,,,20
4493,1,,1,12,,,4
5604,2,,13,2,19,26,1
203750,1,1,1,,8,,1,8
2834,1,,1,12,,,4,,,,20
21988,1,,1,12,,,4
15979,2,37,42,4,,23,2
217718,1,,1,15,,,1
232455,7,,1,7,11,,1
232456,7,,1,7,11,,1
232454,7,,1,7,11,,1
232457,7,,1,7,11,,1
2309,2,10,15,4,2,8,2
2310,2,8,13,4,1,16,2
4239,2,8,13,4,2,10,2
4242,2,10,15,4,2,7,2
2300,2,7,12,4,2,5,2
2435,1,45,50,4,1,5
3587,1,45,50,4,1,6
2438,1,45,50,4,1,8
3588,1,45,50,4,1,9
2440,1,45,50,4,1,10
3892,1,45,50,4,1,1
270011,2,,21,4,1,7,1
2437,1,45,50,4,1,7
274795,1,,55,12,,,4,,,,20
219927,2,1,50,12,,,1,,,,2500
19065,3,,59,4,,11,1
8048,1,,1,,8,,4
10752,2,,55,15,,,1
15795,2,,58,4,4,10,1
19037,2,,48,4,4,3,1
221471,2,,55,15,,,1
284271,1,,1,15,,,1
260806,1,1,40,4,,12,1
5813,2,,32,2,8,17,1
4558,,,1,15
7767,1,1,1,12,,,4
7766,1,1,1,12,,,4
12922,1,,1,,8,,1
12346,1,,1,12,,,4
15844,1,,1,12,,,4
11914,1,,1,,8,,1,,,,20
13187,1,,1,12,,,4
8430,,,1,15,,,,,,,10
15842,1,,1,12,,,4
13186,1,,1,12,,,4
21173,1,,1,15
21174,1,,1,15
12771,1,52,52,12,,,1
276273,3,1,1,4,,23,1
13189,1,,1,12,,,4
5229,1,,38,,8
5431,,,1,15,,,,,,,5
9283,1,,1,12,,,4
5223,1,,28,,8
5227,1,,37,,8
5406,1,,1,,8
281229,1,,1,12,,,4
268548,1,7,7,12,,,1
11953,1,,1,,8,,1,,,,20
7768,1,1,1,12,,,4
232358,4,60,79,12,,,1,2
12350,1,,1,12,,,4
10457,,,1,15,,,,,,,5
11948,1,,1,,8,,1,,,,20
15042,1,,1,12,,,4
7866,1,,1,12,,,1
19935,,,1,15,,,,,,,10
3371,1,,1,7,11,,,,,,20
10687,1,,1,,8,,1
10688,1,,1,,8,,1
10689,1,,1,,8,,1
10690,1,,1,,8,,1
5368,,,1,15,,,,,,,5
14338,1,,1,12,,,4
16974,1,,1,12,,,4
263029,1,1,60,12,,,4
12262,1,,1,12,,,4
21830,1,,1,15,3,,,,,,10
13188,1,,1,12,,,4
269681,3,40,40,15,5,,3,,,1,,,1286024
263407,2,,15,2,8,17,1
263406,2,,15,4,1,8,1
273875,2,,15,4,2,8,1
4765,2,9,14,2,7,21,2
10700,2,,45,4,1,8,1
12288,1,,1,12,,,1
11230,1,,1,12,,,4
273589,1,1,1,,6,,,,,,20
273608,1,1,1,,6,,,,,,20
273610,1,1,1,,6,,,,,,20
273538,1,1,1,,6,,,,,,20
273515,1,1,1,,6,,,,,,20
273617,1,1,1,,6,,,,,,20
273489,1,1,1,,6,,,,,,20
273474,1,1,1,,6,,,,,,20
273481,1,1,1,,6,,,,,,20
273618,1,1,1,,6,,,,,,20
273568,1,1,1,,6,,,,,,20
273567,1,1,1,,6,,,,,,20
273622,1,1,1,,6,,,,,,20
273621,1,1,1,,6,,,,,,20
273465,1,1,1,,6,,,,,,20
273601,1,1,1,,6,,,,,,20
273562,1,1,1,,6,,,,,,20
273537,1,1,1,,6,,,,,,20
273556,1,1,1,,6,,,,,,20
273555,1,1,1,,6,,,,,,20
273500,1,1,1,,6,,,,,,20
273512,1,1,1,,6,,,,,,20
273503,1,1,1,,6,,,,,,20
273479,1,1,1,,6,,,,,,20
273530,1,1,1,,6,,,,,,20
273478,1,1,1,,6,,,,,,20
289559,1,1,1,,6,,,,,,20
273557,1,1,1,,6,,,,,,20
273523,1,1,1,,6,,,,,,20
273597,1,1,1,,6,,,,,,20
273614,1,1,1,,6,,,,,,20
273535,1,1,1,,6,,,,,,20
273616,1,1,1,,6,,,,,,20
273545,1,1,1,,6,,,,,,20
273606,1,1,1,,6,,,,,,20
273525,1,1,1,,6,,,,,,20
273542,1,1,1,,6,,,,,,20
273539,1,1,1,,6,,,,,,20
273575,1,1,1,,6,,,,,,20
273458,1,1,1,,6,,,,,,20
273522,1,1,1,,6,,,,,,20
273613,1,1,1,,6,,,,,,20
273504,1,1,1,,6,,,,,,20
273615,1,1,1,,6,,,,,,20
273496,1,1,1,,6,,,,,,20
273476,1,1,1,,6,,,,,,20
273486,1,1,1,,6,,,,,,20
273490,1,1,1,,6,,1,,,,20
273574,1,1,1,,6,,,,,,20
273470,1,1,1,,6,,,,,,20
273461,1,1,1,,6,,,,,,20
273612,1,1,1,,6,,,,,,20
273611,1,1,1,,6,,,,,,20
273467,1,1,1,,6,,,,,,20
273464,1,1,1,,6,,,,,,20
273471,1,1,1,,6,,,,,,20
273596,1,1,1,,6,,,,,,20
273502,1,1,1,,6,,,,,,20
273505,1,1,1,,6,,,,,,20
273510,1,1,1,,6,,,,,,20
273620,1,1,1,,6,,,,,,20
273626,1,1,1,,6,,,,,,20
273625,1,1,1,,6,,,,,,20
273546,1,1,1,,6,,,,,,20
273548,1,1,1,,6,,,,,,20
273547,1,1,1,,6,,,,,,20
273635,1,1,1,,6,,,,,,20
273511,1,1,1,,6,,,,,,20
273501,1,1,1,,6,,,,,,20
273558,1,1,1,,6,,,,,,20
273459,1,1,1,,6,,,,,,20
273492,1,1,1,,6,,,,,,20
273491,1,1,1,,6,,,,,,20
273469,1,1,1,,6,,,,,,20
273466,1,1,1,,6,,,,,,20
273517,1,1,1,,6,,,,,,20
273593,1,1,1,,6,,,,,,20
273560,1,1,1,,6,,,,,,20
273559,1,1,1,,6,,,,,,20
273460,1,1,1,,6,,,,,,20
273462,1,1,1,,6,,,,,,20
273497,1,1,1,,6,,,,,,20
273591,1,1,1,,6,,,,,,20
273475,1,1,1,,6,,,,,,20
273540,1,1,1,,6,,,,,,20
273534,1,1,1,,6,,,,,,20
273526,1,1,1,,6,,,,,,20
273604,1,1,1,,6,,,,,,20
273499,1,1,1,,6,,,,,,20
273588,1,1,1,,6,,,,,,20
273508,1,1,1,,6,,,,,,20
273518,1,1,1,,6,,,,,,20
273584,1,1,1,,6,,,,,,20
273585,1,1,1,,6,,,,,,20
273551,1,1,1,,6,,,,,,20
273528,1,1,1,,6,,,,,,20
273477,1,1,1,,6,,,,,,20
273483,1,1,1,,6,,,,,,20
273488,1,1,1,,6,,,,,,20
273482,1,1,1,,6,,,,,,20
273468,1,1,1,,6,,,,,,20
273463,1,1,1,,6,,,,,,20
273519,1,1,1,,6,,,,,,20
273586,1,1,1,,6,,,,,,20
273587,1,1,1,,6,,,,,,20
273552,1,1,1,,6,,,,,,20
273527,1,1,1,,6,,,,,,20
273524,1,1,1,,6,,,,,,20
273619,1,1,1,,6,,,,,,20
273520,1,1,1,,6,,,,,,20
273595,1,1,1,,6,,,,,,20
273581,1,1,1,,6,,,,,,20
273495,1,1,1,,6,,,,,,20
273580,1,1,1,,6,,,,,,20
273549,1,1,1,,6,,,,,,20
273550,1,1,1,,6,,,,,,20
273582,1,1,1,,6,,,,,,20
273494,1,1,1,,6,,,,,,20
273594,1,1,1,,6,,,,,,20
274426,1,1,1,,6,,,,,,20
273493,1,1,1,,6,,,,,,20
273544,1,1,1,,6,,,,,,20
273624,1,1,1,,6,,,,,,20
273543,1,1,1,,6,,,,,,20
273579,1,1,1,,6,,,,,,20
273516,1,1,1,,6,,,,,,20
273529,1,1,1,,6,,,,,,20
273583,1,1,1,,6,,,,,,20
273623,1,1,1,,6,,,,,,20
273578,1,1,1,,6,,,,,,20
273633,1,1,1,,6,,,,,,20
273634,1,1,1,,6,,,,,,20
273632,1,1,1,,6,,,,,,20
273631,1,1,1,,6,,,,,,20
273630,1,1,1,,6,,,,,,20
273599,1,1,1,,6,,,,,,20
273598,1,1,1,,6,,,,,,20
273600,1,1,1,,6,,,,,,20
273605,1,1,1,,6,,,,,,20
273602,1,1,1,,6,,,,,,20
273536,1,1,1,,6,,,,,,20
273532,1,1,1,,6,,,,,,20
273554,1,1,1,,6,,,,,,20
273592,1,1,1,,6,,,,,,20
273513,1,1,1,,6,,,,,,20
273484,1,1,1,,6,,,,,,20
273485,1,1,1,,6,,,,,,20
273498,1,1,1,,6,,,,,,20
273480,1,1,1,,6,,,,,,20
273509,1,1,1,,6,,,,,,20
273521,1,1,1,,6,,,,,,20
273553,1,1,1,,6,,,,,,20
273573,1,1,1,,6,,,,,,20
273566,1,1,1,,6,,,,,,20
273533,1,1,1,,6,,,,,,20
273590,1,1,1,,6,,,,,,20
273531,1,1,1,,6,,,,,,20
273607,1,1,1,,6,,,,,,20
273609,1,1,1,,6,,,,,,20
273541,1,1,1,,6,,,,,,20
273571,1,1,1,,6,,,,,,20
273561,1,1,1,,6,,,,,,20
273627,1,1,1,,6,,,,,,20
273506,1,1,1,,6,,,,,,20
273507,1,1,1,,6,,,,,,20
273487,1,1,1,,6,,,,,,20
273564,1,1,1,,6,,,,,,20
273577,1,1,1,,6,,,,,,20
273576,1,1,1,,6,,,,,,20
273472,1,1,1,,6,,,,,,20
273473,1,1,1,,6,,,,,,20
273628,1,1,1,,6,,,,,,20
273629,1,1,1,,6,,,,,,20
273570,1,1,1,,6,,,,,,20
273572,1,1,1,,6,,,,,,20
273514,1,1,1,,6,,,,,,20
273563,1,1,1,,6,,,,,,20
273565,1,1,1,,6,,,,,,20
273569,1,1,1,,6,,,,,,20
4529,1,,1,12,,,4
10697,2,,60,2,15,13,1
10698,2,,60,2,10,17,1
10696,2,,60,2,7,21,1
12776,3,51,56,2,5,17,2
18724,4,60,71,12,,,1,4
273857,1,,55,12,,,4
20029,1,,1,12,,,4,,,,20
235790,2,,1,12,,,4
16208,1,,1,12,,,4
6900,3,,38,4,1,20,1,256
260883,1,,1,12,,,4
263028,1,,60,12,,,4,,,,16
12810,1,,55,7,6,,,,,,20
279976,1,,4,,8,,,,333,20,20
22246,2,,45,1,3,18,2
16603,1,,1,12,,,4
22248,2,,55,1,3,18,2
12734,1,,1,12,,,1,,,,10
4639,1,,1,12
228978,3,60,60,,8,,1,,333,290,20
228979,4,,60,9,8,,1,,333,290,,,463866
215141,4,,46,9,8,,1,,333,225,,,439156
217308,2,40,40,,8,,1,,333,225,5
267361,1,,1,12,,,4
19610,2,,60,4,,2,1,1024
19611,3,,60,4,,2,1,1024
19612,3,,68,4,,2,1,1024
4979,2,,42,4,1,9,1
12655,1,,55,7,7,,,,,,20
12618,3,58,63,4,4,5,2
12620,3,57,62,4,4,1,2
12619,3,58,63,4,4,7,2
18769,3,50,60,12,,,,,164,300
18770,3,50,60,12,,,,,164,300
18771,3,50,60,12,,,,,164,300
4791,1,25,35,,5,,,,,,20
4322,2,28,33,4,1,1,2
271624,2,1,1,15,4,,1,,333,300
270880,2,1,1,15,4,,1
215458,1,,1,15,,,,8
215459,1,,1,15,,,,8
215460,1,,1,15,,,,8
20023,1,,1,12,,,4,,,,20
277286,2,1,23,2,1,17,1
17409,2,54,54,12,,,1
9589,1,,1,12,,,4,,,,20
17346,1,,1,12,,,4
5796,1,,1,12,,,4,,,,20
9555,1,,1,12,,,4
9558,1,,1,12,,,4
9560,1,,1,12,,,4
9550,1,,1,12,,,4
9559,1,,1,12,,,4
9551,1,,1,12,,,4
9554,1,,1,12,,,4
20404,1,,1,12,,,4,,,,250
277229,2,40,45,4,3,5,1
18209,1,,42,,8,,1
6747,2,,40,4,3,3,1
6667,2,,27,4,1,16,1
5324,2,,16,2,4,21,1
10647,1,,50,7,1,,,,,,20
11199,1,1,1,4,6,14
11200,1,1,1,4,6,14
11201,1,1,1,4,6,14
271625,2,1,1,15,4,,1,,202,300
220775,2,1,1,12,,,1,,,,5
270881,2,1,1,15,4,,1
210250,1,1,20,4,,11,1
210251,1,1,20,4,,11,1
255403,1,1,1,12,,,4,,,,3
21344,4,60,78,4,1,8,1,128
21347,4,60,81,4,1,1,1,128
21346,4,60,81,4,1,7,1,128
21343,4,60,88,4,1,20,1,128
21345,4,60,78,4,1,3,1,128
10702,2,,43,4,2,8,1
272428,3,60,65,4,8,28,1
13724,1,45,55,,5,,,,,,20
271903,3,48,53,4,,12,1
271905,3,33,38,4,,12,1
250595,3,57,62,4,4,5,1
250597,3,58,63,4,4,1,1
250596,3,58,63,4,4,7,1
271765,1,1,1,,8,,1
271731,1,1,1,,8,,1
271744,1,1,1,,8,,1
271755,1,1,1,,8,,1
279182,1,1,1,,8,,1
3070,1,,5,4,1,16,1
3706,1,30,30,12,,,1
235788,1,,1,12,,,4
213565,1,1,1,15,,,1
271220,1,,1,12,,,4,,,,3
209030,1,,1,13,,,1,8
11617,1,,1,12,,,4
11682,1,,1,12,,,4
277204,2,,23,4,,2,1
227376,4,,55,15,,,1
227351,4,,55,15,,,1
227398,4,,55,15,,,1
11872,2,,54,4,4,8,1
2024,1,16,21,2,8,17
274958,1,1,1,12,,,1
234818,1,1,1,12,,,1
20031,1,55,65,,5,,1,,,,20
8923,1,,50,15,1,,,8,,,20
7082,2,,55,7,10,,,,,,20
273129,2,,60,15,1,,,,,,20
7076,2,,55,7,10,,,,,,20
7078,2,,55,7,10,,,,,,20
10663,1,,1,,8,,4
257348,3,,60,5,,,,,,,20
3622,1,,1,12,,,4
2930,1,,22,15,1,,,8,,,20
11129,1,,1,12,,,4,,,,20
6851,1,,1,,8,,4
19017,5,,1,12,,,4
18815,4,60,75,4,,12,1
12808,2,,55,7,10,,,,,,20
7080,2,,55,7,10,,,,,,20
21145,1,,1,12,,,4
281258,2,,33,4,,2,1
284705,1,,1,12,,,4,,,,20
284151,1,,1,12,,,4,,,,12
284150,1,,1,12,,,4,,,,20
284146,1,,1,12,,,4,,,,20
9278,1,,1,12,,,4,,,,20
9565,1,,1,12,,,4
9553,1,,1,12,,,4
5867,1,,1,12,,,4
9566,1,,1,12,,,4
9567,1,,1,12,,,4
9564,1,,1,12,,,4
6852,1,,1,,8,,4,,,,20
22754,1,,1,12,,,1
15989,2,60,65,4,,23,2
274165,1,,60,12,,,1,,,,20
279255,4,60,65,4,3,3,2
5760,2,,60,15,,,,,,,,225
270046,2,,30,4,1,3,1
11873,2,,56,4,1,16,1
4430,2,,43,4,,2,1
228105,4,,60,12,,,1
285960,1,,1,12,,,4
5323,2,,25,4,,23,1
19129,2,,49,4,1,20,1
7738,2,,18,4,1,10,1
11024,1,,1,12,,,1
11020,1,,1,12,,,1
279262,4,60,65,4,6,14,2
276896,3,1,1,15,4,,1
274760,3,50,55,4,,12,1
274759,3,50,55,4,,12,1
15788,1,,1,12,,,4
18287,1,,1,,5,,,,,,20
19123,2,,48,4,1,10,1
220348,1,,50,5,,,1
11404,1,,1,12,,,,,,,10
18951,2,,50,4,,12,1
11242,1,,1,12
263426,1,,10,4,3,10,1
6658,1,,1,12,,,4
281305,2,,31,4,1,16,1
5246,2,,30,2,19,26,1
278049,1,,1,12,,,1
278398,1,,1,12,,,4,,,,6
11909,2,,55,4,2,6,1
4109,2,,41,4,2,8,1
275682,1,,1,15,2,,,,,,,,1297608
8444,1,,1,,8
269351,1,,1,12,,,4
4818,2,19,24,2,8,17,2
3277,1,,5,2,10,17,1
286176,1,,1,12,,,4
18752,1,,1,12,,,4,2
7066,1,22,27,4,1,20
281294,2,,25,4,,23,1
279974,1,,40,,8,,,,185,220,20
16072,1,,30,9,5,,,,185,125
16084,1,,30,9,7,,,,2942,125
16083,1,20,30,9,9,,,,356,125
271654,1,,1,12,,,4,,,,20
268912,1,5,15,,5,,,,,,5
268913,1,5,15,,5,,,,,,5
3465,2,,36,6,3,24,,,,,200
10683,1,,55,1,,18,1
11324,1,,45,1,,18,1
16057,1,,35,1,,18,1
271716,3,,33,4,1,16,1
221978,1,,10,15,,,1,,,,,,445459
7229,2,,13,4,3,5,1
271770,1,,1,12,,,4
278403,1,,1,12,,,4
10579,3,37,42,6,2,24,,,,,200
1178,1,,8,,8,,,,,,20
276145,1,,60,,,,4,,,,20
4384,1,,30,,,,,,202,150,5
5105,1,,20,15,,,,,,,20
5021,1,,1,12,,,4
239017,2,1,1,7,8,,,,,,20
13202,1,,1,12,,,4
263408,1,2,5,4,2,5,1
7296,,,1,15,,,,,,,5
254553,1,,1,12,,,4
22115,1,,1,12,,,1
8643,1,,1,12,,,1
274026,3,,1,15,4,,1
210953,1,1,25,12,,,1
285808,1,,1,12,,,4
4903,1,4,4,12,,,1
21221,4,60,60,12,,,1
23001,4,60,85,4,,12,1
285868,1,,1,12,,,4
271879,1,,1,12,,,4
11753,1,,1,12,,,1
21473,3,60,74,4,,12,1
267086,1,,1,12,,,4
2943,2,,31,4,,23,1
17204,5,,60,7,11,,1
23047,4,60,90,4,,12,1
17322,1,,1,12,,,4
212792,1,1,1,12,,,4
6797,2,,37,2,19,26,1
260821,2,60,60,4,,12,3
221325,1,,40,7,2,,1,,,,10
260802,1,1,39,4,,12,2
260795,1,1,31,,,,,,,,10
260817,1,1,60,,,,,,,,10
6714,1,10,25,,,,,,,,20
18588,1,30,40,,,,,,,,20
260819,2,55,60,4,,12,3
260801,1,1,39,7,1,,,,,,20
260803,1,1,40,,,,,,,,20
260829,2,55,60,4,1,6,2
260818,1,1,60,,,,,,,,10
260815,1,1,57,7,1,,,,,,20
260816,1,1,57,,,,,,,,10
260808,1,1,48,7,1,,,,,,20
260794,1,1,15,7,1,,,,,,20
13364,,,1,15,,,,,,,20
13307,1,,1,13,,,,,,,20
20221,5,60,60,15,,,1,,,,,,24576
279972,1,,4,,8,,,,197,20,20
279973,1,,4,,8,,,,197,20,20
20218,3,,59,4,1,16,1
11108,1,,1,12
1956,1,,1,12,,,4
3818,1,,32,7,9,,,,,,20
275895,,,1,15,,,,,,,20
9596,1,,1,12,,,4,,,,20
9620,1,,1,12,,,4
5820,2,,32,4,1,3,1
3450,2,,15,4,6,14,1
22347,3,,65,2,18,26,1
9647,2,,48,4,2,3,1
191312,4,60,60,4,,12,1
22950,1,1,1,12,,,4
286259,1,,1,12,,,4,,,,6
213369,3,,40,7,6,,,,,,20
4945,1,,9,,8,,1
273845,1,,1,12,,,4
277267,1,,1,12,,,4,,,,20
2528,1,41,46,2,7,21
19785,3,60,60,15,,,1,4
4517,1,,1,12,,,4
13843,1,,25,15,,23
13844,1,,25,15,,23
13842,1,,25,15,,23
13845,1,,25,15,,23
282559,,,50,15,,,,,,,5
281312,3,,32,2,10,17,1
5508,1,,1,12,,,4
219772,1,,50,12,,,1
251917,1,1,5,,8,,1,,,,20
11941,,,1,15,,,,,,,10
286311,,,1,15,,,,,,,20
3724,,,1,15,,,,,,,5
3723,,,1,15,,,,,,,5
3722,,,1,15,,,,,,,5
3725,,,1,15,,,,,,,5
227745,1,,50,12,,,1
227747,1,,50,12,,,1
286268,,,1,15,,,,,,,20
5390,1,,1,12,,,4
3876,1,,1,12,,,4
277190,1,1,1,12,,,1
21523,4,60,76,2,15,21,1
3627,1,,1,12,,,4
3632,1,,1,12,,,4
227285,1,,60,12,,,4,,,,20
9436,1,,1,12,,,4
5831,1,,1,12,,,4
275049,2,,46,4,6,14,1
275042,1,,20,4,,19,1
263930,1,38,1,12,,,1
13474,2,,56,2,3,26,1
11191,1,,10,4,1,8,1
3335,1,3,6,2,10,17
257340,1,,10,4,1,8,1
266148,1,,1,12,,,4,,,,20
221360,1,,50,12,,,4,,,,20
3721,1,,1,12,,,4
270065,2,,38,4,6,14,1
15586,1,,1,12,,,4,,,,10
11937,1,,1,15
22708,1,,1,12,,,4
13371,2,,58,4,,23,1
16762,1,,1,12,,,4
6086,1,,1,12,,,4
235334,1,,1,12,,,4
259892,2,,52,4,,2,1
6753,1,,1,12,,,4,,,,20
281038,1,,1,12,,,4
4190,1,22,27,4,2,5
3464,2,,35,6,2,24,,,,,200
4195,1,22,27,4,2,8
4194,1,22,27,4,2,9
8349,3,45,50,4,2,5,2
249698,1,47,1,12,,,1
277225,2,40,45,4,2,7,1
4196,3,25,30,4,2,3,2
11417,,,1,15,,,,,,,5
2777,,8,13,2,2,15
1413,,3,8,2,7,21
262640,1,,1,12,,,4,,,,20
266997,1,,60,12,,,4,,,,20
274396,1,,1,12,,,4,,,,12
268813,1,,1,12,,,4,,,,10
279269,4,60,65,4,1,16,2
3418,1,,1,12,,,4,,,,20
11514,1,,1,12,,,1,,,,20
248819,2,,60,7,11,,,,,,20
238797,1,,60,12,,,4,,,,3
21939,1,,1,12
18626,1,,1,12,,,4
248824,1,,60,7,6,,,,,,20
251983,1,1,1,12,,,4
11171,1,,1,12,,,4,,,,20
248825,1,,60,7,6,,,,,,20
220213,1,,1,12,,,4
3297,1,,1,12,,,4,,,,20
235471,1,1,1,12,,,4
10831,1,,1,12,,,1
11582,1,,1,15,,,1
277533,1,1,1,15
10832,1,,1,12,,,1
205183,1,,1,15,,,1
274412,1,,1,12,,,4,,,,8
273008,1,,1,12,,,4,,,,12
262913,1,,60,12,,,4,,,,20
247001,1,,60,12,,,4,,,,20
249695,1,,1,12,,,,,,,20
243266,1,,60,12,,,4,,,,20
254695,1,55,60,12,,,1
247000,1,,60,12,,,4,,,,20
239006,1,,60,12,,,4,,,,3
279271,4,60,65,1,1,18,2,256
14256,1,,50,7,5,,,,,,20
21341,3,,57,1,1,18,2,256
14108,2,52,57,4,1,8,2
18407,3,57,62,4,1,10,2
14111,2,53,58,4,1,1,2
14107,2,50,55,4,1,7,2
14106,2,56,61,4,1,20,2
14112,2,57,62,4,1,3,2
275837,2,,58,2,19,26,1
12647,1,,1,12,,,1
6250,1,,1,12,,,4,,,,20
276100,1,,60,12,,,4,,,,20
10834,1,,1,15,,,1
6988,1,,1,12,,,4
227359,4,,55,15,,,1
227337,4,,55,15,,,1
227383,4,,55,15,,,1
10438,1,,1,12,,,4
16314,1,,1,12,,,4
16313,1,,1,12,,,4
12445,1,,1,12
6640,1,,1,12,,,4,,,,20
13194,1,,1,12,,,4
13473,2,,54,4,,2,1
272020,3,,60,12,,,4
18501,1,,1,12,,,1
12230,1,,1,12,,,4,,,,20
3558,2,,25,4,1,20,1
267412,1,,1,13,,,4
7306,1,,1,12,,,4
4766,2,8,13,2,7,21,2
5419,1,,7,4,2,9,1
15313,1,19,24,4,2,3
20522,3,,52,2,10,17,1
16967,1,,40,15,,23,4
221317,1,1,50,,8,,1
9331,1,,1,12,,,4
22106,3,,65,4,2,6,1
22107,4,,60,4,2,8,1
22108,3,,65,4,2,9,1
22109,4,,60,4,2,1,1
22110,4,,55,4,2,10,1
22111,3,,66,4,2,7,1
22112,3,,65,4,2,3,1
22113,4,,60,4,2,5,1
277259,3,40,45,4,,23,1
279970,1,,28,,8,,,,171,140,20
15786,2,,59,4,2,5,1
208689,2,1,20,4,8,28,1,1024,,,,,410023
18355,3,55,60,4,,12,1,4
5013,1,5,15,,8,,,,,,10
209043,1,1,1,15,,,1,1024
21154,1,,1,4,5,20
21537,1,,55,,8,,1,,,,20
21747,1,,1,15,3,,,,,,20
13304,1,,1,13,,,,,,,20
74611,2,,1,15,2,,1,,,,,,104049
20908,1,,1,15,3,,,,,,20
21542,1,,1,4,5,20
21541,1,,1,4,5,20,1
21544,1,,1,4,5,20,1
21363,1,1,1,15,,,1
21157,1,,1,4,5,20,1
21538,1,,1,4,5,20,1
21539,1,,1,4,5,20,1
21543,1,,1,4,5,20,1
13157,1,,1,12,,,4,,,,20
21488,3,60,73,4,,12,1
6181,1,,1,12,,,4,,,,20
21647,4,60,77,4,,12,1
5583,1,,1,12,,,4,,,,20
277196,1,,15,12,,,4,,,,20
275671,2,,59,4,,23,1
213563,1,1,1,15,,,1
279969,1,,28,,8,,,,393,140,20
16466,4,60,74,4,3,5,1,4
16465,4,60,74,4,3,1,1,4
16468,4,60,74,4,3,3,1,4
17578,4,60,74,4,1,1,1,256
16441,4,60,74,4,1,1,1,128
16452,4,60,74,4,2,5,1,1024
16451,4,60,74,4,2,1,1,1024
16449,4,60,74,4,2,3,1,1024
17581,4,60,74,4,1,20,1,256
17580,4,60,74,4,1,3,1,256
17602,4,60,74,4,1,1,1,16
16473,4,60,74,4,4,5,1,2
16474,4,60,74,4,4,1,1,2
16476,4,60,74,4,4,3,1,2
16453,4,60,74,4,2,5,1,8
16457,4,60,74,4,2,3,1,8
16455,4,60,74,4,2,1,1,8
266427,1,36,1,12,,,1
267256,,,1,15,,,1
16477,4,60,74,4,4,5,1,1
16478,4,60,74,4,4,1,1,1
16480,4,60,74,4,4,3,1,1
17604,4,60,74,4,1,3,1,16
17605,4,60,74,4,1,20,1,16
16444,4,60,74,4,1,3,1,128
16443,4,60,74,4,1,20,1,128
221018,1,1,1,15,,,1
18232,1,,60,,14,,,,202,300
281634,3,,35,4,,11,1
8523,1,,1,12,,,4
10703,2,,45,2,15,13,1
5421,1,,45,,8,,1
16989,4,54,59,4,3,6,2
16988,4,57,62,4,3,3,2
4797,2,20,25,4,1,16,2
254041,3,40,45,4,1,6,1
17010,3,,60,7,11,,,,,,20
271894,1,,1,12,,,4
23246,1,,1,,8,,1,,,,20
18942,1,,1,12,,,,,,,100
4557,,,1,15,,,,,,,10
254099,3,50,55,4,1,10,1
254025,3,35,40,4,1,10,1
220166,1,,1,12,,,4,,,,5
12631,3,53,58,4,4,10,2
254111,3,50,55,4,1,8,1
254005,3,30,35,4,1,8,1
254085,3,47,52,4,1,6,1
12740,1,,1,12,,,4
238638,1,55,65,,5,,,,,,20
13930,1,35,45,,5,,,,,,20
253979,3,25,30,4,1,1,1
253905,3,15,20,4,1,5,1
253941,3,20,25,4,1,7,1
253983,3,25,30,4,1,1,1
253909,3,15,20,4,1,5,1
253945,3,20,25,4,1,7,1
253975,3,25,30,4,1,1,1
253901,3,15,20,4,1,20,1
253937,3,20,25,4,1,7,1
253981,3,25,30,4,1,1,1
253907,3,15,20,4,1,5,1
253943,3,20,25,4,1,7,1
253985,3,25,30,4,1,1,1
253911,3,15,20,4,1,5,1
253947,3,20,25,4,1,7,1
253977,3,25,30,4,1,1,1
253903,3,15,20,4,1,5,1
253939,3,20,25,4,1,7,1
18151,1,,1,12,,,4
7770,1,1,1,12,,,4
7769,1,1,1,12,,,4
17696,1,,1,12,,,4
12347,1,,1,12,,,4
15845,1,,1,12,,,4
7292,1,,1,12,,,4,,,,20
266426,1,,1,12,,,4,,,,20
5184,1,,1,12,,,4
11947,1,,1,12,,,4,,,,20
13191,1,,1,12,,,4
15843,1,,1,12,,,4
10662,1,,50,12,,,4
5868,1,,1,12,,,4
13190,1,,1,12,,,4
21171,1,,1,15
12567,1,,1,12,,,4
281228,1,,1,12,,,4
13193,1,,1,12,,,4
263030,1,1,60,12,,,4
5639,1,,1,12,,,4
11954,1,,1,12,,,4,,,,20
7771,1,1,1,12,,,4
3913,1,,1,12,,,4
11949,1,,1,12,,,4,,,,20
5645,1,,1,12,,,4
5188,1,,1,12,,,4
10691,1,,1,12,,,4
10692,1,,1,12,,,4
10693,1,,1,12,,,4
10694,1,,1,12,,,4
13192,1,,1,12,,,4
5476,1,5,15,,5,,,,,,20
1362,1,,1,12,,,4
19036,1,,1,12,,,4
3927,1,35,45,,5,,,,,,20
859,1,,17,4,,4,1
12237,1,,1,12,,,4,,,,20
8644,1,,1,12,,,1
12293,1,,1,12,,,4
4246,2,11,16,4,2,6,2
2307,2,13,18,4,2,8,2
2308,2,10,15,4,1,16,2
2312,2,10,15,4,2,10,2
5958,2,16,21,4,2,7,2
4243,2,12,17,4,2,5,2
15808,1,16,21,2,18,26
11304,2,14,19,2,2,15,2
13816,,47,52,2,7,21
5119,,,1,15,,,,,,,10
5386,1,,1,12,,,4,,,,20
3767,,,1,15,,,,,,,5
4023,,39,44,2,15,13
3010,,,1,15,,,,,,,5
237261,,,1,15,,,,,,,5
4560,1,1,6,2,7,13
11303,2,11,16,2,2,15,2
2321,1,,20,7,5,,,,,,20
226420,,,60,15,,,1,,,,5
1270,2,,15,4,1,16,1
6202,2,8,13,4,1,10,2
281285,2,,11,4,3,8,1
10500,2,,41,4,1,1,2,,202,205
1276,2,,27,4,6,14,1
6971,2,,31,4,3,1,1,1
6974,2,,31,4,3,10,1,1
6972,3,,30,4,3,5,1,1
6973,2,,29,4,3,7,1,1
6371,1,,25,7,11,,,,,,20
11946,2,47,52,4,,2,1
6049,1,23,33,,1,,,,,,5
189421,1,,1,15
189419,1,,1,15
189420,1,,1,15
6636,1,,1,,8,,1
997,1,1,1,2,7,21
5026,1,,1,12,,,4
5176,1,,10,15,1,,1
23327,1,1,1,,8,,1,,,,20
9246,1,,1,12,,,4
4625,1,,41,7,9,,,,,,20
6359,1,,25,7,11,,,,,,20
227801,2,,1,7,11,,1,,,,2500
4836,2,23,28,4,,23,2
250744,1,,60,12,,,4,,,,15
13699,1,,36,4,,,1
263436,2,,10,4,9,28,1,64
6482,2,,24,4,1,8,1
21569,1,,1,15,3
279968,1,,4,,8,,,,129,20,20
270110,2,,50,4,3,9,1
10660,1,,1,12,,,4
12896,1,,1,12,,,4
18434,3,58,63,4,2,9,1,1024
18436,3,45,50,4,2,9,1,1024
16497,3,58,63,4,2,9,1,8
18435,3,45,50,4,2,9,1,8
16532,3,58,63,4,3,9,1,68
18432,3,45,50,4,3,9,1,68
272581,3,45,50,4,3,9,1,68
18429,3,58,63,4,4,9,1,1
18430,3,45,50,4,4,9,1,1
272580,3,45,50,4,4,9,1,1
16486,3,58,63,4,1,9,1,400
18437,3,45,50,4,1,9,1,400
231843,1,1,1,,8,,1
10705,2,,47,4,1,9,1
279967,1,,4,,8,,,,356,20,20
206345,1,,1,12,,,4
3755,2,,32,2,,21,1
17058,1,,1,15,1,,,,,,20
5361,,,1,15,,,,,,,10
2763,,9,14,2,15,13
208773,1,1,1,,8,,1
279966,1,,60,,8,,,,356,300,20
6256,1,,1,2,20,17
279965,1,,28,,8,,,,356,140,20
19978,1,,1,15,,,1
217017,1,,1,15
274800,1,55,55,12,,,1
1322,1,,21,,8,,1,,,,10
209042,1,1,1,15,,,1,1024
5066,1,5,15,,5,,,,,,10
21188,4,60,66,2,5,17,1
17733,3,48,53,2,4,21,1
1480,2,,17,2,4,21,1
878,,,20,7,11,,,,,,10
19233,3,,1,12
221294,3,,1,15
19272,3,,1,12
221303,3,,1,15
221285,3,,1,15
19281,3,,1,12
19262,3,,1,12
221276,3,,1,15
4819,1,,1,12,,,4
274024,3,1,1,4,5,1,1
276065,1,1,1,12,,,4
5827,1,,1,12,,,4
4869,1,,1,12,,,4
6729,2,,38,2,19,26,1
239246,1,,1,12,,,1
8066,1,1,1,12,,,1
23176,1,,1,,8,,1,,,,20
19299,1,15,25,,5,,,,,,20
2594,1,,25,,5,,,,,,20
5234,1,,1,12,,,4
925,1,20,25,2,4,21
2521,1,31,36,2,8,17
253893,3,12,17,4,1,8,1
253953,3,20,25,4,1,1,1
4376,1,15,25,,14
253917,3,15,20,4,1,10,1
253965,3,22,27,4,1,5,1
12814,1,,1,12,,,4
253991,3,25,30,4,1,7,1
18169,2,,60,12,,,1
23184,1,50,1,12,,,1
23183,1,50,1,12,,,1
235789,1,,1,12,,,4
23179,1,50,1,12,,,1
23182,1,50,1,12,,,1
23181,1,50,1,12,,,1
23180,1,50,1,12,,,1
253929,3,17,22,4,1,6,1
282080,2,52,57,4,,11,2
281306,2,,31,4,,23,1
227767,1,,1,12,,,4,,,,10
766,1,2,7,2,4,21
250069,1,45,55,,5,,,,,,20
5845,1,15,25,,8,,4,,,,10
8051,1,,1,12,,,1
16979,4,57,62,4,1,10,2,912
19165,4,60,70,4,1,7,2
16980,4,56,61,4,1,3,2
19156,4,60,66,4,1,20,2
18263,4,60,64,4,1,9,2
5326,2,,18,2,19,26,1
4852,1,27,37,,,,,,,,5
1127,1,,20,,8,,1,,,,10
4960,1,,7,6,3,24,,,,,200
5140,1,,20,15,1,,,,,,20
4086,2,,37,2,3,26,1
5248,2,,37,2,19,26,1
8152,1,,40,7,11,,,,,,20
13513,1,50,60,,3,,,,,,20
13511,1,50,60,,3,,,,,,20
19115,2,,51,4,,23,1
8151,1,,40,7,11,,,,,,20
12813,1,,1,12,,,4
274273,2,55,60,,3,,,,,,20
274274,2,55,60,,3,,,,,,20
274275,2,55,60,,3,,,,,,20
274276,2,55,60,,3,,,,,,20
814,1,,1,7,1,,,,,,20
13506,1,50,60,,3,,,,,,20
2593,1,,15,,5,,,,,,20
13512,1,50,60,,3,,,,,,20
13510,1,50,60,,3,,,,,,20
4805,1,,1,12,,,4
5203,1,,1,12,,,4,,,,20
4986,1,,1,12,,,4
16007,3,56,61,2,3,26,2
231386,3,60,79,12,,,4,1
7340,1,,50,4,,11
8244,3,1,1,12,,,,,,,20
18624,1,,1,12,,,4
18623,1,,1,12,,,4
18622,1,,1,12,,,4
7271,1,,1,12,,,4,,,,20
11848,1,,5,4,1,6,1
3274,1,,5,4,1,8,1
6060,1,,5,4,1,9,1
3275,1,,5,4,1,10,1
3270,1,,5,4,1,5,1
20310,1,25,25,12,,,1
6766,1,25,25,12,,,1
3180,,,1,15,,,,,,,5
7307,1,,30,,8,,,,356,100,20
7348,2,20,25,4,2,10,2
258526,1,,1,7,1,,1
2649,,1,2,4,3,6
2650,,1,3,4,3,8
2651,,1,4,4,3,9
2652,,1,5,4,1,16
2653,,1,4,4,3,10
2654,,1,2,4,3,7
2656,,1,5,4,3,5
20562,1,,1,4,,1,1
20392,1,,1,4,,1,1
20565,1,,1,4,,1,1
20563,1,,1,4,,1,1
20569,1,,1,4,,1,1
20571,1,,1,4,,1,1
20567,1,,1,4,,1,1
20574,1,,1,4,,1,1
20561,1,,1,4,,1,1
20391,1,,1,4,,1,1
20566,1,,1,4,,1,1
20564,1,,1,4,,1,1
20570,1,,1,4,,1,1
20572,1,,1,4,,1,1
20568,1,,1,4,,1,1
20573,1,,1,4,,1,1
4471,1,,5,7,11
280413,1,,1,12,,,4,,,,20
280310,2,40,45,4,1,1,1,,202,200
249897,1,,50,15,,,1,,,,,,1250015
257274,1,,5,4,2,5,1
267336,1,,60,12,,,4,,,,10
13325,3,40,40,15,5,,1,,,,,,17458
11445,1,,1,12,,,4
11668,1,49,54,12,,,1
253595,1,,1,12,,,4,,,,10
253666,1,,1,12,,,4
263329,2,,9,2,4,13,1
4368,2,,20,4,1,1,2,,202,100
5363,,,1,15,,,,,,,5
282420,1,,1,12
21131,1,,1,15,,,1
20805,1,,1,15,,,1
21386,1,,1,15,,,1
21133,1,,1,15,,,1
219445,2,,40,15,,,,,,,20
5806,1,,1,12,,,4
5807,1,,1,12,,,4
6085,2,,13,4,2,5,1
48,,1,1,4,1,7
49,1,,1,4,,4
47,1,,1,4,1,8
21349,4,60,78,4,1,8,1,16
20009,1,,1,12
9684,2,,51,2,,21,1
18168,4,60,65,4,6,14,2,,202,300
252453,2,30,30,,6,,,,,,10
252437,2,15,15,,6,,,,,,10
252488,2,50,50,,6,,,,,,10
252463,2,40,40,,6,,,,,,10
7748,2,,45,4,6,14,1
3718,1,,1,12,,,4
3217,2,,15,4,1,6,1
16114,1,,1,12,,,4
271620,1,,1,12,,,4
1273,2,,25,4,3,5,1
279260,4,60,65,2,1,17,2
4604,1,1,5,,5,,,,,,20
281250,2,,11,4,1,16,1
2590,,,5,15,,,,,,,5
19587,4,60,65,4,2,9,1
19589,4,50,55,4,2,9,1
19590,4,40,45,4,2,9,1
270111,2,,51,4,2,7,1
49715,2,,1,4,5,1,1
262902,1,1,1,15,,,1,,,,20
208086,1,1,1,15
12324,1,,1,12,,,4
6534,1,,1,12,,,4
262896,1,1,1,15,,,1
239292,1,,1,,8,,4
247684,1,,1,12,,,1
277135,1,,10,12,,,4,,,,10
274719,2,,57,4,2,8,1
5883,1,,1,12,,,4,,,,20
6444,,,1,15,,,,,,,5
260247,1,1,1,15,,,1
13895,1,,60,4,,20
4334,1,,34,4,,4
20757,1,,60,9,8,,1,,333,300,,,25130
249537,3,,60,9,8,,1,,333,275,,,1248650
20756,1,,60,9,8,,1,,333,300,,,25129
228981,1,,55,9,8,,1,,333,275,,,463869
249521,3,,53,9,8,,1,,333,265,,,1249114
249512,2,,43,9,8,,1,,333,215,,,1248509
249507,3,,44,9,8,,1,,333,220,,,1249064
22392,1,,58,9,8,,1,,333,290,,,27837
241195,3,,80,9,8,,1,,333,280,,,1231139
242361,3,,80,9,8,,1,,333,280,,,1232172
249511,2,,42,9,8,,1,,333,210,,,1248510
6349,1,,20,9,8,,,,333,100,,,7793
11038,2,,22,9,8,,,,333,110,,,13380
249513,2,,44,9,8,,1,,333,220,,,1248511
16249,2,,60,9,8,,,,333,300,,,20036
16255,2,,62,9,8,,,,333,300,,,20035
249526,2,,60,9,8,,1,,333,300,,,1248636
249525,2,,60,9,8,,1,,333,300,,,1248607
274394,3,1,1,9,8,,1,,333,300,,,1219580
249523,2,,58,9,8,,1,,333,290,,,1248668
16247,2,,59,9,8,,,,333,295,,,20030
16245,2,,59,9,8,,,,333,295,,,20023
16215,2,,52,9,8,,,,333,260,,,20020
11167,2,,38,9,8,,,,333,190,,,13687
6377,2,,25,9,8,,,,333,125,,,7867
6376,2,,25,9,8,,,,333,125,,,7863
289560,2,,50,9,8,,,,333,280,,,1328948
16220,2,,55,9,8,,,,333,275,,,20024
249488,2,,38,9,8,,1,,333,190,,,1248497
11223,2,,47,9,8,,,,333,235,,,13931
249514,2,,48,9,8,,1,,333,240,,,1248500
16214,2,,51,9,8,,,,333,255,,,20008
274401,3,1,1,9,8,,1,,333,300,,,1220624
11204,2,,44,9,8,,,,333,220,,,13846
11225,2,,49,9,8,,,,333,245,,,13945
19447,1,,64,9,8,,1,,333,300,,,23802
249486,2,,1,9,8,,1,,333,140,,,1248460
11163,2,,34,9,8,,1,,333,170,,,13646
249489,2,,1,9,8,,1,,333,205,,,1248498
6375,2,,24,9,8,,,,333,120,,,7859
11101,2,,28,9,8,,,,333,140,,,13536
19446,1,,58,9,8,,1,,333,290,,,23801
249475,2,,18,9,8,,1,,333,90,,,1248459
249474,2,,14,9,8,,1,,333,70,,,1248458
6344,2,,17,9,8,,,,333,60,,,7766
6347,2,,19,9,8,,,,333,80,,,7782
249524,2,,59,9,8,,1,,333,295,,,1248599
249539,2,,60,9,8,,1,,333,300,,,1248665
249538,2,,60,9,8,,1,,333,300,,,1248661
16218,2,,54,9,8,,,,333,270,,,20009
16251,2,,60,9,8,,,,333,300,,,20011
16246,2,,59,9,8,,,,333,295,,,20010
249510,2,,44,9,8,,1,,333,220,,,1249071
16253,2,,62,9,8,,,,333,300,,,20025
6346,2,,19,9,8,,,,333,80,,,7776
16242,2,,58,9,8,,,,333,290,,,20028
16221,1,,55,9,8,,,,333,275,,,20026
6342,2,,12,9,8,,,,333,20,,,7443
215138,4,,46,9,8,,1,,333,225,,,435903
274399,3,1,1,9,8,,1,,333,300,,,1219587
20736,3,,70,9,8,,1,,333,300,,,25086
20732,1,,70,9,8,,1,,333,300,,,25081
229008,1,,70,9,8,,1,,333,300,,,25081
20733,1,,70,9,8,,1,,333,300,,,25082
229009,1,,70,9,8,,1,,333,300,,,25082
16216,2,,53,9,8,,,,333,265,,,20014
11206,2,,45,9,8,,,,333,225,,,13882
11098,2,,27,9,8,,,,333,135,,,13522
11039,2,,22,9,8,,1,,333,110,,,13419
20734,3,,70,9,8,,1,,333,300,,,25083
20735,3,,70,9,8,,1,,333,300,,,25084
16224,1,,57,9,8,,,,333,285,,,20015
11205,2,,45,9,8,,,,333,225,,,13868
11203,2,,43,9,8,,,,333,215,,,13841
249516,2,,50,9,8,,1,,333,250,,,1248528
249534,2,,60,9,8,,1,,333,300,,,1213626
20729,3,,70,9,8,,1,,333,300,,,25078
11152,2,,29,9,8,,,,333,145,,,13620
20728,3,,70,9,8,,1,,333,300,,,25074
16219,2,,54,9,8,,,,333,270,,,20012
16244,2,,59,9,8,,,,333,295,,,20013
20730,3,,70,9,8,,1,,333,300,,,25079
11151,2,,29,9,8,,,,333,145,,,13617
249536,2,,60,9,8,,1,,333,300,,,1213622
274424,2,,55,9,8,,1,,333,295,,,1294054
11150,2,,29,9,8,,,,333,145,,,13612
249535,2,,60,9,8,,1,,333,300,,,1248645
11226,2,,50,9,8,,,,333,250,,,13947
20727,3,,70,9,8,,1,,333,300,,,25073
11166,2,,40,9,8,,,,333,200,,,13698
20731,3,,70,9,8,,1,,333,300,,,25080
274398,3,1,1,9,8,,1,,333,300,,,1248640
20726,3,,70,9,8,,1,,333,300,,,25072
249504,2,,42,9,8,,1,,333,210,,,1249059
249505,2,,42,9,8,,1,,333,210,,,1249060
249503,2,,42,9,8,,1,,333,210,,,1249058
249502,2,,42,9,8,,1,,333,210,,,1249057
249496,2,,42,9,8,,1,,333,210,,,1249019
274392,3,1,1,9,8,,1,,333,300,,,1219578
274391,3,1,1,9,8,,1,,333,300,,,1219577
274393,3,1,1,9,8,,1,,333,300,,,1219579
274400,3,1,1,9,8,,1,,333,300,,,1220623
274395,3,1,1,9,8,,1,,333,300,,,1219581
11224,2,,47,9,8,,,,333,235,,,13933
16217,1,,53,9,8,,1,,333,265,,,20017
228982,3,,60,9,8,,1,,333,300,,,463871
11168,2,,39,9,8,,,,333,195,,,13689
11081,2,,22,9,8,,,,333,115,,,13464
11202,2,,42,9,8,,,,333,210,,,13817
16222,2,,56,9,8,,,,333,280,,,20016
19445,1,,58,9,8,,1,,333,290,,,23800
16252,2,,61,9,8,,,,333,300,,,20034
11208,2,,46,9,8,,,,333,230,,,13915
215129,4,,45,9,8,,1,,333,225,,,435481
11207,2,,53,9,8,,,,333,265,,,13898
241191,3,,80,9,8,,1,,333,280,,,1231128
241201,3,,80,9,8,,1,,333,280,,,1231164
18260,3,,60,9,8,,1,,333,300,,,22750
16223,2,,57,9,8,,,,333,285,,,20029
249479,2,,28,9,8,,1,,333,140,,,1248757
11164,2,,35,9,8,,,,333,175,,,13653
11165,2,,35,9,8,,,,333,175,,,13655
16254,3,,62,9,8,,,,333,300,,,20032
19449,1,,70,9,8,,1,,333,300,,,23804
19448,1,,66,9,8,,1,,333,300,,,23803
6348,2,,20,9,8,,,,333,90,,,7786
249480,2,,28,9,8,,1,,333,140,,,1248760
249481,2,,28,9,8,,1,,333,140,,,1248805
18259,3,,60,9,8,,1,,333,300,,,22749
19444,1,,58,9,8,,1,,333,290,,,23799
16250,2,,60,9,8,,,,333,300,,,20031
16248,2,,59,9,8,,,,333,295,,,20033
17725,2,,38,9,8,,,,333,190,,,21931
249519,3,,53,9,8,,1,,333,265,,,1249107
249482,3,,28,9,8,,1,,333,140,,,1248703
249522,2,,55,9,8,,1,,333,275,,,1248515
279299,4,,1,9,8,,1,,333,300,,,1306524
249529,3,,60,9,8,,1,,333,300,,,1249128
279300,4,,1,9,8,,1,,333,300,,,1306525
6222,2,,12,9,8,,,,333,60,,,7451
6343,2,,14,9,8,,,,333,60,,,7451
6345,2,,18,9,8,,,,333,90,,,7771
249515,2,,49,9,8,,1,,333,245,,,1248505
20754,1,,50,9,8,,,,333,250,,,25127
20753,1,,40,9,8,,,,333,200,,,25126
249530,3,,60,9,8,,1,,333,300,,,1249152
279297,4,,1,9,8,,1,,333,300,,,1306522
249494,3,,42,9,8,,1,,333,210,,,1249006
232610,1,,60,9,8,,1,,333,300,,,471400
20752,1,,30,9,8,,,,333,150,,,25125
20758,1,,15,9,8,,,,333,5,,,25124
249520,3,,53,9,8,,1,,333,265,,,1249112
249476,3,,26,9,8,,1,,333,130,,,1248752
249484,3,,28,9,8,,1,,333,140,,,1248745
249485,3,,28,9,8,,1,,333,140,,,1248748
249478,3,,26,9,8,,1,,333,130,,,1248755
19442,1,,58,9,7,,1,,2942,300,,,23787
8547,2,,50,9,7,,,,129,250,,,10844
249506,3,,44,9,8,,1,,333,220,,,1249061
16243,1,,58,9,8,,1,,333,290,,,20051
223163,2,,15,9,8,,3,,333,120,,,448624
11813,2,,53,9,8,,,,333,265,,,15596
249483,3,,28,9,8,,1,,333,140,,,1248739
279296,4,,1,9,8,,1,,333,300,,,1306521
249493,3,,42,9,8,,1,,333,210,,,1248974
249477,3,,26,9,8,,1,,333,130,,,1248754
279295,4,,1,9,8,,1,,333,300,,,1306520
249495,3,,42,9,8,,1,,333,210,,,1249015
249532,3,,60,9,8,,1,,333,300,,,1249154
279298,4,,1,9,8,,1,,333,300,,,1306523
249508,3,,44,9,8,,1,,333,220,,,1249069
249487,2,,37,9,8,,1,,333,185,,,1248461
249509,3,,44,9,8,,1,,333,220,,,1249070
20755,1,,55,9,8,,,,333,275,,,25128
5779,1,,5,2,8,17,1
3268,1,,5,2,15,13,1
18147,1,1,60,12,,,1,,,,100
3269,1,,5,2,4,21,1
3267,1,,5,2,7,21,1
20387,1,,1,12,,,4
4969,1,,10,4,3,9,1
23549,4,60,60,12,,,1
275842,,,1,15,,,,,,,10
281315,2,,16,4,1,10,1
19232,3,,1,12
221293,3,,1,15
19271,3,,1,12
221302,3,,1,15
221284,3,,1,15
19280,3,,1,12
19261,3,,1,12
221275,3,,1,15
12412,1,,1,12,,,4
12899,1,,1,12,,,4
267429,1,,60,12,,,4
275633,1,,57,,8,,1
3299,,,1,15,,,,,,,10
5448,,,1,15,,,,,,,20
11266,1,,1,12,,,4,,,,20
279450,2,40,1,15,4,,,,,,6
11471,1,,1,12,,,1
220375,1,,1,12,,,1
221355,1,,1,12,,,1
221353,1,,1,12,,,1
16662,1,,1,12,,,4
277129,1,,1,12,,,4
21146,1,,1,12,,,4
21147,1,,1,12,,,4
21148,1,,1,12,,,4
21149,1,,1,12,,,4
221354,1,,1,12,,,1
5844,1,,1,12,,,4
22727,5,60,60,15,,,1
2530,1,41,46,2,,21
12735,2,,1,12,,,1,,,,20
229055,,,1,15,,,,,,,20
3363,,1,3,4,1,6
3365,,1,5,4,1,9
1376,,1,5,4,1,16
1377,,1,3,4,1,10
1378,,1,2,4,1,7
1380,,1,4,4,1,20
1374,,1,4,4,1,8
250775,1,,60,12,,,4,,,,5
276066,1,1,1,12,,,4
270332,1,,1,15,4,,1
5634,1,20,30,,1,,,,,,5
287976,1,1,30,,1,,1,,,,20
19338,1,,1,12,,,4
270100,2,,47,4,2,9,1
263309,2,,11,4,2,8,1
11228,1,,1,15,,,1,,,,10
250940,1,25,55,,1,,,,,,20
271431,1,,1,12,,,4,,,,20
5810,1,,1,12,,,4
271657,1,,1,12,,,4,,,,20
252028,1,1,5,,5,,,,,,20
21212,1,40,40,,8,,1,,,,20
266156,1,,1,12,,,4,,,,10
267337,1,,60,12,,,4,,,,10
10338,1,,1,12,,,4
4541,1,5,15,,5,,,,,,20
22175,1,,1,15,3,,,,,,20
22177,1,,1,15,3,,,,,,20
23161,1,45,55,,8,,1,,,,20
210410,1,1,1,15,,,,,,,20
272028,3,,60,12,,,4
16605,2,,5,4,1,20,1,16
22260,1,,1,,8,,1,,,,100
23160,1,45,55,,5,,1,,,,20
22230,3,,52,4,1,16,1
249399,2,,25,7,9,,,,,,20
268811,1,,1,12,,,4,,,,20
6807,1,,35,,5,,,,,,20
242267,2,1,1,,8,,1
21142,1,,1,15
1436,2,,17,4,2,7,1
7377,2,31,36,4,1,16,2
18170,2,,60,12,,,1
4123,2,,37,4,3,3,1
3829,1,30,40,,8,,,,,,5
6050,1,28,38,,1,,,,,,5
13329,4,60,60,15,5,,3,,,1,,,17460
18363,3,54,60,12,,,,64
3854,2,35,40,2,8,17,2
5024,1,,15,15,1,,,,,,20
281281,2,,60,4,,2,1
2067,1,5,10,2,10,17
19103,3,60,65,2,,13,1
279393,3,,30,2,7,13,1
22502,4,60,88,4,1,6,1
22503,4,60,88,4,1,9,1
22498,4,60,88,4,1,1,1
22501,4,60,88,4,1,10,1
22497,4,60,88,4,1,7,1
23062,4,60,92,4,,11,1,128
22496,4,60,92,4,1,20,1
22500,4,60,86,4,1,8,1
22499,4,60,86,4,1,3,1
12797,3,58,63,2,7,13,2
281322,1,,9,4,2,8,1
2109,1,1,5,4,3,5
2259,1,3,8,2,4,21
2260,1,4,9,2,,21
2108,1,1,4,4,2,5
2258,1,3,8,2,7,21
2257,1,5,10,2,10,17
12436,1,,1,12,,,,,,,20
12334,1,,1,12,,,4,,,,20
5811,1,,1,12,,,4
15071,2,50,55,4,2,8,2
12430,1,,1,12,,,,,,,20
15070,2,54,59,4,2,10,2
15422,1,,50,7,6,,,,,,20
15069,2,52,57,4,2,7,2
15068,2,57,62,4,2,5,2
13870,2,47,53,4,1,10,2
13871,2,51,56,4,1,7,2
13868,2,46,51,4,1,20,2
13869,2,46,51,4,1,5,2
12736,1,,1,12,,,1,,,,10
19085,3,55,60,4,1,16,1
19096,3,55,60,4,,2,1
17442,1,,1,12,,,1
17850,1,,1,12,,,4
19046,3,,1,,8,,1
19031,1,,20,4,,19,1
19090,3,55,60,4,1,6,1
17504,1,,1,12,,,1,,,,100
17643,1,,1,12,,,1,,,,100
17690,2,,60,4,,12,1
17905,2,,60,4,,12,1
17906,2,,60,4,,12,1
17907,3,,60,4,,12,1
17908,3,,60,4,,12,1
17909,4,,60,4,,12,1
19089,3,55,60,4,2,6,1
19083,3,55,60,4,1,16,1
19095,3,55,60,4,,2,1
17503,1,,1,12,,,1,,,,100
19088,3,55,60,4,3,6,1
17822,1,,1,12,,,4
17626,1,,1,12,,,1
19087,3,55,60,4,4,6,1
17502,1,,1,12,,,1,,,,100
249895,1,,50,15,,,1,,,,,,1250013
254039,3,40,45,4,1,6,1
254097,3,50,55,4,1,10,1
254023,3,35,40,4,1,10,1
271822,1,,1,12,,,4,,,,20
254109,3,50,55,4,1,8,1
254003,3,30,35,4,1,8,1
254083,3,47,52,4,1,6,1
21936,1,,1,12,,,4,,,,20
13761,1,,1,,8,,4
249469,3,50,55,4,,12,1
22682,3,60,80,7,11,,,,,,20
278120,1,25,35,,5,,,,,,20
280317,1,1,5,2,14,23,1,,185,1
5852,1,,1,12,,,4
265773,1,1,1,12,,,4
265734,1,1,1,12,,,4
9284,1,,1,12,,,4
1072,1,,25,,5,,,,,,10
265748,1,1,1,12,,,4
191280,3,1,1,,8,,1,,,,20
5012,1,,1,12,,,4,,,,20
257281,1,,5,4,1,8,1
16768,2,,52,4,,23,1
16769,2,47,52,2,4,21,1
6970,2,,20,4,6,14,1,1
6842,1,,1,,8,,4
6926,1,,1,,8,,4
1971,1,,1,12,,,4
841,1,,1,12,,,4
281266,1,,8,4,2,6,1
271719,3,,33,4,1,16,1
21809,3,60,71,4,,2,1
209851,1,,25,5,,,1
270050,2,,34,4,,11,1
7191,1,,26,7,1,,,,,,5
8484,1,,1,15,,,1
9323,1,,50,12,,,4
16205,1,,1,12,,,4,,,,10
22660,3,60,70,4,1,16,2
15983,2,47,52,4,,23,2
6717,1,,1,12,,,4,,,,20
13196,1,,1,12,,,4
9978,1,,1,12,,1,4
8443,1,,1,12,,,4,,,,20
8707,1,,1,12,,,4
21310,1,1,1,15,,,1
6262,1,,1,12,,,4
280615,1,,20,15,2,,,,,,,,1309423
252022,1,1,5,,5,,,,,,20
267474,1,1,5,,5,,,,,,20
2032,2,,36,4,1,9,1
8074,1,1,1,12,,,4
206386,2,1,1,4,9,28,1,64,,,,,410098
6840,1,,1,12,,,4,,,,20
275998,1,,60,12,,,4,,,,20
275991,1,,60,12,,,4,,,,20
12064,1,,1,4,1,1,1
2586,1,,1,4,1,20,1
11508,1,,1,4,1,8,1
3904,1,,1,12,,,4
285962,1,,1,12,,,4
5606,1,,9,4,1,10,1
263409,1,,5,4,1,7,1
8136,1,1,1,12,,,4
260625,1,35,45,,5,,,,,,20
18356,3,54,60,12,,,,8
8026,1,,1,12,,,4
182,1,,1,12,,,4
9699,2,,33,4,1,16,1
277119,1,,10,12,,,4,,,,20
277198,1,,10,12,,,4,,,,20
5687,1,,1,12,,,4
18336,1,,1,12,,,4
21581,4,60,88,4,4,10,1
21998,4,,55,4,4,10,1
21624,4,60,78,4,3,10,1
21674,4,60,76,4,4,10,1
22099,4,,55,4,3,10,1
21623,4,60,78,4,4,10,1
8346,3,41,46,4,2,10,2
23078,3,,63,4,4,10,1
21410,4,60,70,2,4,21,1,16
5080,1,,1,12,,,4,,,,10
15709,2,,58,4,4,6,1
3669,,,1,15,,,,,,,5
255941,1,1,1,12,,,4
9739,1,,1,12,,,4,,,,20
9738,1,,1,12,,,4,,,,20
9740,1,,1,12,,,4,,,,20
9741,1,,1,12,,,4,,,,20
17765,1,,1,12,,,1
17761,1,,1,12,,,1
17764,1,,1,12,,,1
17762,1,,1,12,,,1
15766,1,,1,12,,,4
17763,1,,1,12,,,1
23057,4,60,92,4,,2,1
4262,3,32,37,4,2,6,2
219770,1,,40,12,,,1
250620,3,10,15,4,3,8,1
3474,2,10,15,4,3,10,2
4121,2,,35,4,1,10,1
12337,2,,1,12,,,1
12335,2,,1,12,,,1
12336,2,,1,12,,,1
12780,1,55,1,12,,,1
12970,3,58,63,4,4,5,1
16572,4,60,65,4,3,6,1,4
16571,4,60,71,4,3,10,1,4
16567,4,60,71,4,3,7,1,4
16569,4,60,71,4,3,8,1,4
16570,4,60,65,4,3,9,1,4
16556,4,60,65,4,2,6,1,1024
16554,4,60,71,4,2,8,1,1024
16553,4,60,65,4,2,9,1,1024
16555,4,60,71,4,2,10,1,1024
16552,4,60,71,4,2,7,1,1024
17589,4,60,65,4,1,6,1,256
17586,4,60,71,4,1,8,1,256
17587,4,60,65,4,1,9,1,256
17588,4,60,71,4,1,10,1,256
17593,4,60,71,4,1,7,1,256
16559,4,60,65,4,2,9,1,8
16557,4,60,65,4,2,6,1,8
16564,4,60,71,4,2,7,1,8
16560,4,60,71,4,2,10,1,8
16558,4,60,71,4,2,8,1,8
16573,4,60,71,4,3,8,1,64
16576,4,60,65,4,3,9,1,64
16574,4,60,71,4,3,10,1,64
16579,4,60,71,4,3,7,1,64
16575,4,60,65,4,3,6,1,64
16546,4,60,65,4,4,9,1,1
16545,4,60,71,4,4,8,1,1
16548,4,60,71,4,4,10,1,1
16547,4,60,65,4,4,6,1,1
16543,4,60,71,4,4,7,1,1
17618,4,60,71,4,1,8,1,16
17619,4,60,65,4,1,9,1,16
17621,4,60,65,4,1,6,1,16
17620,4,60,71,4,1,10,1,16
17625,4,60,71,4,1,7,1,16
16539,4,60,71,4,1,8,1,128
16538,4,60,65,4,1,9,1,128
16540,4,60,71,4,1,10,1,128
16537,4,60,65,4,1,6,1,128
16534,4,60,71,4,1,7,1,128
21355,4,60,78,4,2,8,1,1024
21353,4,60,81,4,2,1,1,1024
21354,4,60,78,4,2,3,1,1024
21356,4,60,81,4,2,7,1,1024
21357,4,60,88,4,2,5,1,1024
254663,1,1,1,12,,,4,,,,213
238935,1,,1,12,,,4,,,,20
21270,1,1,1,15,,,1
20453,1,,1,12,,,1
15978,2,36,41,4,,23,2
248003,1,,1,12,,,4
215683,1,,25,5,,,1
5736,1,,1,12,,,4
216634,1,,1,12,,,4,,,,3
275708,3,,61,4,2,5,1
281264,2,,29,2,2,15,1
275894,,,1,15,,,,,,,20
9210,1,,49,7,11,,,,,,20
1518,1,,1,12,,,4
1596,1,,1,12,,,4
8845,1,,47,7,9,,,,,,20
15849,1,,1,12,,,4,,,,20
3323,2,5,10,4,1,9,2
271828,1,,1,12,,,4,,,,20
14143,2,48,53,4,1,6,2
254129,2,55,60,4,1,8,2
254073,2,47,52,4,1,6,2
14142,2,49,54,4,1,10,2
254135,2,56,61,4,1,1,2
254127,2,54,59,4,1,3,2
14144,2,53,58,4,1,7,2
14141,2,50,55,4,1,5,2
1129,1,,1,12,,,4,,,,20
884,1,,1,12,,,4,,,,20
4655,1,,35,7,8,,,,,,20
6038,1,25,35,,5,,,,,,20
16792,2,32,37,2,4,21,2
3348,1,,1,12,,,4,,,,20
12207,1,,45,7,8,,,,,,20
1197,1,10,15,2,5,17
250078,1,25,35,,5,,,,,,20
11405,1,,1,,8,,4,,,,20
281321,3,,32,4,,2,1
21979,1,,1,15,3
21980,1,,1,15,3
22164,1,,1,15,3
21981,1,,1,15,3
22165,1,,1,15,3
22166,1,,1,15,3
9088,1,38,48,,2,,,,,,20
22167,1,,1,15,3
22168,1,,1,15,3
22169,1,,1,15,3
22170,1,,1,15,3
22171,1,,1,15,3
22172,1,,1,15,3
271871,4,60,60,,15,,1,,,,10
228189,3,,1,13,,,1
254037,3,40,45,4,1,6,1
254095,3,50,55,4,1,10,1
254021,3,35,40,4,1,10,2
277240,2,40,45,4,4,6,1
254107,3,50,55,4,1,8,1
254001,3,30,35,4,1,8,1
254081,3,47,52,4,1,6,1
258774,1,,1,12,,,4
17197,1,1,10,,5,,,,,,20
18504,3,57,62,4,2,6,2
11861,2,,46,4,3,6,1
19051,3,53,58,4,4,6,2
7948,2,,32,4,2,6,1,8
280307,2,30,35,4,2,6,1,,202,175
8424,1,,1,,8,,1
19099,3,60,65,2,15,13,1
22658,4,60,80,4,1,16,2
22654,4,60,80,4,1,10,2
23032,4,60,83,4,1,1,1
22700,4,,80,4,1,7,1
22968,4,,83,4,1,3,1
5815,2,,31,2,5,17,1
22652,4,60,80,4,1,5,2
22655,4,60,80,4,1,9,2
208760,1,1,1,,8
208609,1,1,1,,8,,,1024,,,20
271776,1,,1,12,,,4,,,,20
2488,1,4,9,2,7,13
275916,,1,1,2,,22
275700,2,,58,2,4,13,1
279274,1,1,1,12,,,4
15326,1,35,40,2,16,25
279392,3,,30,2,7,13,1
281316,2,,51,4,3,7,1
10418,2,,50,4,3,12,1,,164,225
249392,3,25,30,2,10,17,1
12259,2,31,36,2,15,13,2
4860,,,1,15,,,,,,,5
276727,2,,30,4,3,8,1
216946,1,,1,12,,,1
20028,1,,1,12,,,4,,,,20
277936,1,,1,12,,,4,,,,15
7079,1,,45,7,10,,,,,,20
3552,1,,1,12,,,4
5209,1,16,21,2,19,26
12737,1,,1,12,,,4,,,,20
273001,1,,1,12,,,4,,,,10
4833,2,23,28,4,3,3,2
2230,2,,24,4,3,10,1
21178,3,,62,4,2,10,1
21672,4,60,76,4,2,10,1
22517,4,60,88,4,1,10,1
9698,2,,33,4,2,10,1
6744,2,,33,4,1,10,1
4318,2,21,26,4,1,10,2
14146,4,57,62,4,1,10,2,912
19057,3,56,61,4,4,10,2
21890,4,60,75,4,3,10,1,64
17721,2,33,38,4,2,10,2
21605,4,60,81,4,2,10,1
21888,4,60,71,4,1,10,1
21619,4,60,78,4,1,10,1
5299,2,,20,4,2,10,1
21319,2,,58,4,2,10,1
23084,3,,63,4,1,10,1
5332,1,,1,15,,,1
250482,3,10,15,4,3,8,1
273852,1,,1,12,,,4
286269,1,1,1,12,,,4
18601,1,,1,12,,,4
18402,2,,57,4,,11,1
6655,1,,1,12,,,4
223334,2,,50,12,,,1
220525,1,,1,12,,,1
221358,1,,1,12,,,1
221356,1,,1,12,,,1
221357,1,,1,12,,,1
5189,1,,1,12,,,4
5463,1,,1,12,,,4
12710,1,,1,12,,,4
274093,3,,60,13,,,1
282416,1,,1,12
19933,1,,1,15,,,,,,,10
231836,2,1,10,,8,,4,,,,5
1962,1,15,15,12,,,1
10441,1,15,15,12,,,1
5366,1,,1,12,,,4
1434,1,,7,,8,,1,,,,20
22981,4,60,83,4,,2,1
3156,1,,1,12,,,4,,,,20
1083,1,,1,12,,,4
23040,4,60,90,4,,12,1
20463,1,,1,12,,,1
12663,1,,1,12,,,4
9571,1,,1,12,,,4
9573,1,,1,12,,,4
282380,1,,1,12,,,4
9574,1,,1,12,,,4
9575,1,,1,12,,,4
20464,1,,1,15,,,1
7464,1,,1,12,,,4
209047,1,1,1,,8,,1,5
1010,1,,8,2,10,17,1
2030,1,15,20,2,10,17
209840,1,1,25,15,,,1
5220,1,,1,12,,,4,,,,20
8049,1,,1,12,,,4
208749,1,,1,13
279082,1,1,1,12,,,4,,,,6
5369,,,1,15,,,,,,,5
267225,1,1,1,12,,,4
271777,1,,1,12,,,1
7740,1,,1,12
7365,1,,1,12,,,4
204906,1,1,1,15
274943,2,,40,4,3,7,1
3233,1,,15,1,,18
1213,1,9,14,4,2,9
725,1,,1,12,,,4,,,,20
276722,2,,24,4,3,9,1
19320,3,55,60,11,3,18,1
1212,,,15,15,,,,,,,5
274946,2,,40,4,1,20,1
270020,2,,24,4,2,7,1
274938,2,,40,4,2,5,1
5916,1,,1,13
10790,1,,1,12,,,1
20337,1,,1,,8,22
5857,1,,1,12,,,1
5768,1,,1,12,,,1
282046,,,1,15,,,,,,,5
10299,2,26,31,4,,2,1
267413,1,,1,12,,,4,,,,20
10298,2,25,30,4,,11,1
215430,1,,40,7,1,,,,,,20
20494,1,,1,12,,,4
18645,1,,53,,14,,,,202,265
260811,1,45,50,7,1
10725,1,,46,4,,12,1,,202,230
4397,1,,40,4,,12,2,,202,200
10645,1,,48,4,,12,1,,,240
270101,2,,49,4,2,8,1
10545,2,,42,4,1,1,1,,202,210
10721,2,,43,4,2,6,2,,202,215
9645,2,,49,4,1,8,1
6732,2,,38,4,2,10,1
10726,2,,47,4,1,1,2,,202,215
10720,1,,42,4,,12,2,,202,210
260824,3,60,60,4,,12,1
10724,2,,45,4,1,8,2,,202,225
10716,1,,41,4,,12,2,,202,205
4863,1,,1,12,,,4,,,,20
21517,4,60,75,4,1,1,1
7506,2,,25,4,,12,2,,202,125
9646,2,,49,4,4,8,1
4547,2,,40,2,19,26,1
2905,1,,10,4,1,16,1
209848,1,,25,5,,,1
279996,1,1,1,12,,,4
280394,1,1,1,12,,,4
3618,1,,1,12,,,4
10587,1,,46,4,,12,1,,202,230
5937,1,,1,13
10543,2,,41,4,1,1,1,,202,205
271653,1,,1,12,,,4
5527,1,15,25,,5,,,,,,20
10727,1,,48,4,,12,1,,,240
10791,1,,1,12,,,1
4598,1,,35,,8,,1,,,,10
5253,2,,40,2,19,26,1
7148,1,,33,4,,12,,,202,165
18587,1,,53,4,,12,,,202,265
4395,1,,39,,,,,,202,195,10
10542,2,,41,4,3,1,1,,202,205
10577,1,,41,4,,12,2,,202,205
5858,1,,1,12,,,1
5769,1,,1,12,,,1
7189,2,,45,4,1,8,2,,,225
9061,1,,42,7,1,,,,,,20
10588,2,,47,4,1,1,2,,202,235
5804,1,,1,12,,,4
10646,1,,41,,,,,,202,205,10
4964,2,,12,2,5,17,1
9173,1,1,1,12,,,4
4491,1,,1,12,,1,4
3577,2,,30,7,7,,,,,,20
254551,1,,1,12,,,4,,,,20
773,1,,1,12,,,4,,,,20
19715,3,58,61,12,,,,,,,250
15813,2,,56,4,3,6,1
2916,2,,34,4,6,14,1
2910,2,,25,4,3,8,1
18158,2,,1,12,,,4
272016,1,,60,15
2776,2,,25,7,7,,,,,,20
1307,1,7,7,12,,,1
20021,1,,1,12,,,4,,,,40
10558,1,,30,7,1,,,,,,20
272001,2,,60,15,,11
20859,2,,1,12,,,,,,,250
228324,4,1,50,12,,,1,,,,200
9336,,,1,15,,,,,,,5
270226,2,,50,4,,12,1
254045,3,40,45,4,1,6,1
11179,1,,1,12,,,4
254103,3,50,55,4,1,10,1
254029,3,35,40,4,1,10,1
3852,2,29,34,2,5,17,2
19058,3,56,61,4,2,3,2
13926,2,,40,7,11,,,,,,20
11128,1,,30,7,12
254115,3,50,55,4,1,8,1
13464,1,,52,7,9,,,,,,20
3847,2,35,40,4,3,8,2
6040,2,32,37,4,3,9,2
3837,2,33,38,4,3,1,2
3845,2,35,40,4,3,5,2
9366,2,36,41,4,3,10,2
217273,2,36,41,4,3,10,2
3843,2,29,34,4,3,7,2
3841,2,30,35,4,3,3,2
15870,2,,30,,8,,,,164,125,20
254009,3,30,35,4,1,8,1
272000,3,,60,15
254089,3,47,52,4,1,6,1
4539,1,25,35,,5,,,,,,20
3821,1,,34,7,9,,,,,,20
10841,1,25,35,,5,,,,,,20
227947,3,51,56,4,3,3,1
273127,2,,60,15,1,,,,,,20
255007,1,,1,7,1,,,,,,20
10511,1,,1,12,,,4,,,,4
281319,3,,32,4,1,16,1
253711,1,30,1,12,,,4
2660,1,,1,12,,,4
18627,1,,1,12,,,1
235044,4,60,71,4,2,10,1
12723,1,,1,12,,,4
12721,1,,1,12,,,4
12722,1,,1,12,,,4
271892,1,,1,12,,,4,,,,20
11727,1,,1,12,,,4
11723,1,,1,12,,,4
3666,1,15,25,,5,,,,,,20
2251,1,,25,7,8,,,,,,20
11079,1,,1,13,,,4
11080,1,,1,12,,,4
286202,1,1,1,12,,,4
18236,,,1,15,,,,,,,20
18266,1,,1,13,,,1
18269,2,,1,,8,,1,,,,10
18268,1,,1,13,,,1
245675,1,,1,13,,,1
18258,2,55,55,12
18250,2,,1,15,,,1
16210,1,,1,12,,,4
9463,1,,1,12,,,4,,,,20
9371,1,,1,12,,,4
9370,1,38,38,12,,,1
275622,3,53,58,4,4,10,2
275624,3,53,58,4,4,8,2
275623,3,53,58,4,4,6,2
209059,1,1,1,15,,,,4
723,1,,12,7,8,,,,,,20
724,1,5,15,,5,,,,,,20
731,1,,12,7,8,,,,,,20
16996,3,,62,2,2,15,1
2799,1,,1,12,,,,,,,20
11835,1,,1,12,,,4
11833,1,,1,12,,,4
11837,1,,1,12,,,4
22435,1,,1,15,,,4,,,,10
1819,,17,22,2,,21
277976,1,,10,12,,,4,,,,20
17407,1,25,35,,5,,,,,,20
21215,1,40,65,,5,,1,,,,20
21181,3,,66,4,,12,1
272024,3,,60,12,,,4
1252,1,,1,12,,,4
274287,1,,1,12,,,4,,,,20
238642,2,55,65,,8,,,,,,20
18825,4,60,78,4,6,14,1
18867,4,60,78,2,5,17,1
18833,4,60,78,2,2,15,1
18876,4,60,78,2,8,17,1
23455,4,60,78,2,5,17,1
18838,4,60,78,2,15,13,1
18869,4,60,78,2,6,17,1
18855,4,60,78,2,3,26,1
18827,4,60,78,2,,13,1
18847,4,60,78,2,13,22,1
12584,4,60,78,2,7,13,1
23451,4,60,78,2,15,21,1
18865,4,60,78,2,4,13,1
18836,4,60,78,2,18,26,1
18843,4,60,78,2,13,21,1
18873,4,60,78,2,10,17,1
18830,4,60,78,2,1,17,1
23456,4,60,78,2,7,13,1
23452,4,60,78,4,,23,1
23453,4,60,78,4,,23,1
23454,4,60,78,2,4,13,1
9656,2,,49,4,4,10,1
281147,1,18,1,15,4,,1
11125,1,,1,12,,,4
9687,2,,33,4,2,6,1
21607,4,60,81,4,3,6,1
21582,4,60,88,4,1,6,1
256037,,,9,15,,,,,,,20
6477,2,,20,4,1,6,1
3369,1,,24,7,9,,,,,,20
15863,2,,54,2,4,21,1
215426,1,1,1,15,,,1
3476,1,,1,12,,,4,,,,20
4340,1,,25,7,11,,,,,,20
3321,1,4,9,4,2,8
15277,3,40,40,15,5,,3,,,1,,,18989
2315,2,15,20,4,2,8,2
3542,1,1,1,4,2,8
3546,1,1,1,4,2,9
3538,1,1,1,4,2,5
5864,3,40,40,15,5,,3,,,1,,,6777
17964,2,,1,15
2585,2,16,21,4,1,20,2
2587,1,,20,4,,4
277230,2,40,45,4,3,9,1
1172,2,,21,4,,23,1
6061,1,,8,4,3,9,1
5327,2,,18,4,2,7,1
2531,1,39,44,2,1,17
18794,4,60,60,15,5,,3,,,1,,,23249
2296,1,,16,7,8,,4,,,,10
18795,4,60,60,15,5,,3,,,1,,,23248
8500,1,,30,15,2,,,,,,,,10707
5633,1,25,35,,1,,,1025,,,5
18793,4,60,60,15,5,,3,,,1,,,23247
6264,2,18,23,4,1,20,2
13454,1,47,57,,2,,,,,,20
13461,1,48,58,,1,,,,,,5
11082,2,,25,7,12,,,,,,20
250333,1,55,55,,2,,,,,,20
19296,2,45,50,,8
191249,2,1,1,,8,,1,,,,999
247241,1,21,31,,1,,,,,,5
20002,1,55,60,,1,,,,,,5
16203,2,,55,7,12,,,,,,20
249237,2,55,60,2,19,26,2
13457,1,48,58,,1,,,,,,5
13700,1,,46,4,,,1
250941,1,35,45,,1,,,,,,20
13456,1,48,58,,1,,,,,,5
1710,1,21,31,,1,,,,,,5
223914,2,20,31,,8,,1,,,,5
287977,1,1,31,,1,,1,,,,20
5510,1,36,46,,8
19010,1,36,46,,8
19011,1,36,46,,8
13460,1,48,58,,1,,,,,,5
274445,3,,1,4,,12,1
274444,3,,1,4,,12,1
250341,1,55,55,,2,,,,,,20
10939,2,,15,7,12,,,,,,20
11288,2,13,23,2,19,26,2
6149,1,31,41,,1,,,,,,5
23196,1,1,60,,8,,1,,,,3
250947,1,35,25,,1,,,,,,20
219515,2,,50,15,,,,,,,20
11135,2,,35,7,12,,,,,,20
217287,2,30,35,2,19,26,2
13458,1,48,58,,1,,,,,,5
11175,2,,45,7,12,,,,,,20
21762,1,,1,13,,,,,,,20
13459,1,48,58,,1,,,,,,5
16895,1,,50,,8,,1
250935,1,35,55,,1,,,,,,20
13602,1,,48,4,,,1
13455,1,46,56,,1,,,,,,5
17402,1,,35,,5,,,,,,20
281587,3,1,60,2,7,13,1
271803,3,35,42,2,10,17,1
272179,2,1,43,2,8,17,1
275438,2,,58,4,4,8,1
5944,2,,15,4,3,8,1
19055,1,,20,15,,,,,,,,,23531
15412,1,,50,7,6,,,,,,20
15045,3,47,52,4,3,5,2
20296,3,51,56,4,3,10,2
15046,3,49,54,4,3,7,2
2605,1,,15,7,11,,,,,,20
9313,1,,20,,8,,,,,,5
288337,1,,20,,8,,,,,,5
17405,1,25,35,15,3,,,,,,20
19711,3,58,61,12,,,,,,,250
21301,1,,1,15,3,,3,,,,,,26532
2755,1,,1,12,,,4
2756,1,,1,12,,,4
2757,1,,1,12,,,4
2758,1,,1,12,,,4
2759,1,,1,12,,,4
2725,1,,1,12,,,,,,,10
2734,1,,1,12,,,,,,,10
2735,1,,1,12,,,,,,,10
2738,1,,1,12,,,,,,,10
2740,1,,1,12,,,,,,,10
2742,1,,1,12,,,,,,,10
2744,1,,1,12,,,,,,,10
2745,1,,1,12,,,,,,,10
2748,1,,1,12,,,,,,,10
2749,1,,1,12,,,,,,,10
2750,1,,1,12,,,,,,,10
2751,1,,1,12,,,,,,,10
2728,1,,1,12,,,,,,,10
2730,1,,1,12,,,,,,,10
2732,1,,1,12,,,,,,,10
17723,1,,40,4,,4
3484,2,24,29,4,3,8,2
3835,2,28,33,4,3,9,2
3485,2,25,30,4,3,10,2
3844,3,31,36,4,3,5,2
3836,2,29,34,4,3,1,2
3842,2,26,31,4,3,7,2
3840,2,27,32,4,3,3,2
15292,4,60,60,15,5,,3,,,1,,,18991
4255,2,26,31,4,2,5,2
5573,1,,15,1,,18
4257,2,27,32,4,2,6,2
4259,2,31,36,4,2,9,2
10504,3,,49,4,1,1,2,,202,245
4308,2,7,12,4,1,9,2
2579,1,,14,4,,4
13321,3,40,40,15,5,,3,,,1,,,17453
18156,2,,1,12,,,4
11185,1,,1,12,,,,,,,100
21323,3,60,60,15,5,,1,,,,,,26056
17305,1,,5,,8
17304,1,,5,,8,,,,,,10
21574,1,,1,15,3,,,,,,20
17963,2,,1,15
21139,4,,1,12,,,4
7065,2,28,33,4,1,5,2
5764,1,,25,1,,18
7057,2,31,36,4,1,3,2
265838,4,60,60,15,5,,3,,,1,,,1277329
13334,4,60,60,15,5,,3,,,1,,,17465
1401,1,4,14,,5,,,,,,20
4385,2,,30,4,1,1,2,,202,150
20608,1,,1,15,,,4,,,,10
13900,1,,40,4,,20
7375,2,30,35,4,2,5,2
7386,2,33,38,4,2,9,2
7392,1,,1,7,6,,,,,,20
34087,1,,1,4,5,20,2
4241,1,,15,1,,18
6243,2,13,18,4,1,20,2
2582,2,12,17,4,1,5,2
279261,4,60,65,2,4,13,2
279964,1,,28,,8,,,,182,140,20
19116,2,,50,4,1,10,1
9769,2,22,27,4,,23,2
2829,1,,1,12,,,4
2004,1,,1,12,,,4
2619,1,,1,12,,,4
5336,1,,1,12,,,4,,,,20
5843,1,,1,12,,,4
19939,2,,1,12,,,1
19951,4,60,65,4,,12,1,1
19952,4,60,65,4,,12,1,2
9681,1,35,45,,5,,,,,,20
13928,1,35,45,,5,,,,,,20
287974,1,1,45,,5,,1,,,,20
11444,1,45,55,,5,,,,,,20
11602,1,,1,13
4443,2,,36,4,3,3,1
9308,1,,1,12,,,,,,,20
9326,1,28,28,12,,,1
213427,2,,40,15,,,,,,,5
11818,1,43,43,12
13172,1,,1,12,,,4
1228,1,6,6,9,,,,768
3140,1,18,18,9,,,,768
4220,1,30,30,9,,,,768
16321,1,4,4,9,,,1,768
16322,1,14,14,9,,,1,768
16323,1,26,26,9,,,1,768
16324,1,38,38,9,,,1,768
16325,1,50,50,9,,,1,768
3143,1,6,6,9,,,,768,,,,,1454
3144,1,16,16,9,,,,768,,,,,1455
3146,1,28,28,9,,,,768,,,,,1456
4219,1,40,40,9,,,,768
16357,1,18,18,9,,,1,768
16358,1,26,26,9,,,1,768
16359,1,34,34,9,,,1,768
16360,1,42,42,9,,,1,768
16361,1,50,50,9,,,1,768
16362,1,58,58,9,,,1,768
9192,1,4,4,9,,,,768,,,,,172
9201,1,16,16,9,,,,768,,,,,6222
9216,1,28,28,9,,,,768,,,,,6223
9231,1,40,40,9,,,,768,,,,,6219
21283,3,60,60,9,,,,768,,,,,25311
4218,1,26,26,9,,,,768,,,,,5699
9207,1,24,24,9,,,,768,,,,,6213
9228,1,36,36,9,,,,768,,,,,6226
5726,1,38,38,9,,,,768
4210,1,14,14,9,,,,768,,,,,6202
1229,1,18,18,9,,,,768,,,,,693
5721,1,34,34,9,,,,768,,,,,2362
1681,1,16,16,9,,,,768,,,,,89
9194,1,8,8,9,,,,768,,,,,980
9205,1,20,20,9,,,,768,,,,,5740
9221,1,32,32,9,,,,768,,,,,5740
4207,1,30,30,9,,,,768,,,,,603
3134,1,4,4,9,,,,768,,,,,702
5720,1,20,20,9,,,,768,,,,,1108
4212,1,32,32,9,,,,768,,,,,6205
9199,1,12,12,9,,,,768,,,,,755
9211,1,26,26,9,,,,768,,,,,5138
9230,1,40,40,9,,,,768,,,,,2970
3142,1,10,10,9,,,,768,,,,,980
4206,1,24,24,9,,,,768,,,,,1014
5723,1,36,36,9,,,,768,,,,,6217
9222,1,32,32,9,,,,768,,,,,5740
5724,1,22,22,9,,,,768,,,,,1714
9191,1,4,4,9,,,,768,,,,,1714
9200,1,14,14,9,,,,768,,,,,689
9209,1,24,24,9,,,,768,,,,,6213
9223,1,34,34,9,,,,768,,,,,1086
1244,1,22,22,9,,,,768,,,,,706
3139,1,34,34,9,,,,768,,,,,1086
1246,1,16,16,9,,,,768,,,,,5697
1232,1,10,10,9,,,,768,,,,,696
4221,1,40,40,9,,,,768,,,,,2970
1250,1,26,26,9,,,,768,,,,,132
16381,1,38,38,9,,,1,768
16382,1,46,46,9,,,1,768
16383,1,54,54,9,,,1,768
4213,2,60,60,9,,,1,768,,,,,18540
9195,1,10,10,9,,,,768,,,,,5782
9208,1,24,24,9,,,,768,,,,,6213
9227,1,36,36,9,,,,768,,,,,6226
9218,1,30,30,9,,,,768,,,,,709
4201,1,28,28,9,,,,768,,,,,126
1238,1,8,8,9,,,,768,,,,,5782
4202,1,24,24,9,,,,768,,,,,6213
5729,1,40,40,9,,,,768,,,,,6215
16326,1,14,14,9,,,1,768
16327,1,24,24,9,,,1,768
16328,1,34,34,9,,,1,768
16329,1,44,44,9,,,1,768
16330,1,54,54,9,,,1,768
16302,1,8,8,9,,,1,768
16316,1,18,18,9,,,1,768
16317,1,28,28,9,,,1,768
16318,1,38,38,9,,,1,768
16319,1,48,48,9,,,1,768
16320,1,58,58,9,,,1,768
9198,1,12,12,9,,,,768,,,,,755
9204,1,20,20,9,,,,768,,,,,5740
9215,1,28,28,9,,,,768,,,,,1088
9226,1,36,36,9,,,,768,,,,,1088
9219,1,30,30,9,,,,768,,,,,709
4216,1,40,40,9,,,,768
9190,1,1,1,9,,,,768,,,,,707
1245,1,10,10,9,,,,768,,,,,707
4200,1,22,22,9,,,,768,,,,,1094
4205,1,34,34,9,,,,768,,,,,2941
21282,3,60,60,9,,,,768,,,,,25309
9214,2,50,50,9,,,1,768,,,,,1122
16368,1,28,28,9,,,1,768
16371,1,36,36,9,,,1,768
16372,1,44,44,9,,,1,768
16373,1,52,52,9,,,1,768
16374,1,60,60,9,,,1,768
16380,1,32,32,9,,,1,768
3141,1,14,14,9,,,,768,,,,,689
5719,1,22,22,9,,,,768,,,,,699
4214,1,30,30,9,,,,768,,,,,709
9229,1,36,36,9,,,,768,,,,,6226
9193,1,6,6,9,,,,768,,,,,695
9202,1,18,18,9,,,,768,,,,,693
9217,1,30,30,9,,,,768,,,,,709
5727,1,40,40,9,,,,768
4208,1,32,32,9,,,,768
16390,1,42,42,9,,,1,768
4211,1,14,14,9,,,,768,,,,,172
4203,1,26,26,9,,,,768,,,,,6222
5725,1,38,38,9,,,,768,,,,,6223
16331,1,12,12,9,,,1,768
216748,2,1,25,,8,,1,256,,,,,437169
4215,1,20,20,9,,,,768,,,,,5740
5728,1,40,40,9,,,,768,,,,,6219
9203,1,20,20,9,,,,768,,,,,5740
16351,1,16,16,9,,,1,768
16352,1,24,24,9,,,1,768
16353,1,32,32,9,,,1,768
16354,1,40,40,9,,,1,768
16355,1,48,48,9,,,1,768
16356,1,56,56,9,,,1,768
16379,1,26,26,9,,,1,768
1224,1,24,24,9,,,,768,,,,,5500
1231,1,6,6,9,,,,768,,,,,695
1243,1,12,12,9,,,,768,,,,,705
3138,1,20,20,9,,,,768,,,,,1088
9212,1,28,28,9,,,,768,,,,,1088
9225,1,36,36,9,,,,768,,,,,1088
21281,3,60,60,9,,,,768,,,,,25307
4209,1,30,30,9,,,,768,,,,,6229
22891,3,60,60,9,,,,768,,,,,28610
1239,1,26,26,9,,,,768,,,,,5138
5722,1,36,36,9,,,,768,,,,,6226
16375,1,22,22,9,,,1,768
16376,1,34,34,9,,,1,768
16377,1,46,46,9,,,1,768
16378,1,58,58,9,,,1,768
4198,1,12,12,9,,,,768,,,,,755
4199,1,20,20,9,,,,768,,,,,3698
4204,1,28,28,9,,,,768,,,,,3699
4217,1,36,36,9,,,,768,,,,,3700
16388,1,36,36,9,,,1,768
16389,1,52,52,9,,,1,768
16363,1,24,24,9,,,1,768
16364,1,36,36,9,,,1,768
16365,1,48,48,9,,,1,768
16366,1,60,60,9,,,1,768
16384,1,32,32,9,,,1,768
16385,1,40,40,9,,,1,768
16386,1,48,48,9,,,1,768
16387,1,56,56,9,,,1,768
16346,1,20,20,9,,,1,768
16347,1,30,30,9,,,1,768
16348,1,40,40,9,,,1,768
16349,1,50,50,9,,,1,768
16350,1,60,60,9,,,1,768
15459,2,,28,4,3,9,1
9460,1,,1,12,,,4,,,,20
277221,2,,45,4,2,5,1
221974,2,,40,15,,,1
14381,1,,1,12,,,4
279469,1,,1,12,,,4
16794,2,,38,4,3,9,1
9603,2,,10,2,10,17,1
3253,1,,1,12,,,4,,,,20
11414,,,1,15,,,,,,,10
5414,1,,1,12,,,4,,,,20
15302,1,6,11,4,2,6
15297,1,6,11,4,2,9
15299,1,5,10,4,1,16
15300,1,9,14,4,2,10
15301,1,8,13,4,2,8
7335,2,,28,4,2,5,1
210210,,1,1,15
6259,1,,1,12,,,4,,,,20
4115,2,,37,4,6,14,1
19851,1,,1,12,,,4
8846,1,,50,7,9,,,,,,20
272190,1,,1,12,,,4
11918,2,,55,4,3,10,1
8412,1,,1,,8,,1
271673,1,,1,4,1,8
271674,,1,1,4,1,7
271675,1,,1,4,,4
4568,2,16,21,2,,13,2
3752,2,,22,4,1,5,1
22142,1,,1,15,3,,,,,,20
6525,1,22,27,4,2,5
3766,,,1,15,,,,,,,10
270112,2,,53,4,,23,1
9652,2,,53,4,2,7,1
9651,2,,53,2,4,21,1
16307,1,,1,12,,,4
250504,3,17,22,4,3,8,1
250514,3,12,17,4,3,6,1
250499,3,25,30,4,3,1,1
250494,3,20,25,4,3,7,1
250489,3,15,20,4,3,5,1
250509,3,15,20,4,3,10,1
250529,3,20,25,4,3,1,1
250524,3,25,30,4,3,7,1
250519,3,22,27,4,3,5,1
4256,2,30,35,4,2,5,2
4258,2,29,34,4,2,6,2
4820,2,20,25,4,6,14,2
5965,2,32,37,4,1,16,2
5966,2,33,38,4,2,10,2
4260,2,34,39,4,2,9,2
5962,2,27,32,4,2,7,2
12809,2,,60,7,7,,,,,,20
227361,4,,55,15,,,1
227339,4,,55,15,,,1
227385,4,,55,15,,,1
277244,3,40,45,2,13,13,1
22145,1,,1,15,3,,,,,,20
274025,1,1,1,4,,19,1
4126,2,,34,2,,21,1
21307,3,60,60,9,,,,516,,,,,25296
21304,3,60,60,9,,,,516,,,,,25294
21306,3,60,60,9,,,,516,,,,,25295
226856,1,53,53,12,,,1
5863,1,,1,15,,,1
281473,1,,1,15,,,1
5976,1,,1,4,,19
282294,1,,1,4,,19
21693,4,60,75,4,2,1,1
1729,1,,25,1,,18,1
3016,1,,1,12,,,4
19701,2,,1,12,,,,,,,250
19880,1,,1,12,,,4
19931,3,,1,12,,,,,,,20
17324,1,,1,12,,,1
252027,1,5,15,,5,,,,,,20
252026,1,5,15,,5,,,,,,20
15203,2,,18,4,3,7,1
5610,2,,15,4,1,16,1
17046,2,,31,2,,13,1
4389,1,,34,7,1,,,,,,20
18634,3,47,52,4,,12,2,,202,260
7442,1,,1,12,,,1
10498,1,1,35,7,1
3084,1,,1,12,,,4,,,,20
6979,2,,15,2,,21,1,1
6980,2,,15,2,15,13,1,1
6983,2,,15,2,4,21,1,1
6985,2,,15,2,7,21,1,1
281279,2,,60,4,4,10,1
278091,1,,60,12,,,4,,,,20
23028,4,60,83,4,,11,1
10460,1,,1,13
19700,2,,1,12,,,,,,,250
234728,3,58,60,15,,,4,,,,3
10773,2,,1,15,,,1
15883,1,,1,12,,,4
15882,1,,1,12,,,4
286205,1,1,1,12,,,4,,,,20
275723,1,6,6,12,,,1
20462,1,,1,12,,,4
20557,1,,1,,8,,1,,,,100
22014,1,,1,12,,,1
9548,1,,1,12,,,4
282338,1,,1,12,,,4
4031,1,40,45,4,,12,,16
9556,1,,1,12,,,4
9569,1,,1,,8,,4
9557,1,,1,12,,,4
9561,1,,1,12,,,4
20410,1,,1,,8,,1
20409,1,,1,,8,,1
20399,1,,1,,8,,1
20398,1,,1,,8,,1
20397,1,,1,,8,,1
20413,1,,1,,8,,1
20411,1,,1,,8,,1
20414,1,,1,,8,,1
15815,2,,60,4,1,16,1
15767,1,,1,12,,,4
15814,2,,60,2,7,13,1
2028,1,16,21,2,4,13
20580,4,60,71,2,4,21,1
8708,4,40,50,2,4,21,1
21398,4,60,70,2,4,21,1,64
810,4,49,54,2,4,21,2
12796,3,58,63,2,5,17,2
5629,2,,20,4,2,10,1
4635,1,,1,12,,,4
2134,1,1,4,2,,13
4641,1,,1,12,,,4
3628,1,,1,12,,,4
17331,1,,1,12,,,4
14547,1,,1,12,,,4
17329,1,,1,12,,,4
17332,1,,1,12,,,4
17330,1,,1,12,,,4
276334,2,,57,4,6,14,1
21300,3,60,60,9,,,,520,,,,,25300
21302,3,60,60,9,,,,520,,,,,25347
21303,3,60,60,9,,,,520,,,,,25302
3661,1,1,2,2,10,17
277278,1,,60,12,,,4,,,,30
276278,1,1,1,15,4,,1
277331,1,,1,12,,,4,,,,20
4359,1,,8,7,1,,,,,,20
256036,,,9,15,,,,,,,20
1528,1,,1,12,,,4,,,,20
22218,1,,1,15,3,,,,,,20
211419,2,,25,15,,,1
5494,1,,1,12,,,4,,,,20
23082,3,,63,4,3,10,1
4930,1,,5,1,,18,1
11845,1,,1,1,,18,1
21960,1,,1,15,3,,,,,,20
7047,2,24,29,4,1,10,2
7951,2,,32,4,2,10,1,8
4944,1,,12,4,1,16,1
4237,2,5,10,4,2,6,2
2302,1,3,8,4,2,8
7277,1,4,9,4,2,9
7276,1,4,9,4,1,16
2303,2,5,10,4,2,7,2
5957,2,3,10,4,2,5,2
4309,2,9,14,4,1,7,2
23081,3,,63,4,2,10,1
18640,1,1,1,,8,,,,,,2
278117,1,5,15,,5,,,,,,20
250534,2,30,35,4,3,8,2
250535,2,32,37,4,3,9,2
250537,2,35,40,4,3,1,2
250533,2,29,34,4,3,5,2
250538,2,35,40,4,3,10,2
250536,2,33,38,4,3,7,2
250539,2,35,40,4,3,3,2
1074,,,1,15,,,,,,,5
3803,,33,38,4,1,16
12566,1,,1,12,,,4
3849,2,27,32,2,7,13,2
3800,,34,39,4,2,6
3801,,30,35,4,2,8
3802,,29,34,4,2,9
3804,,31,36,4,2,10
8747,,30,35,4,2,1
3805,,27,32,4,2,7
3806,,32,37,4,2,3
3807,,28,33,4,2,5
5795,1,,1,12,,,4,,,,20
3258,1,,1,12,,,4
21038,1,,5,,8,,,,,,20
5757,2,,20,2,4,21,1
6503,2,,22,4,1,20,1
210822,2,1,25,,8,,1,16,,,,,415995
5874,1,40,40,15,,,3,,,1,,,6896
5875,1,40,40,15,,,3,,,1,,,6897
18360,3,54,60,12,,,,256
270028,2,,27,4,1,9,1
281252,2,,26,4,,11,1
19319,3,55,60,11,2,18,1
5065,1,,1,12,,,4,,,,20
219518,1,,50,12,,,1
5279,2,,20,2,15,13,1
4932,1,,11,2,7,21,1
19995,1,,55,,5,,1,,,,20
19696,1,,55,,5,,1,,,,20
19996,1,,55,,5,,1,,,,20
19994,1,,55,,5,,1,,,,20
19997,1,,55,,8,,1,,,,20
255010,1,,1,12,,,4,,,,20
277132,2,,15,,14,,1,,202,65,5
5138,1,10,10,12,,,1
3578,2,,15,4,2,7,1
276695,2,,15,2,2,15,1
1561,2,,15,4,1,20,1
5601,,,1,15,,,,,,,10
853,1,11,16,2,,13
9247,1,,1,12,,,4,,,,20
6246,1,,1,12,,,4,,,,20
6247,1,,1,12,,,4,,,,20
280831,1,1,1,12,,,4
276199,3,1,1,4,5,1,1
2287,1,5,15,,5,,,,,,20
237037,1,1,15,15
8501,1,,30,15,2,,,,,,,,10706
12050,2,,54,4,1,8,1
19957,4,60,65,4,,12,1,256
19958,4,60,65,4,,12,1,16
19959,4,60,65,4,,12,1,128
19942,2,,1,12,,,1
13470,1,,1,12,,,4
11268,1,,1,12,,,4
5442,1,,1,12,,,4
13250,1,55,1,12,,,1
3880,1,,1,12,,,4
13251,1,,1,12,,,4
3626,1,,1,12,,,4
2926,1,,1,12,,,4
3640,1,,1,12,,,4
3633,1,,1,12,,,4
3634,1,,1,12,,,4
23360,1,,1,12,,,4
22386,1,,1,12,,,4
6212,1,,1,12,,,4
5881,1,,1,12,,,4
11222,1,,1,12,,,4
10447,1,,1,12,,,4
10597,1,1,1,12,,,4
3672,1,,1,12,,,4
19002,4,60,60,12,,,1
19003,4,60,60,12,,,1
18422,4,60,60,12,,,1
18423,4,60,60,12,,,1
21220,4,60,60,12,,,1
18946,1,,1,12,,,4
15880,1,,1,12,,,4
12630,1,,1,12,,,4
227911,1,60,1,12,,,1
278836,1,,1,12,,,4
271612,1,36,1,12,,,1
271613,1,36,1,12,,,1
3630,1,,1,12,,,4
268518,1,,1,12,,,4
20383,4,,1,12,,,4
221260,1,1,1,15,,,1
252665,1,,1,12,,,4
3637,1,,1,12,,,4
249692,1,,1,12,,,4
13469,1,,1,12,,,4
267087,1,,1,12,,,4
251781,1,,1,12,,,4,,,,10
260195,2,,55,4,1,1,1
269749,1,,1,12,,,4
272023,3,,60,12,,,4
271767,3,,33,2,10,17,1
961,1,,5,,5,,,,,,10
929,1,12,22,,1,,,,,,5
6650,1,,20,12,,,4
5509,1,24,34,,8
19008,1,24,34,,8
19009,1,24,34,,8
20027,1,,1,12,,,4,,,,10
13920,1,55,55,12,,,1
21816,1,1,1,15,3
21817,1,1,1,15,3
21818,1,1,1,15,3
21819,1,1,1,15,3
21820,1,1,1,15,3
21821,1,1,1,15,3
21822,1,1,1,15,3
21823,1,1,1,15,3
280395,1,1,1,12,,,4
22387,1,,1,12,,,4
7077,1,,45,7,10,,,,,,20
10509,1,,1,12,,,4,,,,4
280397,1,1,1,12,,,4
19802,4,58,58,12,,,1
5104,1,,1,12,,,4
280396,1,1,1,12,,,4
2797,1,,1,12,,,4
280398,1,1,1,12,,,4
10446,1,,1,12,,,4
257126,1,40,1,12,,,1
13164,3,56,61,4,,12,1
10286,1,,45,7,10,,,,,,20
246780,1,1,1,12,,,4
5805,1,,1,12,,,4,,,,20
6948,1,,1,15,,,1
12783,3,58,63,2,15,13,2
6912,1,,1,12,,,4
6913,1,,1,12,,,4
265066,1,,1,12,,,4
18488,4,,1,12,,,4
228696,4,,1,12,,,4
19579,2,,60,4,,2,1,2
19585,3,,60,4,,2,1,2
19586,3,,68,4,,2,1,2
271766,3,,33,2,5,17,1
16168,1,35,45,,5,,,,,,20
4265,1,20,30,,6,,,,,,10
4377,1,,25,7,1,,,,,,20
4633,2,,25,15,,,,,,,,25
8503,2,,25,15
3491,2,20,25,2,4,13,2
4497,1,,25,1,,18
3487,2,14,19,2,8,17,2
6214,2,11,16,2,5,17,2
6062,1,,10,4,1,9,1
13874,1,,45,15,4
238985,1,,1,12,,,4,,,,20
20074,1,25,35,,5,,,,,,20
15809,1,29,34,2,18,26
216949,1,,1,12,,,1
18879,4,60,66,4,,11,1
288928,4,1,10,4,,11,1
4378,1,,30,,,,,,202,125,20
7359,2,24,29,4,2,10,2
4019,,43,48,2,,21
3486,1,,25,7,7,,,,,,20
1510,,7,12,2,4,21
4235,1,,30,7,6,,,,,,20
8505,2,,35,15
16885,1,,50,15,,,,,,,,250
12204,1,,35,7,8,,,,,,20
12215,1,25,35,,5,,,,,,20
9364,1,,1,12,,,4
4234,1,,30,7,6,,,,,,20
7372,2,30,35,11,3,18
18662,1,1,1,,8,,,,,,5
2581,1,,1,,7,,,,2942,20,20
4307,2,5,10,4,1,10,2
8545,1,,1,,7,,,,2942,175,20
7941,2,37,42,2,,13,2
7933,2,42,47,4,4,8,2
7930,2,41,46,4,4,5,2
7919,2,40,41,4,4,10,2
7934,2,42,47,4,4,1,2
8507,2,,45,15
7921,2,40,42,4,4,7,2
7918,2,40,41,4,4,3,2
12257,2,37,42,4,3,6,2
22197,3,60,68,4,4,6,2
6491,1,,1,12
2448,1,32,37,4,6,14
7371,2,30,35,11,2,18
3027,1,20,25,2,2,15
14530,1,,58,,7,,,,2942,225,20
4798,2,20,25,4,1,16,2
15082,2,51,56,4,3,6,2
252594,2,51,56,4,3,8,2
15077,2,46,51,4,3,9,2
15078,2,50,55,4,3,10,2
15080,2,54,59,4,3,1,2
19938,,,1,15,,,,,,,10
15079,2,52,57,4,3,7,2
15408,1,,55,7,6,,,,,,20
15081,2,56,61,4,3,3,2
15076,2,48,53,4,3,5,2
2871,1,15,25,,8,,,,,,20
2519,1,10,15,6,3,24,,,,,200
20501,1,,55,7,6,,,,,,20
21225,,,1,15,,,,,,,10
6451,1,,1,,7,,,,2942,125,20
8343,1,,40,7,5,,,,,,20
15811,1,30,35,2,6,17
4778,2,14,19,2,5,17,2
4400,1,,25,7,1,,,,,,10
2838,1,,25,7,7,,,,,,20
251291,2,,60,7,7,,,,,,20
279264,4,60,65,4,4,10,2
248815,1,,60,7,7,,,,,,20
3108,1,22,27,2,16,25
19043,3,53,58,4,3,6,2
19048,3,56,61,4,3,8,2
4024,,42,47,2,10,17
837,1,12,17,4,1,5
3589,1,12,17,4,1,6
3590,1,12,17,4,1,9
839,1,12,17,4,1,10
838,1,12,17,4,1,7
840,1,12,17,4,1,8
3241,1,15,25,,8,,,,,,20
3531,1,,1,,7,,,,2942,75,20
4311,2,16,21,4,1,16,2
4310,2,12,17,4,1,10,2
4316,2,17,22,4,1,7,2
5822,2,,24,4,3,10,1
276280,1,1,1,15,4,,1
3779,,27,32,2,1,17
7115,2,,15,2,,21,1,1
7116,2,,15,2,15,13,1,1
7117,2,,15,2,4,21,1,1
7118,2,,15,2,7,21,1,1
3708,1,,1,12,,,4
11366,1,,1,12,,,4
6791,2,,40,4,1,8,1
8348,3,45,50,4,2,1,2
21999,4,,60,4,4,1,1
18807,3,,62,4,3,1,1
12636,3,56,61,4,3,1,2
21317,2,,55,4,2,1,1
208765,2,1,1,15,,,1,16
208766,2,1,1,15,,,1,16
5791,1,29,29,12
286075,1,1,1,12,,,4
6888,1,1,10,,5,,,,,,20
22250,2,,20,1,2,18,2
247963,1,,60,12,,,4,,,,20
7349,2,22,27,4,2,10,2
275737,3,,61,4,3,3,1
19588,4,,65,4,,2,1,2
15799,2,,58,4,,2,1
10599,1,,1,12,,,4
10610,1,,1,12,,,4
10598,1,,1,12,,,4
10600,1,,1,12,,,4
6665,2,,26,4,3,9,1
275724,2,,10,7,12
9472,1,,1,12,,,4
5025,1,,1,12,,,4
10562,1,,47,,,,,,202,235,10
10512,2,37,42,6,3,24,,,,,200
15937,2,46,51,4,,23,2
20636,4,60,71,4,,12,1
5432,,,1,15,,,,,,,5
4931,1,,11,2,2,15,1
227931,1,1,1,15,,,1
18510,4,57,62,4,1,16,2
3749,2,,30,4,1,16,1
10143,2,59,64,4,1,20,2
15941,2,59,64,4,,23,2
281286,2,,57,4,,2,1
9365,1,,1,12,,,4
3461,2,,24,4,1,20,1
19971,2,,45,,6,,1,,356,150,5
286270,,,1,15,,,,,,,20
18831,4,60,78,2,1,17,1
23464,4,60,78,2,4,13,1
16345,4,60,78,2,7,13,1
18866,4,60,78,2,4,13,1
18828,4,60,78,2,,13,1
18837,4,60,78,2,18,26,1
23465,4,60,78,2,5,17,1
18877,4,60,78,2,8,17,1
18848,4,60,78,2,13,22,1
18871,4,60,78,2,6,17,1
18868,4,60,78,2,5,17,1
23467,4,60,78,2,7,13,1
18840,4,60,78,2,15,13,1
18835,4,60,78,2,2,15,1
18844,4,60,78,2,13,21,1
18826,4,60,78,4,6,14,1
23466,4,60,78,2,15,21,1
18860,4,60,78,2,3,26,1
23468,4,60,78,4,,23,1
23469,4,60,78,4,,23,1
18874,4,60,78,2,10,17,1
260201,2,,55,4,,23,1
5360,1,,1,12,,,4,,,,20
260205,2,,55,4,,12,1
15967,2,54,59,4,,23,2
246684,1,1,1,12,,,4,,,,20
275831,2,,58,4,,11,1
19114,2,,51,2,2,15,1
4512,1,,1,12,,,4,,,,20
257328,1,,8,4,2,10,1
20043,3,58,63,4,3,6,1
20088,3,48,53,4,3,6,1
20089,3,40,43,4,3,6,1
20090,3,28,33,4,2,6,1
20050,3,58,63,4,3,8,1
20091,3,48,53,4,3,8,1
20092,3,40,43,4,3,8,1
20093,3,28,33,4,2,8,1
20055,4,60,65,4,3,3,1
257878,1,,10,4,3,5,1
20054,3,58,63,4,1,8,1
20094,3,48,53,4,1,8,1
20095,3,38,43,4,1,8,1
20096,3,28,33,4,1,8,1
20047,3,58,63,4,1,6,1
20097,3,48,53,4,1,6,1
20098,3,38,43,4,1,6,1
20099,3,28,33,4,1,6,1
20225,1,45,55,,8,,1,,,,20
20061,4,60,65,4,1,3,1
20226,1,25,35,,8,,1,,,,20
20227,1,35,45,,8,,1,,,,20
20042,3,58,63,4,4,6,1
20106,3,48,53,4,4,6,1
20107,3,40,43,4,4,6,1
20108,3,28,33,4,3,6,1
20049,3,58,63,4,4,8,1
20109,3,48,53,4,4,8,1
20110,3,40,43,4,4,8,1
20111,3,28,33,4,3,8,1
20058,4,60,65,4,4,3,1
20052,3,58,63,4,2,8,1
20112,3,48,53,4,2,8,1
20113,3,38,43,4,2,8,1
20114,3,28,33,4,2,8,1
20045,3,58,63,4,2,6,1
20115,3,48,53,4,2,6,1
20116,3,38,43,4,2,6,1
20117,3,28,33,4,2,6,1
20059,4,60,65,4,2,3,1
20053,3,58,63,4,2,8,1
20100,3,48,53,4,2,8,1
20101,3,38,43,4,2,8,1
20102,3,28,33,4,2,8,1
20046,3,58,63,4,2,6,1
20103,3,48,53,4,2,6,1
20104,3,38,43,4,2,6,1
20105,3,28,33,4,2,6,1
20060,4,60,65,4,2,3,1
20237,1,35,45,,7,,1,,2942,175,20
20044,3,58,63,4,3,6,1
20118,3,48,53,4,3,6,1
20119,3,40,43,4,3,6,1
20120,3,28,33,4,2,6,1
20051,3,58,63,4,3,8,1
20121,3,48,53,4,3,8,1
20122,3,40,43,4,3,8,1
20123,3,28,33,4,2,8,1
20056,4,60,65,4,3,3,1
20041,3,58,63,4,4,6,1
20124,3,48,53,4,4,6,1
20125,3,40,43,4,4,6,1
20126,3,28,33,4,3,6,1
20048,3,58,63,4,4,8,1
20127,3,48,53,4,4,8,1
20128,3,40,43,4,4,8,1
20129,3,28,33,4,3,8,1
20057,4,60,65,4,4,3,1
20243,1,45,55,,7,,1,,2942,225,20
20244,1,25,35,,7,,1,,2942,125,20
257255,2,,8,4,6,14,1
263423,1,,7,4,3,7,1
275443,1,1,1,12,,,4
5809,1,,1,12,,,4,,,,20
12356,1,,1,12,,,4,,,,20
263420,1,,8,4,3,8,1
10958,1,,1,12,,,4
3117,1,,1,12,,,4
4250,2,20,25,4,2,6,2
3719,2,25,30,4,1,16,2
252449,2,22,27,4,2,8,2
4247,2,24,29,4,2,10,2
4244,2,15,20,4,2,5,2
4251,2,21,26,4,2,3,2
210055,1,,1,12,,,4,,,,20
3692,1,,1,12,,,4,,,,20
3657,1,,1,12,,,4
210329,1,,1,15,,,1,8
8095,1,1,1,,8,,1
8684,1,,1,12,,,4,,,,20
221320,1,1,50,,8,,1
263493,1,,1,12,,,4,,,,20
8564,1,,1,12,,,1
252029,1,5,15,,5,,,,,,20
23713,1,,1,15,,,,,,,,,30156
260185,3,,55,4,3,8,1
9595,1,,1,12,,,4,,,,20
9619,1,,1,12,,,4
210724,1,1,1,12,,,1
21618,4,60,78,4,4,9,1
234012,1,,60,7,9,,,,,,20
21645,4,60,77,4,2,8,1
11131,1,,1,12,,,4
22648,1,,1,15,,,1
20455,1,,1,12,,,4
21161,1,58,60,12,,,1
20457,1,,1,12,,,4
22649,1,,1,15,,,1
20456,1,,1,12,,,4
21160,1,58,60,12,,,1
20459,1,,1,12,,,4
22650,1,,1,15,,,1
20454,1,,1,12,,,4
21159,1,58,60,12,,,1
21158,1,58,60,12,,,1
20458,1,,1,12,,,4
275615,3,53,58,4,2,8,2
275613,3,53,58,4,2,10,2
275614,3,53,58,4,2,6,2
10569,1,,50,15,,,1
252671,,,5,15,,,,,,,5
275903,1,,1,12,,,4
17406,1,5,15,,5,,,,,,20
17194,1,,5,15,3,,,,,,20
17196,1,1,5,,5,,,,,,20
281243,1,1,1,12,,,4
217717,1,,1,15,,,1
5848,1,,1,12,,,4,,,,20
11418,,,1,15,,,,,,,5
276236,3,,1,15,4,,1
239119,1,1,1,12,,,4,,,,100
18362,3,54,60,12,,,,16
17028,1,,48,15,1,,,,,,20
284868,1,,52,,,,1,,,,10
20620,1,,50,15,,,1,,,,5
6051,1,10,20,,1,,,,,,5
3006,1,20,25,4,,12,,16
4030,1,40,45,4,,12,,16
239016,1,1,1,7,8,,,,,,20
737,1,,1,12,,,1
22176,1,,1,15,3,,,,,,20
8950,1,45,55,,5,,,,,,20
257330,1,,10,4,1,20,1
257345,2,,13,2,5,17,1
260178,2,,52,4,4,5,1
16311,1,,1,12,,,4
286426,2,,15,4,1,16,1
9650,2,,55,4,3,5,1
3732,1,,30,4,1,1,1
19788,3,60,60,15,,,1,256
5099,1,10,10,12,,,1
277988,2,,11,2,15,13,1
269902,1,1,1,,14,,,,,,20
3184,2,15,20,2,15,13,2
19979,3,,65,4,,12,1
9355,,,1,15,,,,,,,20
1274,1,,1,12,,,,,,,20
18607,1,,1,,8,,1
21438,1,,1,15,,,1,,,,100
253249,1,,60,12,,,4
22263,1,1,1,15,3
208739,1,1,1,15,,,1,1
4841,1,,1,12,,,4
13536,1,,1,12,,,4
10327,1,,1,12,,,4
9530,1,,1,12,,,4
12351,4,60,60,15,5,,3,,,1,,,16081
18245,4,40,40,15,5,,1,,,1,,,22724
1041,3,40,40,15,5,,3,,,1,,,578
5668,3,40,40,15,5,,3,,,1,,,6654
5665,3,40,40,15,5,,3,,,1,,,6653
19029,4,60,60,15,5,,1,,,,,,23509
1134,1,40,40,15,,,3,,,1,,,459
5663,1,40,40,15,,,3,,,1
12330,4,60,60,15,5,,3,,,1,,,16080
8583,1,40,40,15,,,3,,,1,,,8980
18796,4,60,60,15,5,,3,,,1,,,23250
18798,4,60,60,15,5,,3,,,1,,,23252
18797,4,60,60,15,5,,3,,,1,,,23251
1132,3,40,40,15,5,,3,,,1,,,580
1133,1,40,40,15,,,3,,,,,,581
275736,3,,61,4,,2,1
6805,1,,1,12,,,4
210183,1,1,25,12,,,4
17692,2,,23,4,,11,1
271664,2,,33,2,,13,1
17037,1,,50,15,1,,,,,,20
7906,1,,1,12,,,4
2506,1,3,8,2,2,15
270180,1,,25,12,,,4,,,,20
3727,1,15,25,,5,,,,,,20
13929,1,35,45,,5,,,,,,20
2692,1,,20,7,11,,,,,,20
210330,1,1,20,15,,,1
13851,1,25,35,,5,,,,,,20
207973,1,1,1,15
19183,1,,1,,8,,,,,,200
239223,1,,1,12,,,4
271646,,,1,15
280392,1,1,1,12,,,4
281284,2,,11,4,2,5,1
272427,3,60,65,4,8,28,1
4499,1,,35,1,,18
12364,2,,60,7,11,,,,,,20
254780,1,,60,12,,,4,,,,50
1931,1,,1,12,,,4
272015,1,,60,15
12775,2,51,56,2,1,17,2
19441,1,,1,7,11,,,,,,5
21616,4,60,78,2,2,15,1
18144,1,1,60,12,,,1,,,,100
13626,1,,1,12,,,4
18598,1,,10,15,,,1
3693,1,,1,12,,,4
282418,1,,1,12
243203,1,50,1,15,,,1
246888,1,50,1,15,,,1
15706,2,,57,2,15,13,1
2511,1,9,14,2,3,26
263335,2,,13,4,2,6,1
15704,2,,60,4,,2,1
257943,2,,8,4,1,16,1
3574,1,,15,11,3,18,1
4690,1,8,13,4,2,6
2975,1,9,14,4,2,8
3207,1,9,14,4,2,9
4689,1,8,13,4,1,16
20367,3,,1,15
2765,,18,23,2,15,13
20084,3,,52,15,,12,1
3573,1,,15,11,2,18,1
8181,1,4,9,2,3,26
270017,2,,20,1,,18,1
257135,,1,1,4,6,14
19070,1,,1,12,,,4
19069,1,,1,12,,,4
274929,2,,39,2,1,17,1
6300,,,1,15,,,,,,,10
20933,4,,1,12,,,1,1424
10639,1,1,1,12,,,4,,,,20
213526,1,1,40,12,,,4
216633,1,,1,12,,,1
18299,1,,1,12,,,4
249796,1,45,55,,5,,,,,,20
18300,1,55,65,,5,,,,,,20
269920,1,,60,12,,,4,,,,12
253341,1,,60,12,,,4,,,,20
260307,1,,58,1,,18,1
274979,1,,1,12,,,4,,,,12
274560,,,60,2,10,17,1
251641,1,,1,12,,,4,,,,10
222962,1,1,50,,8,,1
279273,4,60,65,2,3,26,2
18638,3,53,58,4,,12,2,,202,290
12946,1,,1,12,,,4
213379,3,,40,7,5,,,,,,20
10384,2,60,65,4,4,5,2
209838,1,1,25,15,,,1
270343,1,,1,12,,,4,,,,20
19106,3,,63,2,6,17,1
1179,1,5,15,,5,,,,,,20
4386,1,21,31,,14
22636,3,55,60,15,,,1
12435,1,,1,12,,,,,,,20
19316,2,51,54,6,2,24,1,,,,200
19317,2,51,54,6,3,24,1,,,,200
763,2,7,12,4,2,9,2
22671,4,60,80,4,4,9,2
22669,4,60,80,4,4,5,2
22670,4,60,80,4,4,10,2
23019,4,60,83,4,4,1,1
22699,4,,80,4,4,7,1
22940,4,60,83,4,4,3,1
13467,1,,58,7,9,,,,,,20
264356,1,,1,12,,,4,,,,20
7514,3,,40,2,19,26,1,128
17505,1,,1,12,,,1
7972,1,,45,7,10,,,,,,20
17002,2,,61,2,,13,1
206390,2,3,5,4,9,28,1,64,,,,,410097
2950,2,,25,2,10,17,1
13327,4,60,60,15,5,,3,,,1,,,17459
4327,3,35,40,4,1,16,2
22665,4,60,80,4,3,9,2
22664,4,60,80,4,3,5,2
23033,4,60,83,4,3,1,1
22666,4,60,80,4,3,10,2
22702,4,,80,4,3,7,1
22967,4,,83,4,3,3,1
20876,3,,61,12,,,,401,,,250
22399,4,60,78,4,8,28,1
20879,3,,61,12,,,,1110,,,250
23004,4,60,83,4,8,28,1
20875,3,,61,12,,,,393,,,250
20878,3,,61,12,,,,1362,,,250
263411,2,,16,4,8,28,1,1024
20881,3,,61,12,,,,1102,,,250
279250,4,60,65,4,8,28,2
272429,3,60,65,4,8,28,1
220606,3,55,60,4,8,28,1
213594,2,28,40,4,8,28,1,1024,,,,,424760
227444,2,1,60,4,8,28,1,1024,,,,,439765
23197,3,60,65,4,8,28,2
220915,2,1,50,4,8,28,1,1024,,,,,431449
20877,3,,61,12,,,,466,,,250
20874,3,,61,12,,,,141,,,250
279251,4,60,65,4,8,28,2
210534,2,1,25,4,8,28,1,1024,,,,,410021
206954,2,1,10,4,8,28,1,1024,,,,,410025
20882,3,,61,12,,,,1037,,,250
242268,2,1,1,,8,,1
5050,1,,1,13,,,4
5533,1,,1,12,,,4
274384,2,,58,4,,2,1
16204,1,,55,7,12,,,,,,20
9256,1,,1,12,,,1
230908,4,1,71,12,,,1,128
230948,4,1,71,12,,,1,128
14628,1,,1,12,,,4
254840,1,1,1,12,,,4,,,,3
18256,1,,55,7,11,,,,,,20
21925,1,1,1,15,,,4
12586,1,,50,,8,,,,,,50
227381,4,,55,15,,,1
227356,4,,55,15,,,1
227403,4,,55,15,,,1
18688,1,,1,12
6516,1,,1,12,,,4,256
227377,4,,55,15,,,1
227352,4,,55,15,,,1
227399,4,,55,15,,,1
10593,2,,1,12,,,,,,,20
12424,2,47,53,4,4,6,2
12426,2,54,59,4,4,8,2
12425,2,49,54,4,4,9,2
12422,2,55,60,4,4,5,2
250589,2,52,57,4,4,10,2
12427,2,54,59,4,4,1,2
12429,2,56,61,4,4,7,2
12428,2,47,53,4,4,3,2
21232,4,60,60,15,,,1
21237,4,60,60,15,,,1
15930,2,51,56,4,,23,2
12562,1,,1,12,,,4
229057,,,1,15,,,,,,,20
274756,2,50,55,4,2,1,1
18605,1,,1,12,,,4
12648,1,,1,12,,,4
12649,1,,1,12,,,4
268336,1,,60,12,,,4
14396,1,,1,12,,,4
12732,1,,1,12,,,4,,,,20
12785,1,,1,12,,,4
21987,1,,1,12,,,4
3340,1,,22,12,,,,,,,10
18944,1,,1,12,,,4,,,,100
16312,1,,1,12,,,4,,,,10
279962,1,,4,,8,,,,182,20,20
277218,2,,28,4,1,8,1
21983,1,,1,12,,,1
252674,1,,1,12,,,4,,,,10
254584,1,1,1,12,,,4
5797,1,,1,12,,,4,,,,20
5833,1,,1,12,,,,,,,20
269247,1,1,1,15,,,1
279023,,,1,15,,,1,,,,10
20612,1,,1,15,,,4,,,,10
6509,1,5,10,4,3,6
6506,1,6,11,4,3,8
6507,1,5,10,4,3,9
6508,1,4,9,4,1,16
6510,1,6,11,4,3,10
2482,1,1,3,2,,13
220214,1,,1,12,,,4,,,,5
219345,3,50,50,4,,12,1
220216,1,1,1,12,,,4
7291,1,,1,12,,,4
5565,1,,55,15,1,,,,,,5
4790,2,20,25,4,1,16,2
18408,3,57,62,4,1,10,2
2231,2,,40,4,1,20,1
12646,1,,1,12,,,1
6435,1,,1,12,,,4,,,,20
13366,,,1,15,,,,,,,20
243177,3,,1,13,,,1
286312,,,1,15,,,,,,,20
236355,1,,61,15,,,1
236384,1,,61,15,,,1
236395,1,,61,15,,,1
275969,3,60,63,4,,11,1
275968,3,60,63,4,,11,1
275970,3,60,63,4,,11,1
275971,3,60,63,4,,11,1
9060,1,,42,7,1,,,,,,20
12772,2,49,54,2,5,17,2
5272,1,,1,12,,,4
5219,1,,1,12,,,4
6498,1,,1,12
6499,1,,1,12
6500,1,,1,12
6501,1,,1,12
4700,1,16,21,4,2,3
8594,1,,1,12,,,4
18854,3,,1,4,,12,1,1
18856,3,,1,4,,12,1,4
18857,3,,1,4,,12,1,8
18858,3,,1,4,,12,1,256
18859,3,,1,4,,12,1,128
18862,3,,1,4,,12,1,16
18863,3,,1,4,,12,1,1024
18864,3,,1,4,,12,1,2
209611,3,,1,4,,12,1,4
209612,3,,1,4,,12,1,8
209613,3,,1,4,,12,1,16
209614,3,,1,4,,12,1,2
209615,3,,1,4,,12,1,256
209616,3,,1,4,,12,1,1
209617,3,,1,4,,12,1,1024
209618,3,,1,4,,12,1,128
13350,1,,1,12,,,4
22524,2,,1,15,,,1,,,,250
22523,2,,1,15,,,1,,,,250
18834,3,,1,4,,12,1,1
18845,3,,1,4,,12,1,64
18846,3,,1,4,,12,1,4
18849,3,,1,4,,12,1,8
18850,3,,1,4,,12,1,128
18851,3,,1,4,,12,1,16
18852,3,,1,4,,12,1,256
18853,3,,1,4,,12,1,1024
209619,3,,1,4,,12,1,1
209620,3,,1,4,,12,1,256
209621,3,,1,4,,12,1,16
209622,3,,1,4,,12,1,8
209623,3,,1,4,,12,1,128
209624,3,,1,4,,12,1,1024
209625,3,,1,4,,12,1,64
209626,3,,1,4,,12,1,4
277237,2,40,45,4,4,5,1
6947,1,20,20,,8,,,8,,,20
6949,1,28,28,,8,,,8,,,20
6950,1,36,36,,8,,,8,,,20
8926,1,44,44,,8,,,8,,,20
8927,1,52,52,,8,,,8,,,20
8928,1,60,60,,8,,,8,,,20
5654,1,24,24,15,1,,,8,40,,10
3759,2,,33,4,1,10,1
272064,3,58,63,4,,11,1
272065,3,48,53,4,,11,1
272066,3,38,43,4,,11,1
272067,3,28,33,4,,11,1
1702,,,1,15,,,,,,,5
12220,1,,1,12,,,4,,,,20
11269,1,,1,12,,,4,,,,10
268580,1,,1,12,,,4,,,,50
4887,1,,1,12,,,4,,,,20
262816,1,,1,12,,,4,,,,5
279601,1,,1,12,,,4,,,,8
5055,1,,1,12,,,4,,,,20
5853,1,,1,12,,,4,,,,20
271778,1,,1,12,,,4
219928,1,,50,12,,,1
219924,1,,40,12,,,1
219957,1,,50,12,,,1
219778,1,,25,12,,,1
219959,1,,50,12,,,1
219925,1,,40,12,,,1
219937,1,,50,12,,,1
219938,1,,50,12,,,1
219958,1,,50,12,,,1
219776,1,,25,12,,,1
219926,1,,40,12,,,1
219803,1,,25,12,,,1
275882,1,,1,12,,,4
3792,,29,34,4,1,6
3793,,27,32,4,1,8
3794,,33,38,4,1,9
3795,,31,36,4,1,16
8746,,28,33,4,1,1
3796,,28,33,4,1,10
3797,,34,39,4,1,7
3798,,30,35,4,1,3
3799,,32,37,4,1,5
9529,1,,1,15
9532,1,,1,15
15800,2,,58,2,7,13,1
2629,1,,1,13,,,4
5430,,,1,15,,,,,,,5
277153,1,,1,12,,,4
281254,2,,17,2,4,13,1
12841,1,,1,12,,,1,,,,250
15467,2,,31,4,,11,1
1257,1,,1,12,,,4
9172,1,37,47,,1,,,,,,5
217693,1,,30,,8,,4,,,,5
215366,2,25,30,4,1,6,2
215365,2,25,30,4,1,3,2
12641,4,57,63,4,3,5,2
281143,1,18,1,15,4,,1
5541,2,23,28,2,4,13,2
256044,,,1,15,,,,,,,5
5500,2,,25,7,11,,,,,,20
9369,1,,1,12,,,4,,,,20
3575,1,,30,7,7,,,,,,20
21150,1,,35,15
7071,1,,30,7,1,,,,,,5
6043,1,,33,,6,,,,164,165,5
250604,2,26,31,2,13,13,2
4390,1,,35,,,,,,202,175,10
4634,2,,30,15,,,,,,,,70
8504,2,,30,15
250606,2,33,38,2,4,21,2
2772,1,,30,7,7,,,,,,20
279982,1,,60,,8,,,,185,300,20
2856,1,,1,12,,,4,,,,20
5519,1,,1,12,,,4
1013,1,,1,12,,,4,,,,20
5464,1,,1,12,,,4
6042,1,,30,,6,,,,164,150,5
281660,2,,27,2,16,25,1
4387,1,,32,7,1,,,,,,20
2637,1,,1,12,,,4
20502,3,,52,4,6,14,1
20069,4,55,60,2,10,17,1
20220,4,55,60,2,10,17,1
13875,1,,45,15,,,,,,,,175
17522,1,,1,12,,,4,,,,20
15420,1,,50,7,6,,,,,,50
15066,3,53,58,4,2,5,2
252486,4,56,61,4,2,7,2
15067,3,49,54,4,2,3,2
10999,1,,1,12,,,4
270089,2,,45,4,2,10,1
6731,2,15,20,4,3,5,2
6730,2,11,16,4,3,5,2
6733,2,23,28,4,3,10,2
22132,1,1,1,15,3
22141,1,,1,15,3,,,,,,20
4535,2,,31,4,,11,1
20490,1,,1,12,,,4
22286,1,,1,15,3
6258,1,,1,12,,,4,,,,20
3166,2,,15,4,3,5,1
4653,2,,45,4,3,8,1
12976,3,15,20,2,7,13,2
3160,2,,15,4,6,14,1
11173,1,,1,12,,,4
14227,1,,50,7,5,,,,,,20
279259,4,60,65,2,7,13,2
271667,2,,33,2,5,17,1
4777,2,13,18,2,5,17,2
17038,1,,60,15,1,,,,,,20
6177,1,,12,4,3,9,1
213370,2,,40,7,6,,1,,,,20
190180,1,,1,12,,,4
5101,1,,1,12,,,4
3621,1,,1,12,,,4
10642,1,,1,12,,,4
7497,2,35,40,4,,11,2
3403,,,1,15,,,,,,,5
20865,2,,1,12,,,,,,,250
5612,1,,13,4,2,9,1
9800,2,24,29,4,,23,2
2326,1,,10,4,1,9,1
18663,1,,1,12,,,1
10820,2,,15,4,1,6,1
1529,2,,35,7,11,,,,,,20
5619,1,,1,12,,,4
3850,2,30,35,2,7,13,2
15206,2,,20,4,,23,1
15388,2,47,52,4,2,6,2
11674,1,,1,12,,,4,,,,20
11859,2,,45,4,,23,1
7680,1,,1,12,,,4,,,,20
13154,1,,1,,8,,1
11285,1,40,45,6,2,24,,,,,200
13818,,51,56,2,,21
4922,1,,5,4,3,5,1
4947,2,,11,2,15,13,1
22198,4,60,70,4,6,14,2
279505,1,22,22,2,7,21,4,,,,20
4553,,,1,15,,,,,,,5
277232,2,,35,4,3,6,1
18642,1,,1,12,,,4
6757,2,,38,4,,11,1
2207,1,11,16,2,15,13
17262,1,,1,13
281308,2,,42,2,8,17,1
280203,1,,1,12,,,4
9380,3,45,50,2,7,13,1
9633,2,,45,4,2,8,1
9632,2,,45,4,2,10,1
19042,2,,48,4,2,5,1
9236,1,,1,12,,,4
254550,1,,1,12,,,4,,,,20
12724,1,,1,12,,,4
7735,1,,1,12,,,4
254546,1,,1,12,,,4
279379,1,,1,12,,,4
12891,1,,1,12,,,4
12525,1,,1,12,,,4
20870,3,,61,12,,,,1296,,,250
22224,1,1,1,12,,,4
7207,1,,1,12,,,4
9368,1,,1,12,,,4
275738,3,,61,4,,11,1
10680,1,1,1,12,,,4
8168,1,,45,7,6,,,,,,20
19601,4,,65,4,,2,1,128
270225,2,,51,4,,12,1
271965,,1,1,2,14,21
5942,1,,1,12,,,4
6756,1,,5,1,,18,1
17325,1,,1,12,,,4
274753,3,40,45,2,15,13,1
19884,4,60,66,2,10,17,1
21308,1,,1,15,3,,3,,,,,,26529
2560,1,,1,12,,,4
3238,1,,1,12,,,4
3460,1,,1,12,,,4
23570,4,60,81,4,,12,1
3925,1,,1,12,,,4
6992,1,,1,12,,,4
6993,1,,1,12,,,4
6895,1,,1,12,,,4
6996,1,,1,12,,,1
276467,1,,1,12,,,4
15328,1,,1,12,,,4
12894,1,,1,,8,,4
5839,,,1,15
279961,1,,18,,8,,,,185,140,20
3914,1,,45,1,,18
4663,1,4,9,4,1,6
2959,1,4,9,4,1,8
3641,1,3,8,4,1,9
4662,1,3,8,4,1,16
2960,1,4,9,4,1,10
15925,2,5,10,4,,23,2
228123,2,1,60,,8,,1,16,,,,,402853
2595,1,,35,,5,,,,,,20
6671,2,,27,4,3,7,1
238811,1,,1,12,,,4,,,,20
12457,1,,60,12,,,1,,,,20
12455,1,,60,12,,,1,,,,20
12459,1,,60,12,,,1,,,,20
12450,1,,60,12,,,1,,,,20
12458,1,,60,12,,,1,,,,20
16606,2,,5,4,1,20,1,16
12460,1,,60,12,,,1,,,,20
12451,1,,60,12,,,1,,,,20
266157,1,,1,12,,,4,,,,10
280703,1,,30,15,2,,,,,,,,1309547
17688,2,,40,4,4,8,1
2633,1,22,26,,1,,,,,,10
3863,1,,1,12,,,4,,,,20
12212,1,35,45,,5,,,,,,20
4595,1,,1,,5,,,,,,10
4139,2,,37,4,1,8,1
276686,1,,10,2,2,15,1
250560,3,30,35,4,3,6,1
250550,3,40,45,4,4,8,1
250570,3,35,40,4,3,10,1
250555,3,50,55,4,4,10,1
250580,3,42,47,4,4,3,1
250565,3,47,52,4,4,8,1
250575,3,50,55,4,4,6,1
250585,3,45,50,4,4,9,1
10654,2,,30,4,1,10,1
228136,1,,60,5,,,1
10622,1,,1,12,,,4
206387,2,1,25,4,9,28,1,64,,,,,410095
219935,1,1,1,12,,,4
5472,1,1,10,,5,,,,,,20
278098,1,,59,12,,,4,,,,20
274383,2,,58,2,15,13,1
16972,1,,1,12,,,4
235786,2,,1,7,11,,1,,,,99
6245,1,,1,12,,,4
19023,1,,1,12,,,4
10745,2,,50,4,2,3,1
8046,1,,1,9,,,1
19805,2,,45,15,,,1,,,,20
3785,,33,38,2,,21
1697,,,1,15,,,,,,,10
269716,2,,18,2,15,21,1
3107,1,11,16,2,16,25
14661,2,44,49,4,2,6,2
13585,1,,1,12,,,4
3517,1,,1,12,,,4
1262,1,,15,,8,,1
286287,,,1,15,,,,,,,20
221017,1,1,1,15,,,1
6624,1,,1,12,,,4
5830,1,,1,12,,,4
267001,1,,60,12,,,4
267003,1,,1,12,,,4
262433,1,,60,,5,,1,,,,20
275741,3,,61,4,3,6,1
272925,1,,1,12,,,4
17242,1,,1,13
5396,1,,1,13,,,1
12382,2,,1,13,,,1
281350,2,,1,13,,,1
284092,3,,1,15,,,1,,,,2
284093,4,,1,15,,,1,,,,3
19602,2,,60,4,,2,1,256
19603,3,,60,4,,2,1,256
19604,3,,68,4,,2,1,256
19605,4,,65,4,,2,1,256
6065,1,,1,12,,,4
286271,,,1,15,,,,,,,20
3358,1,,37,7,9,,,,,,20
6066,1,,1,12,,,4
6192,1,,1,12,,,4
6072,1,,1,12,,,4
6073,1,,1,12,,,4
279822,1,1,1,12,,,4,,,,30
279821,1,1,1,12,,,4,,,,6
5006,1,,1,12,,,4
221371,1,1,1,15,,,1
265837,1,1,1,12,,,4,,,,20
22100,3,,66,4,3,7,1
10717,1,,1,12,,,4
10715,1,,1,12,,,4
10722,1,,1,12,,,4
10718,1,,1,12,,,4
6191,2,,24,4,1,8,1
286272,,,1,15,,,,,,,20
13306,1,,1,13,,,,,,,20
3356,1,,24,7,9,,,,,,20
285327,1,1,1,4,,19,1
22954,4,60,85,4,,12,1
2446,1,22,27,4,6,14
7908,1,,1,12,,,4
18953,1,,1,12,,,4
206344,1,,1,12,,,4
271740,2,,33,4,1,9,1
15198,1,,40,4,,19,1
272695,1,,40,4,,19,1
281296,2,,25,2,6,17,1
236357,2,,61,15,,,1
236382,2,,61,15,,,1
236393,2,,61,15,,,1
16402,3,55,60,4,3,9,1,4
16400,3,55,60,4,3,6,1,4
16425,3,58,63,4,3,5,1,4
23292,3,60,68,4,3,5,1,4
16426,3,58,63,4,3,7,1,4
23293,3,60,68,4,3,7,1,4
16395,3,55,60,4,2,9,1,1024
23294,3,60,68,4,2,5,1,1024
16399,3,55,60,4,2,6,1,1024
16422,3,58,63,4,2,7,1,1024
23295,3,60,68,4,2,7,1,1024
16421,3,58,63,4,2,5,1,1024
17565,3,55,60,4,1,6,1,256
17563,3,55,60,4,1,9,1,256
17567,3,58,63,4,1,7,1,256
23296,3,60,68,4,1,7,1,256
17568,3,58,63,4,1,20,1,256
23297,3,60,68,4,1,20,1,256
16412,3,55,60,4,4,9,1,2
16433,3,58,63,4,4,5,1,2
23272,3,60,68,4,4,5,1,2
16411,3,55,60,4,4,6,1,2
16435,3,58,63,4,4,7,1,2
23273,3,60,68,4,4,7,1,2
16417,3,58,63,4,2,5,1,8
16398,3,55,60,4,2,6,1,8
16394,3,55,60,4,2,9,1,8
23298,3,60,68,4,2,5,1,8
16419,3,58,63,4,2,7,1,8
23299,3,60,68,4,2,7,1,8
16430,3,58,63,4,4,5,1,1
16407,3,55,60,4,4,6,1,1
23300,3,60,68,4,4,5,1,1
16431,3,58,63,4,4,7,1,1
23301,3,60,68,4,4,7,1,1
16404,3,55,60,4,4,9,1,1
17597,3,55,60,4,1,6,1,16
17595,3,55,60,4,1,9,1,16
17599,3,58,63,4,1,7,1,16
23302,3,60,68,4,1,7,1,16
17600,3,58,63,4,1,20,1,16
23303,3,60,68,4,1,20,1,16
16370,3,55,60,4,1,9,1,128
16414,3,58,63,4,1,7,1,128
23304,3,60,68,4,1,7,1,128
16413,3,58,63,4,1,20,1,128
16367,3,55,60,4,1,6,1,128
23305,3,60,68,4,1,20,1,128
16401,3,58,63,4,3,8,1,4
16403,3,58,63,4,3,10,1,4
23278,3,60,66,4,3,8,1,4
23279,3,60,66,4,3,10,1,4
16393,3,58,63,4,2,8,1,1024
16397,3,58,63,4,2,10,1,1024
23280,3,60,66,4,2,10,1,1024
23281,3,60,66,4,2,8,1,1024
17562,3,58,63,4,1,8,1,256
17564,3,58,63,4,1,10,1,256
23282,3,60,66,4,1,10,1,256
23283,3,60,66,4,1,8,1,256
16410,3,58,63,4,4,10,1,2
23274,3,60,66,4,4,10,1,2
16409,3,58,63,4,4,8,1,2
23275,3,60,66,4,4,8,1,2
16392,3,58,63,4,2,8,1,8
16396,3,58,63,4,2,10,1,8
23284,3,60,66,4,2,10,1,8
23285,3,60,66,4,2,8,1,8
16405,3,58,63,4,4,8,1,1
16406,3,58,63,4,4,10,1,1
23286,3,60,66,4,4,10,1,1
23287,3,60,66,4,4,8,1,1
17594,3,58,63,4,1,8,1,16
17596,3,58,63,4,1,10,1,16
23288,3,60,66,4,1,10,1,16
23289,3,60,66,4,1,8,1,16
16369,3,58,63,4,1,8,1,128
16391,3,58,63,4,1,10,1,128
23290,3,60,66,4,1,10,1,128
23291,3,60,66,4,1,8,1,128
16338,1,40,40,15,,,1,,,1,,,458
864,2,33,38,2,7,13,2
3602,1,5,10,4,1,6
3603,1,5,10,4,1,9
793,1,5,10,4,1,10
794,1,5,10,4,1,7
792,1,5,10,4,1,8
795,1,5,10,4,1,5
5130,1,13,13,9,,,,8,,,,,5267
5129,1,22,22,9,,,,8,,,,,5268
5126,1,13,13,9,,,,8,,,,,5169
5127,1,13,13,9,,,,8,,,,,5264
5131,1,13,13,9,,,,8,,,,,5265
5132,1,22,22,9,,,,8,,,,,5266
276899,3,1,38,4,,11,1
778,1,2,7,2,,21
1389,1,2,7,2,4,21
1195,1,3,6,2,5,17
247970,1,1,5,15,,,4
13703,1,,1,,8,,4,,,,20
15692,2,,38,2,19,26,1
5081,1,,5,1,,18
15852,1,,1,12,,,4,,,,20
4780,,,1,15,,,,,,,5
4909,2,,15,4,2,7,1
13892,1,15,30,12,,,4
4896,1,,1,12,,,4,,,,20
5467,1,,10,7,8,,,,,,20
14062,1,40,40,15,,,3,,,,,,18363
15697,2,,38,4,1,8,1
5838,1,,1,12,,,4
5022,1,,1,12,,,4
15690,2,,41,4,,2,1
5020,1,,1,13
6788,2,35,42,4,2,6,1
6773,2,35,42,4,3,5,1
266889,1,38,1,12,,,1
5846,1,,1,12,,,4
10479,2,,50,15,,,1
12472,1,,1,12,,,4
13725,1,,1,12,,,4
5801,1,,1,12,,,4,,,,20
14542,1,,1,,8,,4
5800,1,,1,12,,,4
5799,1,,1,12,,,4
5826,1,,1,12
4085,1,,1,12,,,4
1987,1,,1,12,,,4
18284,2,,1,,8,,1,,,,10
5063,1,,1,12,,,4
238057,1,,1,12,,,4
2209,1,19,24,2,15,13
21416,4,60,70,2,15,13,1,256
286201,1,1,1,12,,,4
267089,1,,1,13,,,1
267137,1,1,1,12,,,1
267138,1,1,1,12,,,1
271721,1,,1,13,,,1
8027,1,,1,12,,,4
4891,1,,1,12,,,4
18625,1,,1,12,,,4
207733,1,1,1,15,,,1
10595,2,,1,15,,,1
12122,2,,50,15,,,1
277269,1,,1,12,,,4
22217,1,,1,12,,,4
278097,1,,59,12,,,4,,,,20
216617,1,,1,12,,,4
277224,2,,35,4,2,6,1
3615,1,,1,12,,,4
5074,1,,1,12,,,4
9600,1,,12,4,1,7,1
1741,,12,17,4,1,16
1738,,14,19,4,3,6
1739,,15,20,4,3,8
1740,,11,16,4,3,9
1742,,13,18,4,3,10
1743,,14,19,4,3,7
1744,,15,20,4,3,3
1745,,11,16,4,3,5
3035,1,,1,12,,,4
8428,1,,1,12,,,4
270051,2,,35,4,,11,1
286288,,,1,15,,,,,,,20
286290,,,1,15,,,,,,,20
238345,1,1,1,12,,,1
265105,1,,1,12,,,4,,,,8
9255,1,,1,12,,,1
16263,1,,1,12,,,4
3257,1,,1,12,,,4,,,,20
3256,1,,1,12,,,4,,,,20
281675,2,,30,4,1,1,1
21027,1,,1,12,,,4
20868,3,,61,12,,,,21,,,250
2507,1,11,16,2,2,15
3999,,49,54,4,3,5
3992,,47,52,4,3,6
3993,,48,53,4,3,8
3994,,53,58,4,3,9
8752,,49,54,4,3,1
3995,,52,57,4,1,16
3996,,54,59,4,3,10
3997,,51,56,4,3,7
3998,,50,55,4,3,3
268520,1,1,1,12,,,1
268506,1,1,1,12,,,4
286313,,,1,15,,,,,,,20
19117,2,,50,4,4,7,1
11510,1,,1,12,,,4
19034,1,,1,12,,,4
19035,2,,50,15,,,1
2491,1,3,8,2,1,17
4093,,,1,15,,,,,,,5
11403,,,1,15,,,,,,,10
11411,,23,28,2,4,21
3170,,,1,15,,,,,,,10
21589,1,,1,15,3,,,,,,20
21714,1,,1,15,3,,,,,,20
804,1,,25,1,,18
2295,,,1,15,,,,,,,5
3023,1,16,21,2,3,26
14344,3,,55,7,12,,,,,,20
5576,1,,25,1,,18
772,1,,1,12,,,4,,,,20
2480,1,1,3,2,5,17
11104,1,,1,12,,,4
4370,1,,26,,,,,,202,105,10
5637,1,,30,7,11,,,,,,5
8508,,,1,15,,,,,,,5
5118,,,1,15,,,,,,,10
11084,3,,25,7,12,,,,,,20
11139,3,,35,7,12,,,,,,20
21590,1,,1,15,3,,,,,,20
21716,1,,1,15,3,,,,,,20
5575,1,,25,1,,18
5871,,,1,15,,,,,,,5
1725,1,,35,1,,18
2445,1,17,22,4,6,14
6754,1,,15,1,,18,1
22203,1,,1,7,7,,,,,,20
12799,2,,55,7,11,,,,,,20
21591,1,,1,15,3,,,,,,20
21717,1,,1,15,3,,,,,,20
11178,3,,45,7,12,,,,,,20
13893,1,45,55,,5,,,,,,20
21592,1,,1,15,3,,,,,,20
21718,1,,1,15,3,,,,,,20
857,1,,25,1,,18
4053,1,,1,12,,,4,,,,20
835,1,2,12,,8,,1
2129,1,1,5,4,6,14
933,1,,25,1,,18
8426,,,1,15,,,,,,,20
19934,,,1,15,,,,,,,10
4398,1,,40,,,,,,202,200,10
3670,,,1,15,,,,,,,5
6915,1,,1,12,,,4
2486,1,1,3,2,5,17
4627,1,,1,12,,,4,,,,5
4584,,,1,15,,,,,,,5
1288,1,,1,7,11,,,,,,5
3782,,30,35,2,5,17
21593,1,,1,15,3,,,,,,20
21719,1,,1,15,3,,,,,,20
1200,1,1,5,4,6,14
21595,1,,1,15,3,,,,,,20
21720,1,,1,15,3,,,,,,20
23557,4,60,81,2,3,26,1
18512,1,,55,7,11,,,,,,5
18224,,,1,15,,,,,,,40
286069,1,1,1,12,,,4
19292,1,29,34,2,4,13
251520,1,15,5,12,,,4
277518,1,1,1,2,4,13
19293,1,50,55,2,4,13
2690,1,,5,4,3,6,1
7270,1,,1,12,,,4,,,,20
19149,4,60,66,4,2,6,2
17011,3,,60,7,11,,,,,,20
277960,3,40,40,15,5,,3,,,1,,,1303075
10054,1,,46,4,,4
60,1,,5,4,2,5,1
9261,,,30,15,,,,,,,10
3372,1,,25,7,11,,,,,,20
5480,1,15,25,,5,,,,,,20
1015,1,,19,7,8,,,,,,20
12209,1,15,25,,5,,,,,,20
278159,1,,1,12,,,4,,,,20
9682,2,,44,4,2,6,1
255721,1,,36,7,11,,,,,,20
227844,3,,60,1,,18
271626,2,1,1,15,4,,1,,165,300
270882,2,1,1,15,4,,1
19482,1,,1,12,,,4,,,,20
221257,1,1,1,15,,,1
221259,1,1,1,15,,,1
21984,1,,1,12,,,4
15909,1,30,35,2,13,22
15906,1,10,15,2,13,22
15907,1,20,25,2,13,22
6253,1,,1,12,,,4
7097,1,1,5,,5,,,,,,20
5860,1,,1,12,,,4
11942,,,1,15,,,,,,,10
235472,1,1,1,12,,,4
235645,1,1,1,12,,,4
3899,,,1,15
220346,1,,50,5,,,1
22513,4,60,88,4,1,7,1
12295,2,,15,4,1,7,1
22690,3,,66,4,3,7,1
21316,2,,55,4,4,7,1
7949,2,,36,4,2,7,1,8
224806,2,1,50,,8
251290,2,,60,7,7,,,,,,20
250619,3,58,63,2,6,17,1
19510,3,58,63,4,,11,1
19511,3,48,53,4,,11,1
19512,3,38,43,4,,11,1
19513,3,28,33,4,,11,1
20429,3,18,23,4,,11,1
16517,3,55,60,4,3,9,1,4
16525,3,58,63,4,3,5,1,4
16529,3,55,60,4,3,6,1,4
22874,3,60,68,4,3,5,1,4
16527,3,58,63,4,3,7,1,4
22875,3,60,68,4,3,7,1,4
16493,3,55,60,4,2,9,1,1024
16504,3,58,63,4,2,5,1,1024
22877,3,60,68,4,2,5,1,1024
22878,3,60,68,4,2,7,1,1024
16502,3,58,63,4,2,7,1,1024
16495,3,55,60,4,2,6,1,1024
17574,3,55,60,4,1,6,1,256
17575,3,55,60,4,1,9,1,256
17571,3,58,63,4,1,7,1,256
22881,3,60,68,4,1,7,1,256
17572,3,58,63,4,1,20,1,256
22884,3,60,68,4,1,20,1,256
22879,3,60,68,4,2,5,1,8
16500,3,55,60,4,2,6,1,8
16505,3,58,63,4,2,5,1,8
16508,3,58,63,4,2,7,1,8
22880,3,60,68,4,2,7,1,8
4816,2,19,24,4,3,7,2
16522,3,58,63,4,3,5,1,64
16520,3,55,60,4,3,6,1,64
22876,3,60,68,4,3,5,1,64
16523,3,58,63,4,3,7,1,64
22887,3,60,68,4,3,7,1,64
16513,3,58,63,4,4,5,1,1
16512,3,55,60,4,4,9,1,1
16511,3,55,60,4,4,6,1,1
22872,3,60,68,4,4,5,1,1
22873,3,60,68,4,4,7,1,1
16515,3,58,63,4,4,7,1,1
17615,3,55,60,4,1,9,1,16
22882,3,60,68,4,1,7,1,16
17614,3,55,60,4,1,6,1,16
17611,3,58,63,4,1,7,1,16
22885,3,60,68,4,1,20,1,16
17612,3,58,63,4,1,20,1,16
16488,3,55,60,4,1,6,1,128
22883,3,60,68,4,1,7,1,128
16490,3,58,63,4,1,7,1,128
16491,3,58,63,4,1,20,1,128
22886,3,60,68,4,1,20,1,128
19550,3,58,63,2,7,13,1
19551,3,48,53,2,7,13,1
19552,3,38,43,2,7,13,1
19553,3,28,33,2,7,13,1
20430,3,18,23,2,7,13,1
21667,4,60,76,4,4,7,1
22000,3,,66,4,4,7,1
19312,4,55,60,4,,23,1
268559,1,7,7,12,,,1
3516,1,,1,12,,,4
217398,1,28,38,,2,,,,,,20
250342,1,25,25,,2,,,,,,20
11642,2,,50,12,,,4
11644,2,,50,12,,,4
11622,2,,50,12,,,4
11643,2,,50,12,,,4
11645,2,,50,12,,,4
11646,2,,50,12,,,4
11647,2,,50,12,,,4
11648,2,,50,12,,,4
11649,2,,50,12,,,4
10998,2,,20,7,12,,,,,,20
4278,1,,1,12,,,,,,,20
250331,1,25,25,,2,,,,,,20
19297,2,30,35,,8
191204,2,1,1,,8,,1,,,,999
247239,1,3,13,,1,,,,,,5
257226,,,1,15,,,,,,,10
16202,2,,50,7,12,,,,,,20
249232,2,49,54,2,19,26,2
1254,1,,28,4,,,1
250939,1,15,45,,1,,,,,,20
858,1,3,13,,1,,,,,,5
287967,1,1,13,,1,,1,,,,20
5511,1,12,22,,8
19006,1,12,22,,8
19007,1,12,22,,8
6990,1,,1,12,,,4
3823,1,23,33,,1,,,,,,5
250340,1,25,25,,2,,,,,,20
10938,2,,10,7,12,,,,,,20
11287,2,5,15,2,19,26,2
20747,1,40,50,7,12
3385,1,14,24,,1,,,,,,5
287969,1,1,24,,1,,1,,,,20
23194,1,1,60,,8,,1,,,,3
250945,1,15,55,,1,,,,,,20
1705,2,,30,7,11,,,,,,20
11134,2,,30,7,12,,,,,,20
11289,2,26,31,2,19,26,2
11174,2,,40,7,12,,,,,,20
16892,1,,30,,8,,1
250933,1,15,5,,1,,,,,,20
7510,2,,20,4,1,20,1,128
4623,1,33,43,,1,,,,,,5
3388,1,15,25,,2,,,,,,20
20746,1,30,40,7,12
287979,1,1,40,7,12,,1
5766,2,22,27,4,1,20,2
3777,,,28,15,1,,,8,,,20
18426,1,,1,12,,,4
13362,,,1,15,,,,,,,20
5539,1,,1,12,,,4
287090,1,2,17,4,,23,1
5354,1,,1,12,,,4
1637,1,,1,12,,,4
5594,1,,1,12,,,4
5948,1,,1,12,,,4
2891,1,,1,12,,,4
274559,3,,1,15
274697,3,,1,15
274701,3,,1,15
274689,3,,1,15
276471,3,,1,15
274561,3,,1,15
274562,3,,1,15
274684,3,,1,15
274693,3,,1,15
274563,3,,1,15
274698,3,,1,15
274702,3,,1,15
274690,3,,1,15
276472,3,,1,15
274564,3,,1,15
274565,3,,1,15
274686,3,,1,15
274694,3,,1,15
274566,3,,1,15
274699,3,,1,15
274703,3,,1,15
274691,3,,1,15
276473,3,,1,15
274567,3,,1,15
274568,3,,1,15
274687,3,,1,15
274569,3,,1,15
274695,3,,1,15
274570,3,,1,15
274700,3,,1,15
274704,3,,1,15
274692,3,,1,15
276474,3,,1,15
274571,3,,1,15
274572,3,,1,15
274688,3,,1,15
274573,3,,1,15
274696,3,,1,15
278066,3,,1,15
15998,1,,1,12,,,4
7508,2,,10,4,,23,1,128
9513,2,,10,2,10,17,1,128
211472,2,1,25,4,7,28,1,2,,,,,416037
208849,2,1,10,4,7,28,1,2,,,,,425618
11733,2,50,50,9
213513,2,18,40,4,7,28,1,2,,,,,416028
205218,2,5,5,4,7,28,1,2,,,,,403920
272436,3,60,65,4,7,28,1
23203,3,60,65,4,7,28,2
18333,2,50,50,9
22402,4,60,78,4,7,28,1
228175,3,55,60,4,7,28,1
279248,4,60,65,4,7,28,2
249442,3,40,45,4,7,28,1
205420,2,1,1,4,7,28,1,2,,,,,410002
208851,2,1,10,4,7,28,1,2,,,,,410001
272435,3,60,65,4,7,28,1
23006,4,60,83,4,7,28,1
18334,2,50,50,9
18332,2,50,50,9
11736,2,50,50,9
11732,2,50,50,9
11734,2,50,50,9
11737,2,50,50,9
21289,3,60,60,9,,,,514,,,,,25291
21288,3,60,60,9,,,,514,,,,,25290
1139,1,30,30,9,,,,514,,,,,4987
8912,1,10,10,9,,,,514,,,,,639
8914,1,22,22,9,,,,514,,,,,639
8920,1,34,34,9,,,,514,,,,,639
8931,1,46,46,9,,,,514,,,,,639
8944,1,58,58,9,,,,514,,,,,639
1138,1,4,4,9,,,,514,,,,,498
1136,1,18,18,9,,,,514,,,,,5573
1144,1,34,34,9,,,1,514,,,,,642
5683,1,50,50,9,,,,514,,,,,1020
5672,1,20,20,9,,,,514,,,,,879
5673,1,28,28,9,,,,514,,,,,5614
5674,1,36,36,9,,,,514,,,,,5615
8929,1,44,44,9,,,,514,,,,,5615
8939,1,52,52,9,,,,514,,,,,5615
8947,1,60,60,9,,,,514,,,,,5615
8911,1,10,10,9,,,,514,,,,,639
8916,1,26,26,9,,,,514,,,,,639
8921,1,40,40,9,,,,514,,,,,639
8940,1,54,54,9,,,,514,,,,,639
1141,1,6,6,9,,,,514,,,,,639
1151,1,14,14,9,,,,514,,,,,647
1534,1,22,22,9,,,,514,,,,,1026
21290,3,60,60,9,,,,514,,,,,25292
4164,1,30,30,9,,,,514,,,,,1042
4165,1,38,38,9,,,,514,,,,,3472
8933,1,46,46,9,,,,514,,,,,3472
8941,1,54,54,9,,,,514,,,,,3472
8909,1,8,8,9,,,,514,,,,,639
8913,1,16,16,9,,,,514,,,,,639
8915,1,24,24,9,,,,514,,,,,639
8919,1,32,32,9,,,,514,,,,,639
8922,1,40,40,9,,,,514,,,,,639
8934,1,48,48,9,,,,514,,,,,639
8943,1,56,56,9,,,,514,,,,,639
4167,1,40,40,9,,,,514,,,,,2812
8935,1,50,50,9,,,,514,,,,,2812
8945,1,60,60,9,,,,514,,,,,2812
8910,1,10,10,9,,,,514,,,,,639
8917,1,30,30,9,,,,514,,,,,639
8937,1,50,50,9,,,,514,,,,,639
1150,1,6,6,9,,,,514,,,,,1152
5685,1,40,40,9,,,,514
1146,1,12,12,9,,,1,514,,,,,7328
6133,1,14,14,9,,,,514
5658,1,8,8,9,,,,514
1149,1,20,20,9,,,,514
5671,1,32,32,9,,,,514
4166,1,8,8,9,,,,514,,,,,1022
5680,1,20,20,9,,,,514,,,,,5599
8918,1,30,30,9,,,,514,,,,,5599
5660,1,16,16,9,,,,514
5661,1,26,26,9,,,,514
5662,1,36,36,9,,,,514
8930,1,46,46,9,,,,514
8942,1,56,56,9,,,,514
5678,1,36,36,9,,,,514,,,,,6940
5684,1,22,22,9,,,,514,,,,,1038
6132,1,12,12,9,,,,514
5667,1,24,24,9,,,,514
5679,1,36,36,9,,,,514
1536,1,30,30,9,,,,514
5666,1,40,40,9,,,,514
8936,1,50,50,9,,,,514
5670,1,60,60,9,,,,514
5676,1,20,20,9,,,,514,,,,,5502
5677,1,24,24,9,,,,514,,,,,2878
5682,1,38,38,9,,,,514,,,,,5627
8938,1,52,52,9,,,,514,,,,,5627
3762,1,,35,1,,18,1
3898,1,,1,12,,,1
273125,2,,60,15,1,,,,,,20
275347,2,,59,4,,12,1
23306,3,60,71,4,3,1,1,4
16428,3,58,63,4,3,1,1,4
16427,3,58,63,4,3,3,1,4
23307,3,60,71,4,3,3,1,4
16416,3,58,63,4,1,1,1,128
17598,3,58,63,4,1,1,1,16
16423,3,58,63,4,2,3,1,1024
23308,3,60,71,4,2,1,1,1024
23309,3,60,71,4,2,3,1,1024
16424,3,58,63,4,2,1,1,1024
23310,3,60,71,4,1,1,1,256
17569,3,58,63,4,1,3,1,256
23311,3,60,71,4,1,3,1,256
17566,3,58,63,4,1,1,1,256
16434,3,58,63,4,4,1,1,2
23276,3,60,71,4,4,1,1,2
16436,3,58,63,4,4,3,1,2
23277,3,60,71,4,4,3,1,2
23312,3,60,71,4,2,1,1,8
23313,3,60,71,4,2,3,1,8
16420,3,58,63,4,2,3,1,8
16418,3,58,63,4,2,1,1,8
16429,3,58,63,4,4,1,1,1
23314,3,60,71,4,4,1,1,1
16432,3,58,63,4,4,3,1,1
23315,3,60,71,4,4,3,1,1
17601,3,58,63,4,1,3,1,16
23316,3,60,71,4,1,1,1,16
23317,3,60,71,4,1,3,1,16
23318,3,60,71,4,1,1,1,128
23319,3,60,71,4,1,3,1,128
16415,3,58,63,4,1,3,1,128
16344,1,60,60,15,,,1,,,1,,,16081
14544,1,,1,12,,,4
23058,4,60,92,4,,2,1
19341,4,60,76,4,,12,1,1
3671,,,1,15,,,,,,,5
4784,,,1,15,,,,,,,5
15996,1,,53,15,2,,,,,,,,19772
3357,1,,30,7,9,,,,,,20
2304,1,1,5,,6,,,,,,10
2398,1,5,10,4,3,5
2399,1,5,10,4,3,6
2401,1,5,10,4,3,8
2402,1,5,10,4,3,9
2403,1,5,10,4,3,10
2400,1,5,10,4,3,7
15807,1,3,8,2,18,26
17056,1,,1,15,1,,,,,,20
2500,1,2,7,2,4,21
783,1,,10,7,6,,,,,,20
2780,,14,19,2,2,15
12448,1,,5,2,3,26,1
2318,1,,10,7,6,,,,,,20
7281,2,9,14,4,2,9,2
7282,2,14,19,4,2,7,2
7278,1,1,5,11,2,18
277715,1,,5,1,11,18,2
2110,1,1,4,4,1,20
2392,1,5,10,4,3,5
2393,1,5,10,4,3,6
2395,1,5,10,4,3,8
2396,1,5,10,4,3,9
2397,1,5,10,4,3,10
2394,1,5,10,4,3,7
22195,3,60,68,4,3,6,2
5816,1,,25,,8,,1
8081,,52,57,4,4,6
8082,,47,52,4,4,8
8083,,48,53,4,4,9
8080,,53,58,4,4,5
8084,,51,56,4,4,10
8755,,50,55,4,4,1
8085,,50,55,4,4,7
8086,,49,54,4,4,3
2101,1,1,1,11,2,18
3783,,31,36,2,7,21
4929,1,,9,4,2,5,1
2516,1,1,5,6,3,24,,,,,200
20500,1,,55,7,6,,,,,,20
2702,1,,1,12,,,4,,,,20
15461,2,,25,4,1,8,1
13757,1,,45,7,11,,,,,,20
4898,1,,1,12,,,4,,,,20
248613,1,15,25,,5,,,,,,20
280607,3,1,40,2,13,21,1
15456,2,,37,4,2,7,1
4946,1,,10,4,3,8,1
11826,1,,41,,14,,,,,,,,15049
6780,2,,36,4,1,6,1
3620,1,,1,12,,,4
14894,1,,51,,8,,1
3387,1,45,50,,1,,,,,,5
4238,1,,5,1,,18
1251,1,,1,,7,,,,2942,1,20
7026,1,4,9,4,1,6
2569,2,8,13,4,1,8,2
2570,1,1,6,4,1,16
2589,1,,5,7,5,,,,,,20
253664,1,,5,1,11,18,2
1746,,20,25,4,3,6
1747,,16,21,4,3,8
1748,,17,22,4,3,9
1749,,18,23,4,1,16
1750,,19,24,4,3,10
1751,,20,25,4,3,7
1752,,16,21,4,3,3
1753,,17,22,4,3,5
11905,2,,56,4,,12,1
11162,1,,1,12,,,4
11136,1,,1,12,,,4
11133,1,,1,12,,,4
230008,4,60,77,13,,,1
3731,1,,23,7,8,,,,,,20
11106,1,,1,12,,,4
1359,1,,8,4,2,10,1
12640,4,56,61,4,4,1,2
236002,1,1,1,12,,,1
6201,2,7,12,4,2,8,2
206383,2,3,5,4,9,28,1,64,,,,,410101
20008,1,47,57,,1,,,,,,5
15059,3,55,60,4,2,5,2
252561,4,56,61,4,2,1,2
12803,2,,55,7,10,,,,,,20
15060,3,52,57,4,2,7,2
15447,1,,1,12,,,4
15061,3,49,54,4,2,3,2
15462,2,,25,4,2,9,1
23042,4,60,85,4,,12,1
13933,1,45,55,,5,,,,,,20
6316,1,5,15,,5,,,,,,20
270019,2,,24,4,2,8,1
5046,1,1,30,,8,,,,,,,70
279960,1,,4,,8,,,,186,20,20
16743,1,,1,12,,,4,,,,20
21132,1,,1,15,,,1
21266,1,,1,15,,,1
20807,2,60,60,12,,,1
21378,2,60,60,12,,,1
20939,2,60,60,12,,,1
21379,2,60,60,12,,,1
20940,2,60,60,12,,,1
21380,2,60,60,12,,,1
21257,2,60,60,12,,,1
21258,2,60,60,12,,,1
21265,2,60,60,12,,,1
21381,2,60,60,12,,,1
21259,2,60,60,12,,,1
21382,2,60,60,12,,,1
21260,2,60,60,12,,,1
21261,2,60,60,12,,,1
232549,2,60,60,12,,,1
21263,2,60,60,12,,,1
21264,2,60,60,12,,,1
21262,2,60,60,12,,,1
21384,2,60,60,12,,,1
20806,2,60,60,12,,,1
21385,2,60,60,12,,,1
21514,2,60,60,12,,,1
3586,2,,16,2,1,17,1
18715,4,60,75,2,10,17,1,4
20487,4,60,75,2,10,17,1,4
5072,1,,1,12,,,4
7806,1,1,5,,5,,,,,,20
20388,1,,55,,8,,1,,,,20
5790,1,,1,12,,,4
18586,3,,35,4,,11,1
1830,,23,28,2,8,17
4840,1,,10,2,15,13,1
767,1,3,8,2,10,17
10638,2,,15,4,1,16,1
4589,1,,1,7,11,,,,,,10
4326,2,32,37,4,1,16,2
1688,,,1,15,,,,,,,5
928,1,20,25,2,10,17
5116,1,,1,7,6,,,,,,10
5120,,,1,15,,,,,,,5
3780,,28,33,2,3,26
3028,1,29,34,2,2,15
4592,1,5,15,,5,,,,,,20
254548,1,,1,12,,,4,,,,20
923,1,21,26,2,7,21
286104,1,1,1,12,,,4
18960,1,,1,12,,,4
279959,1,,60,,8,,,,197,300,20
281673,2,,28,4,,11,1
2635,,3,8,4,3,6
2642,,4,9,4,3,8
2643,,5,10,4,3,9
2644,,1,6,4,1,16
2645,,2,7,4,3,10
2646,,3,8,4,3,7
2648,,5,10,4,3,5
281059,1,1,1,,14,,1
260812,3,50,55,15,4,,3,,202,250
18804,1,,1,12,,,4
280610,1,1,1,12,,,4
22048,1,,1,12,,,4
280404,1,1,1,4,5,19,1
10741,2,,53,4,2,1,1
19522,3,58,63,4,,11,1
19523,3,48,53,4,,11,1
19524,3,38,43,4,,11,1
19525,3,28,33,4,,11,1
20431,3,18,23,4,,11,1
19570,3,58,63,2,10,17,1
19571,3,48,53,2,10,17,1
19572,3,38,43,2,10,17,1
19573,3,28,33,2,10,17,1
20434,3,18,23,2,10,17,1
11502,2,,46,4,2,3,1
5359,1,,1,12,,,4
248001,1,,1,12,,,4,,,,6
279229,1,,1,12,,,4,,,,20
275022,1,,1,12,,,4
276067,1,1,1,12,,,4
6172,1,30,30,12,,,1
11312,1,,1,12,,,4
274718,2,,57,4,4,8,1
4847,1,,1,12,,,4
22261,1,,1,15,3,,,,,,10
21815,1,,1,,8,,1,,,,10
22279,1,,1,4,,20
22278,1,,1,4,,20,1
22280,1,,1,4,,20,1
22276,1,,1,4,,20,1
190181,1,,1,12,,,4
22265,1,1,1,15,,,4
4372,2,19,24,2,3,26,2
213376,3,,40,7,7,,,,,,20
9252,1,,1,12
253597,1,,1,12,,,4,,,,10
7869,1,,16,15,,,4,,242,50,,70
5373,1,,1,15,,,,,,,5
19972,2,,40,4,1,1,1,,356,1
258530,1,,1,12,,,4
21746,1,,1,,8,,1
21744,1,,1,,8,,1,,,,20
1832,2,,17,4,1,7,1
19141,2,,50,4,,12,1
274957,2,,38,4,2,10,1
266154,1,,1,12,,,4,,,,10
768,1,4,9,2,,21
2112,1,4,9,4,2,5
17047,2,,30,4,1,3,1
213144,2,1,40,,8,,1,16,,,,,425312
247884,1,,5,7,12,,,,,,20
271870,1,40,1,15,,,1
3763,2,,40,4,6,14,1
21640,1,,1,15,,,1
21711,1,1,55,,8,,1
15851,1,,1,12,,,4,,,,20
208414,2,1,5,4,8,28,1,1024,,,,,410061
74610,2,,1,15,2,,1,,,,,,104047
279378,1,1,1,12,,,4
15981,2,42,47,4,,23,2
5817,2,,30,2,2,15,1
8411,1,,1,,8,,1
15015,1,8,13,4,1,16
15013,1,9,14,4,2,9
15019,1,16,21,4,2,3
2606,1,,1,12,,,4
5588,1,,1,12,,,4
10830,1,,53,,8,,1,,,,10
852,1,9,14,2,4,13
21407,4,60,70,2,4,21,1,1024
2667,1,,1,12,,,4
4441,1,,1,12,,,4
219519,1,,50,12,,,1
11867,2,,53,4,3,10,1
270070,2,,40,2,15,21,1
19618,2,,60,4,,2,1,4
19619,3,,60,4,,2,1,4
19620,3,,68,4,,2,1,4
19621,4,,65,4,,2,1,4
10678,1,1,1,12,,,4
4989,2,,50,4,1,20,1
7226,1,,1,12,,,4
15857,3,,60,4,,23,1
20007,1,40,50,,2,,,,,,20
249430,2,,45,7,11,,,,,,20
8047,1,,1,12,,,4,,,,20
785,1,,10,7,9,,,,,,20
10050,1,,35,1,,18
8544,1,,1,,7,,,,2942,150,20
4338,1,,40,7,5,,,,,,20
254035,1,,35,1,11,18,2
3635,1,,1,12,,,4
16189,1,,1,12,,,4
15688,1,,1,12,,,1,,,,10
1399,1,1,8,,8,,,,,,20
2091,1,10,20,,8,,,,,,10
209041,1,1,1,15,,,1,1024
9036,1,32,42,,1,,,,,,5
21112,1,,1,12,,,1
20949,1,60,1,12,,,1
277227,2,,30,4,3,1,1
21938,1,,1,12,,,4
228133,1,,60,5,,,1
240846,1,1,1,12,,,4,,,,100
232611,1,45,55,,15
4487,1,,1,12,,,4
4489,1,,1,12,,,4
286273,,,1,15,,,,,,,20
2526,1,29,34,2,15,13
241650,1,60,70,,1,,,,,,5
13701,1,,56,4,,,1
250943,1,55,55,,1,,,,,,20
17348,1,45,55,,1,,1,,,,10
13446,1,45,55,,1,,,,,,5
223913,2,40,55,,8,,1,,,,5
9421,1,48,58,,8
19012,1,48,58,,8
19013,1,48,58,,8
17351,1,45,55,,1,,1,,,,10
13444,1,49,59,,1,,,,,,5
250949,1,55,25,,1,,,,,,20
18637,2,,55,4,,12,,,202,275
18253,1,50,60,,1,,,,,,5
16896,1,,60,,8,,1
250937,1,55,5,,1,,,,,,20
13603,1,,60,4,,,1
20004,1,53,58,,2,,,,,,20
273128,2,,60,15,1,,,,,,20
272126,1,1,1,12,,,4
271630,1,,1,12,,,4,,,,20
271639,1,,1,12,,,4
281274,2,,11,2,10,17,1
207732,1,1,1,15,,,1
774,2,,7,7,11,,,,,,20
6479,1,,1,12,,,4
208833,1,1,1,,8,,1,256
20600,4,60,72,4,,11,1
22943,4,60,83,4,,2,1
282283,3,1,32,4,,11,1
280331,1,1,1,12,,,4
2545,2,,26,4,3,7,1
274030,4,1,60,7,12,,,,,,50
9240,2,,1,12,,,1
238507,1,1,1,12,,,4
5514,1,23,28,4,,,1
8007,1,48,48,,8,,1
276160,,,1,15,,,,,,,20
5513,1,38,38,,8,,1
3827,1,22,32,,1,,,,,,5
8008,1,58,58,,8,,1
255662,2,1,1,12,,,4
279956,1,,4,,8,,,,171,20,20
279267,4,60,65,4,1,6,2
246680,1,1,1,12,,,4
247238,1,1,1,12,,,4
7509,2,,20,4,1,20,1,128
221372,,1,1,15
3183,1,,1,12,,,4
205949,1,1,1,,8,,,16,,,,,402859
18775,1,,1,12,,,4
221519,3,,50,12,,,4
230018,1,,60,12,,,4
3764,2,,40,4,1,8,1
3560,2,,35,4,1,3,1
281275,2,,50,4,1,3,1
23324,1,,1,4,1,3,1
285872,1,,1,12,,,4
21350,4,60,78,4,1,3,1,16
19050,3,56,61,4,1,3,2
21665,4,60,77,4,2,3,1
21298,3,60,60,9,,,,513,,,,,25289
10789,1,,1,12,,,4
24102,3,60,60,9,,,,520,,,,,31016
21297,3,60,60,9,,,,513,,,,,25286
21299,3,60,60,9,,,,513,,,,,25288
6621,1,10,10,9,,,1,513,,,,,355
255724,2,,26,9,7,,,,2942,140,,,1259343
232434,1,,70,9,7,,,,2942,300,,,470349
255723,2,,31,9,7,,,,2942,155,,,1244434
16112,1,,36,9,7,,,,2942,180,,,7929
255726,2,,36,9,7,,,,2942,200,,,1259348
16113,1,,42,9,7,,,,2942,210,,,10840
255729,2,,55,9,7,,,,2942,275,,,1244436
6897,1,30,30,9,,,1,513
255728,2,,36,9,7,,,,2942,215,,,1259341
255731,2,,59,9,7,,,,2942,280,,,1259345
6454,2,,26,9,7,,,,2942,130,,,7935
255725,2,,45,9,7,,,,2942,215,,,1244435
255727,2,,36,9,7,,,,2942,210,,,1259344
255730,2,,58,9,7,,,,2942,265,,,1259349
6619,1,10,10,9,,,1,513
17034,1,,20,15,1,,,,,,20
4826,2,21,26,2,,21,2
6077,1,,1,12,,,4
5832,1,,1,12,,,4
248823,1,,60,7,9,,,,,,20
279591,1,,1,12,,,4,,,,20
4515,1,,1,12,,,4
10005,1,,1,12,,,4
10000,1,40,40,12,,,1
2949,2,,25,4,2,8,1
22732,4,60,88,4,,2,1
21508,2,,1,12,,,1,,,,20
21515,2,,1,12,,,1,,,,20
17759,2,,60,4,,12,1
23206,4,,90,4,,12,1
23207,4,,90,4,,12,1
23195,1,1,60,,8,,1,,,,3
238517,1,1,1,12,,,4
5113,,,1,15,,,,,,,5
263435,2,,10,4,8,28,1,1024
272027,3,,60,12,,,4
13302,1,,1,13,,,,,,,20
273801,1,,55,12,,,4
272004,1,,1,12,,,4,,,,8
6782,1,,1,,8,,4
745,1,,1,12,,,4
266428,1,35,50,12,,,1
11464,1,,1,12,,,4
11465,1,,1,12,,,4
16462,4,60,71,4,3,8,1,4
16461,4,60,65,4,3,9,1,4
16464,4,60,65,4,3,6,1,4
16463,4,60,71,4,3,10,1,4
16467,4,60,71,4,3,7,1,4
16459,4,60,71,4,2,8,1,1024
16445,4,60,65,4,2,9,1,1024
16448,4,60,71,4,2,10,1,1024
16450,4,60,71,4,2,7,1,1024
16447,4,60,65,4,2,6,1,1024
17583,4,60,71,4,1,8,1,256
17582,4,60,65,4,1,9,1,256
17584,4,60,71,4,1,10,1,256
17579,4,60,71,4,1,7,1,256
17585,4,60,65,4,1,6,1,256
16469,4,60,65,4,4,9,1,2
16470,4,60,65,4,4,6,1,2
16472,4,60,71,4,4,8,1,2
16471,4,60,71,4,4,10,1,2
16475,4,60,71,4,4,7,1,2
16460,4,60,65,4,2,9,1,8
16458,4,60,65,4,2,6,1,8
16446,4,60,71,4,2,8,1,8
16454,4,60,71,4,2,10,1,8
16456,4,60,71,4,2,7,1,8
16483,4,60,71,4,4,8,1,1
16481,4,60,65,4,4,9,1,1
16484,4,60,71,4,4,10,1,1
16482,4,60,65,4,4,6,1,1
16479,4,60,71,4,4,7,1,1
17606,4,60,65,4,1,9,1,16
17608,4,60,71,4,1,10,1,16
17603,4,60,71,4,1,7,1,16
17607,4,60,71,4,1,8,1,16
17609,4,60,65,4,1,6,1,16
16438,4,60,65,4,1,9,1,128
16437,4,60,71,4,1,8,1,128
16440,4,60,71,4,1,10,1,128
16442,4,60,71,4,1,7,1,128
16439,4,60,65,4,1,6,1,128
210499,1,,20,,8,,,,,,20
263401,2,,11,4,2,5,1
250600,4,56,61,4,4,7,2
1946,1,,1,12,,,4
191313,1,1,1,,8,,,,,,20
7953,2,,42,4,2,1,1,8
286316,,,1,15,,,,,,,20
274077,1,,1,12
3855,2,32,37,2,1,17,2
11307,2,42,47,2,2,15,2
19943,1,,60,7,11,,,,,,20
270897,1,1,1,12,,,4
270896,1,1,1,12,,,4
276272,3,1,1,4,5,1,1
9635,2,,45,4,1,16,1
11840,1,,55,4,,4,1
19383,4,60,83,4,,2,1
19366,4,60,83,4,,23,1
19384,4,60,83,4,,11,1
16008,2,,58,4,1,1,2,,202,280
279955,1,,60,,8,,,,164,300,20
4110,2,,45,2,2,15,1
17686,2,,43,2,2,15,1
4111,2,,45,2,3,26,1
17687,2,,43,2,3,26,1
270085,2,,43,2,8,17,1
270084,2,,43,2,19,26,1
17354,1,,1,12,,,4
18442,3,30,35,4,,2,1
18443,3,58,63,4,,2,1
18444,3,45,50,4,,2,1
10249,2,56,61,4,1,16,2
15942,2,60,65,4,,23,2
20814,1,60,65,2,16,25
12794,3,57,63,2,4,13,2
16023,1,,55,,14,,,,202,275,10
18237,,,1,15,,,,,,,20
281291,3,,21,4,,23,1
5273,1,,1,12,,,4,,,,20
279277,1,1,1,,8
279276,1,,1,,8,,,,,,20
274926,2,35,40,11,2,18,1
281538,2,,59,4,2,3,1,,,,20
18705,4,60,71,12,,,1,4
18704,4,60,71,12
281023,1,1,1,12,,,4
924,1,21,26,2,5,17
277979,2,1,44,2,4,13,1
3924,1,,1,12,,,4
3930,1,,1,13,,,4
3929,1,,1,12,,,4
270049,2,,32,2,10,17,1
1208,1,,1,12,,,4
4966,1,4,4,12,,,4
1827,,22,27,2,,21
12223,1,,5,7,8,,,,,,20
10398,1,,40,15,2,,,,,,,,12243
4396,1,30,40,4,,12,2,,202,200
21325,2,,58,,8,,1
11590,1,,40,,14,,,,202,200,5
4401,1,,15,15,2,,,,,,,,4055
15778,2,,58,,8,,1
12845,1,,1,12
22659,4,,60,4,,2,1
4113,2,,45,4,1,16,1
3747,2,,30,4,2,6,1
2313,1,5,15,,6,,,,,,10
4232,1,,20,7,6,,,,,,20
2319,1,,20,7,6,,,,,,20
11362,1,10,15,11,2,18
11363,1,10,15,11,3,18
286274,,,1,15,,,,,,,20
5221,1,,1,12,,,4
1205,1,15,25,,5,,,,,,20
3331,1,7,12,4,1,16
755,,,1,15,,,,,,,5
281149,,,1,15,,,1
238385,1,1,1,12,,,4
208828,1,1,1,,8,,1,16,,,,,431663
205940,2,1,10,,8,,1,16,,,,,425216
205905,2,1,10,,8,,1,16,,,,,425215
205946,2,1,25,,8,,1,16,,,,,402855
205952,1,1,1,,8,,,,,,,,402863
205951,2,1,10,,8,,1,16,,,,,402862
205945,2,1,10,,8,,1,16,,,,,402854
227365,4,,55,15,,,1
227340,4,,55,15,,,1
227387,4,,55,15,,,1
252523,3,30,35,4,2,6,1
252472,3,47,52,4,2,8,1
252543,3,45,50,4,2,9,1
252551,3,50,55,4,2,10,1
252530,3,35,40,4,2,10,1
252533,3,40,45,4,2,8,1
252538,3,42,47,4,2,3,1
252477,3,50,55,4,2,6,1
252591,3,50,55,4,3,6,1
252565,3,40,45,4,3,8,1
252573,3,45,50,4,3,9,1
252587,3,50,55,4,3,10,1
252579,3,47,52,4,3,8,1
252569,3,42,47,4,3,3,1
250946,1,25,5,,1,,,,,,20
2625,1,,1,12,,,4
279589,1,,1,12,,,4
279595,1,,1,12,,,4
279598,1,,1,12,,,4
3751,2,,30,4,3,7,1
227368,4,,55,15,,,1
227343,4,,55,15,,,1
227390,4,,55,15,,,1
12249,2,26,31,2,1,17,2
12291,1,,1,12,,,4
21032,1,,1,12,,,4
281142,1,18,1,15,4,,1
2639,1,,1,12,,,4
3959,,61,66,4,1,5
3952,,63,68,4,1,6
3953,,59,64,4,1,8
3954,,60,65,4,1,9
3955,,57,62,4,1,16
3956,,58,63,4,1,10
3958,,64,69,4,1,3
3957,,62,67,4,1,7
5353,1,,1,12,,,4
209029,1,1,1,15,,,1,8
281330,1,30,35,12,,,1
6307,1,,1,15
274974,2,1,1,15,4,,1
276088,1,,60,12,,,4,,,,20
2443,1,32,37,4,6,14
17189,1,29,34,4,6,14
3784,,32,37,2,10,17
9592,1,,1,12,,,4,,,,40
21314,1,,1,15,,,1
9253,1,,1,12
7499,1,,1,12,,,4
12250,2,29,34,2,1,17,2
1261,1,,1,12,,,4,,,,20
23326,1,1,1,,8,,1,,,,20
21189,4,,62,4,,11,1
23548,4,60,60,12,,,1
19044,3,53,58,4,2,6,2
13934,1,45,55,,5,,,,,,20
4800,2,18,23,4,3,7,2
3492,2,25,30,2,4,13,2
13442,1,46,51,,1,,,1025,,,5
281273,2,,10,4,3,9,1
277284,1,,10,12,,,4,,,,20
2678,1,,5,7,11,,,,,,20
22765,1,,1,15
15211,2,17,22,2,7,13,2
271913,3,58,63,4,,11,1
271914,3,48,53,4,,11,1
271915,3,38,43,4,,11,1
271916,3,28,33,4,,11,1
18675,1,,1,15
276685,2,,14,2,2,15,1
2249,1,,10,4,6,14,1
2224,1,,5,2,15,13,1
5580,1,,5,2,4,21,1
1159,1,,5,2,10,17,1
248007,2,,12,2,15,13,1
1161,1,,5,2,7,21,1
248006,2,,12,2,7,21,1
5579,1,,5,2,5,17,1
11119,1,,1,12,,,4,,,,20
19339,4,60,76,4,,12,1,640
3616,1,,1,12,,,4
5237,1,24,24,,8,,,8,,,20
6951,1,38,38,,8,,,8,,,20
9186,1,52,52,,8,,,8,,,20
11196,2,,57,4,,2,1
20214,4,55,60,2,15,21,1
270069,2,,41,2,15,21,1
20632,4,60,71,4,,11,1
1893,2,,20,2,1,17,1
270013,2,,20,4,2,8,1
270012,2,,20,4,1,10,1
2640,1,,1,12,,,4,,,,20
1894,1,,1,12,,,4,,,,20
253260,1,61,60,15,,,1
6064,1,,1,12,,,4
18956,1,,1,12,,,4,,,,20
247840,1,,1,,8,,1
2901,1,1,4,2,14,21
247816,1,,1,12,,,4,,,,20
12840,1,,1,12,,,1,,,,250
7339,1,,40,4,,11
247754,1,1,5,,2,,,,,,20
1449,2,,24,4,,11,1
250330,1,5,5,,2,,,,,,20
19298,2,15,20,,8
4596,1,5,15,,1,,,,,,5
251930,,,1,15,,,,,,,10
250938,1,5,25,,1,,,,,,20
118,1,1,5,,1,,,,,,5
287966,1,1,5,,1,,1,,,,20
5512,1,1,10,,8
19004,1,1,10,,8
19005,1,1,10,,8
250339,1,5,5,,2,,,,,,20
3384,1,12,22,,1,,,,,,5
20745,1,20,30,,8
2455,1,5,15,,1,,,,,,5
287968,1,1,15,,1,,1,,,,20
250944,1,5,55,,1,,,,,,20
3165,1,,1,12,,,4
4381,2,,28,4,,12,,,202,140
2456,1,5,15,,1,,,,,,5
5232,1,,18,,8,,1
250932,1,5,45,,1,,,,,,20
3382,1,1,8,,2,,,,,,20
20744,1,5,15,,8
4864,1,,1,12,,,4,,,,10
277844,2,35,40,4,,12,1
278744,2,35,40,12,,,1
6081,1,,1,12,,,4
5847,1,,1,12,,,4,,,,20
278201,1,20,1,12,,,4,,,,30
7206,1,,1,12,,,4
277972,1,,1,12,,,4
2252,1,,1,12,,,4
241655,1,60,70,,8,,,,,,5
241656,1,60,70,,8,,,,,,5
2782,,19,24,2,2,15
277505,1,,1,12,,,4
276201,2,40,45,4,3,7,1
277255,2,,12,2,3,26,1
258323,1,,60,12,,,4,,,,20
219773,1,,1,15,,,1
219526,1,,1,15,,,1
219775,1,,1,15,,,1
219774,1,,1,15,,,1
12192,1,,1,12,,,4
21519,1,,1,15,,,1,,,,20
3629,1,,1,12,,,4
4976,2,,41,4,2,7,1
3919,1,,1,12,,,4,,,,20
16970,1,,1,12,,,4
3860,1,,40,7,7,,,,,,20
285280,2,34,39,2,16,25,1,,2938,195
10508,2,36,41,2,3,26,2
21228,1,,45,15
10561,1,,43,7,1,,,,,,20
250609,2,40,45,2,13,13,2
250610,2,40,45,2,8,17,2
7931,2,41,46,4,3,1,2
10514,1,,43,,,,,,202,205,10
10513,2,44,49,6,3,24,,,,,200
8364,1,25,35,,5,,,,,,20
10510,2,39,44,2,3,26,2
8663,2,,40,4,,12,4,,164,210
5758,2,,50,15,,,,,,,,225
8506,2,,40,15
10576,1,40,50,4,,12,2,,202,250
3858,1,,40,7,7,,,,,,20
8686,1,1,1,12,,,4
7924,2,40,43,4,3,9,2
7925,2,40,44,4,3,10,2
7920,2,40,42,4,3,7,2
7932,2,42,47,4,3,3,2
7967,2,,43,,6,,,,164,215,5
250607,2,36,41,2,15,13,2
7969,2,,43,,6,,,,164,215,20
250611,2,42,47,2,15,13,2
10559,1,,39,7,1,,,,,,20
250608,2,38,43,2,5,17,2
11415,1,45,55,,5,,,,,,20
2607,1,,1,12,,,4
10719,1,,41,,14,,,,202,205
8524,2,38,1,12,,,1
5865,1,,1,12,,,4
227685,1,,1,12,,,4,,,,5
217737,1,1,45,12,,,4
2659,1,,1,12,,,4
281269,2,,10,4,1,9,1
4542,1,15,25,,5,,,,,,20
271912,1,,1,12,,,4
5951,1,,30,,8,,1,,,,10
5835,1,,1,12,,,4
5834,1,,1,12,,,4
5836,1,,1,12,,,4
18288,1,,1,,5,,,,,,20
6931,1,,1,12,,,4
254547,1,,1,12,,,4
19163,4,60,70,4,2,6,2
279952,1,,60,,8,,,,186,300,20
249470,3,50,55,4,,12,1
16983,4,55,60,4,2,1,2
225676,1,1,1,15,,,1
18506,3,57,62,4,2,8,2
278051,1,,1,12,,,4,,,,20
204688,1,1,1,,8
204689,1,1,1,,8
204690,1,1,1,,8
12218,1,35,45,,5,,,,,,20
6184,1,,1,12,,,4,,,,20
191661,3,1,1,,8,,1,,,,5
7338,1,,10,4,,11
4602,1,35,45,,5,,,,,,20
16604,2,,10,4,1,20,1,16
5818,2,,30,2,19,26,1
1645,1,35,45,,5,,,,,,20
18632,1,25,35,,5,,,,,,20
14342,1,,55,7,5,,,,,,20
14155,2,,60,1,,18
15802,3,51,56,4,1,8,2
14140,3,57,62,4,1,1,2
18409,3,57,62,4,1,10,2
14137,3,53,58,4,1,7,2
254133,1,,60,1,11,18,2
18486,3,56,61,4,1,20,2
14139,3,56,61,4,1,3,2
14138,3,55,60,4,1,5,2
219517,1,,50,15,,,,,,,20
21721,1,,1,,5,,,,,,10
252427,3,10,15,4,2,8,1
219520,1,,50,12,,,1
6709,2,13,18,4,2,5,2
11884,2,,33,4,1,3,1
10641,1,,1,12,,,4,,,,20
219514,1,,50,15,,,,,,,20
22273,3,,52,4,2,1,1
4383,2,24,29,2,3,26,2
217314,2,23,27,2,3,26,1
268484,2,,31,2,8,17,1,2
5413,1,,1,12,,,4,,,,20
3853,2,31,36,2,8,17,2
15204,2,,18,2,19,26,1
12383,1,,1,12,,,4,,,,20
262802,1,,1,12,,,4,,,,12
279331,1,,1,12,,,4
14339,1,,1,12,,,4
3514,1,,1,12,,,4
18818,1,,1,12,,,1
7297,1,,33,4,,23,1
189427,1,,1,15
8766,1,45,55,,5,,,,,,20
287964,1,1,55,,5,,1,,,,20
2532,1,41,46,2,4,21
11040,1,,50,12,,,,,,,20
15454,1,,1,12,,,4
206176,1,,1,12,,,4
1206,2,,25,7,11,,,,,,20
5589,1,,10,4,3,10,1
5179,1,5,5,12,,,1
238463,1,1,1,12,,,4,,,,5
5170,1,,1,12,,,4,,,,20
286339,1,1,1,12,,,4,,,,20
285963,1,,1,12,,,1
216645,2,,1,5,,,1
210667,1,1,25,12,,,1
247786,1,,5,7,12,,,,,,20
209779,1,1,1,12,,,4,,,,20
4435,1,,1,12,,,4,,,,20
210668,1,1,25,12,,,1
210665,1,1,25,12,,,1
274964,1,,1,15,4,,,,,,250
281280,2,,60,4,3,10,1
4742,1,,1,12,,,4,,,,20
9597,1,,1,12,,,4,,,,20
9621,1,,1,12,,,4
3496,1,,1,12,,,4,,,,20
13465,1,,56,7,9,,,,,,20
231778,1,55,65,,5,,,,,,20
2898,1,2,7,4,3,5
280430,1,,1,12,,,4
281253,2,,17,2,1,17,1
260168,2,,52,4,1,16,1
279257,4,60,65,4,3,10,2
249873,1,15,25,,5,,,,,,20
3551,1,,1,12,,,4
6188,2,,15,4,3,8,1
9518,2,,36,4,2,10,1
202641,1,1,1,15,,,1,8
938,1,,1,12,,,4
2720,1,,1,12,,,4
267266,1,,1,12,,,4,,,,20
19974,1,,1,12,,,,,,,20
3502,1,,1,12,,,4,,,,20
3506,1,,1,12,,,4
3508,1,,1,12,,,4
280504,1,,60,12,,,4,,,,20
277247,2,,12,2,4,21,1
3087,1,,15,,1,,,,,,10
3553,1,,1,12,,,4
205961,1,1,1,15
281031,1,5,1,12,,,1
281039,1,1,1,12,,,4
4544,1,25,35,,5,,,,,,20
20692,2,55,60,4,,11,2
17323,1,,1,12,,,4
215820,1,,25,5,,,1
13363,,,1,15,,,,,,,20
286263,,,1,15,,,,,,,20
16976,1,,1,12,,,4
275434,2,,59,4,3,6,1
220351,1,,1,12,,,4,64
221349,1,,1,12,,,4
221347,1,,1,12,,,4
221348,1,,1,12,,,4
730,1,,11,7,8,,,,,,20
1468,1,,16,7,8,,,,,,10
3663,1,1,10,,5,,,,,,20
3716,1,,1,12,,,4,,,,20
5780,2,13,18,4,2,6,2
5783,2,33,38,4,2,9,2
5781,2,14,19,4,2,5,2
252426,3,10,15,4,2,8,1
1470,1,,25,1,,18
270004,2,,14,4,2,10,1
278515,1,1,1,12,,,4
281636,3,,58,4,,2,1
268109,1,,1,15,2,,,,,,,,1281641
2784,1,,1,12,,,4
6279,1,,1,12
6280,1,,1,12
6276,1,,1,12
6277,1,,1,12
6278,1,,1,12
8427,,,15,15,,,,,,,20
3770,1,15,25,,5,,,,,,20
22320,1,,1,15,,,1
227796,1,1,60,,8,,1
227797,1,1,60,,8,,1
10442,1,,1,12,,,4
21043,1,16,16,12,,,4
4654,1,,1,12,,,4
19425,2,,1,,8,,1
265782,1,,1,12,,,4
9248,1,,1,12,,,4
236878,2,1,1,15,,,1
236879,2,1,1,15,,,1
236880,2,1,1,15,,,1
216879,1,1,40,,8,,,128
11419,,,1,15,,,,,,,10
12037,1,,30,7,8,,,,,,20
12214,1,15,25,,5,,,,,,20
13156,1,,1,,8,,4
252452,2,30,30,,6,,,,,,10
252436,2,15,15,,6,,,,,,10
249396,3,20,25,4,8,28,1,1024
252487,2,50,50,,6,,,,,,10
4832,2,24,29,4,2,7,2
3449,2,,15,4,1,16,1
252462,2,40,40,,6,,,,,,10
14368,1,17,22,4,1,3
15946,2,18,23,4,,23,2
15938,2,53,58,4,,23,2
277910,2,35,40,4,,12,1
5536,1,,1,12,,,4
211777,1,1,1,15,,,1,128
7072,1,,25,7,11,,,,,,10
286008,1,1,1,12,,,4,,,,20
3707,1,,1,12
11413,1,,1,,8,,4
11412,1,,1,12,,,4
276087,1,,60,12,,,4,,,,50
5073,1,,1,12,,,4
254877,1,,1,12,,,4
209843,1,,25,5,,,1
21040,1,,1,4,,20,1
20951,1,,1,12,,,4
21042,1,,1,15,,,1
21039,1,,1,4,,,1
19022,2,,50,2,20,17,1,,356,100
19969,2,,40,4,1,8,1,,356,1
18229,,,1,15
19973,1,,1,12,,,4
15876,1,,1,12,,,4
14095,1,6,11,4,1,9
15970,2,10,15,4,,23,2
14098,1,5,10,4,1,16
14102,1,8,13,4,1,10
14110,1,8,13,4,1,8
14099,1,7,12,4,1,6
19344,4,60,76,4,,12,1,64
18172,2,,60,12,,,1
6052,1,28,38,,1,,,,,,5
948,1,1,1,2,7,21
19118,2,,50,2,19,26,1
281588,3,1,60,2,6,17,1
20645,2,,60,4,,2,1
9537,1,,1,15,,,1
7887,1,,1,12,,,4
23036,4,60,83,4,,2,1
21678,4,60,76,4,,2,1
10778,2,,60,4,,2,1
13811,2,,60,4,,2,1
228141,1,,60,5,,,1
18760,3,57,62,4,,11,1
255875,1,1,1,12,,,4,,,,20
275851,1,1,1,12,,,4,,,,20
22484,2,,1,15,,,1,,,,100
227690,1,1,1,12,,,4,,,,10
6167,1,,1,12,,,4
9628,1,,1,12,,,4
272017,3,,60,12,,,4
3625,1,,1,12,,,4
9471,1,,1,12,,,4
277519,3,60,60,,8,,1
19379,4,60,83,4,,12,1
51,1,,1,4,1,8
52,,1,1,4,1,7
6098,,1,1,4,1,20
6119,,1,1,4,1,20
6144,,1,1,4,1,20
53,1,,1,4,,4
274919,2,,40,2,19,26,1
2661,1,,1,12,,,4
16262,1,,1,12,,,4
11263,3,,40,2,19,26,1,128
3081,1,,1,12,,,4
6251,1,,1,12,,,4,,,,20
7512,2,,31,4,1,20,1,128
9515,2,,31,4,1,5,1,128
254065,3,45,50,4,1,9,1
254053,3,42,47,4,1,3,1
254063,3,45,50,4,1,9,1
254051,3,42,47,4,1,3,1
254061,3,45,50,4,1,9,1
254049,3,42,47,4,1,3,1
254071,3,45,50,4,1,9,1
254059,3,42,47,4,1,3,1
254067,3,45,50,4,1,9,1
254055,3,42,47,4,1,3,1
254069,3,45,50,4,1,9,1
254057,3,42,47,4,1,3,1
12299,1,,8,4,1,10,1
272314,1,1,1,12,,,1
212225,3,,30,12,,,1
20725,4,,60,7,12,,,,,,20
3905,1,,1,12,,,4
5732,1,,1,12,,,4
5695,1,,1,12,,,1
5694,1,,1,12,,,1
247834,1,1,1,15,,,1
247857,1,,1,12,,,4
2820,2,,50,4,,12,1
11952,1,45,55,,8,,1,,,,20
3559,2,,21,4,3,10,1
2954,2,,33,4,1,7,1
935,3,15,20,2,7,13,2
263306,2,,11,4,2,10,1
6530,1,,20,,8,,,,356,50,20
19169,4,60,70,2,1,17,2
13931,1,35,45,,5,,,,,,20
3451,2,,18,4,,23,1
20644,4,60,63,12,,,1
219999,2,37,1,12,,,1
220000,2,37,1,12,,,1
220001,2,37,1,12,,,1
220002,2,37,1,12,,,1
220007,2,37,1,12,,,1
220003,2,37,1,12,,,1
220004,2,37,1,12,,,1
220005,2,37,1,12,,,1
220006,2,37,1,12,,,1
220008,2,37,1,12,,,1
220009,2,37,1,12,,,1
220010,2,37,1,12,,,1
220011,2,37,1,12,,,1
220012,2,37,1,12,,,1
220013,2,37,1,12,,,1
220014,2,37,1,12,,,1
220015,2,37,1,12,,,1
220016,2,37,1,12,,,1
219962,2,23,1,12,,,1
219966,2,23,1,12,,,1
219967,2,23,1,12,,,1
219968,2,23,1,12,,,1
219973,2,23,1,12,,,1
219969,2,23,1,12,,,1
219970,2,23,1,12,,,1
219971,2,23,1,12,,,1
219972,2,23,1,12,,,1
219974,2,23,1,12,,,1
219975,2,23,1,12,,,1
219976,2,23,1,12,,,1
219977,2,23,1,12,,,1
219978,2,23,1,12,,,1
219979,2,23,1,12,,,1
219980,2,23,1,12,,,1
219981,2,23,1,12,,,1
219982,2,23,1,12,,,1
220035,2,47,1,12,,,1
220036,2,47,1,12,,,1
220037,2,47,1,12,,,1
220038,2,47,1,12,,,1
220043,2,47,1,12,,,1
220039,2,47,1,12,,,1
220040,2,47,1,12,,,1
220041,2,47,1,12,,,1
220042,2,47,1,12,,,1
220044,2,47,1,12,,,1
220045,2,47,1,12,,,1
220046,2,47,1,12,,,1
220047,2,47,1,12,,,1
220048,2,47,1,12,,,1
220049,2,47,1,12,,,1
220050,2,47,1,12,,,1
220051,2,47,1,12,,,1
220052,2,47,1,12,,,1
220017,2,47,1,12,,,1
220018,2,47,1,12,,,1
220019,2,47,1,12,,,1
220020,2,47,1,12,,,1
220025,2,47,1,12,,,1
220021,2,47,1,12,,,1
220022,2,47,1,12,,,1
220023,2,47,1,12,,,1
220024,2,47,1,12,,,1
220026,2,47,1,12,,,1
220027,2,47,1,12,,,1
220028,2,47,1,12,,,1
220029,2,47,1,12,,,1
220030,2,47,1,12,,,1
220031,2,47,1,12,,,1
220032,2,47,1,12,,,1
220033,2,47,1,12,,,1
220034,2,47,1,12,,,1
219399,1,,25,15,,,,,,,20
10649,1,,1,12,,,4
221299,4,1,1,15
3409,1,,1,12,,,4,,,,20
10706,2,,47,4,3,6,1
8197,2,42,47,4,2,8,2
8195,2,41,46,4,1,16,2
8176,2,36,41,4,2,1,2
8193,2,41,46,4,2,7,2
8192,2,37,42,4,2,3,2
8175,2,36,41,4,2,5,2
15929,2,32,37,4,,23,2
4828,2,22,27,4,1,6,2
221481,2,1,50,,8,,1,16,,,,,431705
7285,2,19,24,4,2,10,2
9319,1,,1,,8,,4
4134,2,,46,2,10,17,1
15002,1,,1,12,,,4
2828,1,,1,12,,,4
5017,1,,1,12,,,4,,,,20
10792,1,,1,12,,,4
11270,1,,1,12,,,4
241613,3,1,1,,8,,1
260796,1,1,29,7,1,,,,,,20
6196,,29,34,2,4,21,1
8529,1,35,45,,2,,1,,,,20
20379,1,,1,12,,,4
9752,1,7,12,4,2,9
9754,1,6,11,4,1,16
9755,1,8,13,4,2,10
9751,1,7,12,4,2,8
9750,1,7,12,4,2,6
4954,1,,5,4,2,6,1
4908,1,,5,4,2,9,1
10636,1,,5,4,2,10,1
6059,1,,5,4,2,5,1
7628,1,1,1,12,,,4
15402,2,,14,4,3,10,1
279915,1,1,1,12,,,4
279924,1,1,1,12,,,4
250773,1,,1,12,,,4,,,,10
10440,1,,1,12,,,4
228134,1,,60,5,,,1
16308,1,,1,13,,,4
14646,1,1,1,12,,,4
248005,2,,12,2,5,17,1
18401,4,60,60,12,,,,3
269326,5,1,1,12,,,4,1104
262917,1,1,1,15,,,1,,,,5
3162,1,,1,12,,,4,,,,20
277248,3,40,45,2,15,21,1
207098,1,1,1,15,,,1,8
5174,1,,1,12,,,1
271343,1,20,20,15,,,1
253885,3,10,15,4,1,6,1
253887,3,10,15,4,1,6,1
6124,,1,1,4,1,7
265360,,1,1,4,1,7
247789,1,1,6,2,19,26,2
257282,1,,5,2,10,17,1
6123,,1,1,4,1,20
6139,,1,1,4,1,20
265359,,1,1,4,1,20
271902,1,,1,12,,,4
18227,,,1,15,,,,,,,5
11143,1,,1,12,,,4,,,,20
238449,1,1,1,12,,,4
217346,1,60,60,,8,,,8,,,20
278265,1,1,5,,5,,,,,,20
1831,,23,28,2,10,17
15397,2,,14,2,10,17,1
10589,1,48,48,12,,,4
11870,2,,54,4,,23,1
7681,1,,1,12,,,4,,,,20
20871,3,,61,12,,,,210,,,250
22191,4,60,72,4,3,5,2
227743,1,,1,12,,,4,,,,10
8053,1,,1,12,,,4
226374,1,54,54,,8,,,8,,,20
234444,1,60,60,,8,,,8,,,20
18399,3,,63,4,,11,1
274799,4,60,60,15,5,,3,,,1,,,1295387
216948,1,,1,12,,,1
14679,1,,1,12,,,4
286317,,,1,15,,,,,,,20
208823,1,1,1,,8,,1,16
217721,1,,1,15,,,1
217720,1,,1,15,,,1
213737,1,1,1,12,,,1
250556,3,30,35,4,3,6,1
250546,3,40,45,4,4,8,1
250566,3,35,40,4,3,10,1
250551,3,50,55,4,4,10,1
250576,3,42,47,4,4,3,1
250561,3,47,52,4,4,8,1
250571,3,50,55,4,4,6,1
250581,3,45,50,4,4,9,1
10794,1,,1,12,,,4
11282,1,,1,12,,,4
277980,2,1,44,4,,23,1
275045,3,,45,4,,11,1
213426,1,1,1,,8,,1
219405,1,,25,12,,,1
18240,2,,1,7,11,,1,,,,20
271648,,,1,15
21982,1,,1,12,,,4,,,,25
1968,1,,1,12,,,4
1993,2,31,36,4,,11,2
6458,1,5,15,,8,,,,,,20
8956,1,31,41,,8,,,,,,5
1177,1,,8,,8,,,,,,10
3153,1,,9,4,1,16,1
2786,,24,29,2,3,26
16741,2,,31,4,2,10,1
6358,1,,15,7,11,,,,,,20
274288,1,,1,12,,,4,,,,20
732,1,,9,12,,,,,,,10
2713,1,,1,12,,,4
2165,1,,10,4,1,16,1
1537,1,,1,1,,18,1
2508,1,1,2,2,3,26
1513,,9,14,2,8,17
208222,2,,57,2,1,17,1,1
221497,1,35,1,13,,,1
287992,1,35,1,13,,,4
2173,1,,5,4,2,6,1
4957,1,,5,1,,18,1
6297,,,1,15,,,,,,,10
6301,,,1,15
221498,1,,35,1,,18,1
6455,,,1,15,,,,,,,5
8589,1,40,40,15,,,3,,,1
8590,1,40,40,15,,,3,,,1
277277,1,,1,12,,,4,,,,10
273168,1,,1,12,,,4
22719,1,60,60,15,,,1
281052,1,,1,12,,,4
204905,1,1,1,15,,,1
207731,1,1,1,15,,,1
207974,1,1,1,15,,,1
208139,1,1,1,15,,,1
268998,1,,60,12,,,4
12534,1,,1,12,,,1
271647,,,1,15
281037,1,1,1,12,,,4
228124,2,1,60,,8,,1,16,,,,,402850
7715,1,1,1,12,,,4
281292,3,,21,4,,23,1
7548,2,41,46,4,,2,2
21530,4,60,77,4,3,7,1
20867,3,,61,12,,,,265,,,250
7547,2,41,46,4,,11,2
18406,4,,65,4,,12,1
17966,2,,55,1,,18,1
15141,4,57,62,4,3,5,2
15138,3,55,60,4,1,16,2
18404,4,,65,4,,2,1
8704,2,43,43,12,,,1
8623,2,43,43,12,,,1
8705,2,40,40,12,,,1
3352,1,,25,1,,18,1
20768,1,,50,15
223335,2,,50,12,,,1
4844,1,,1,12,,,1
16623,2,,57,4,,2,1
237024,3,1,1,15,,,1
9643,2,,51,4,6,14,1
15984,2,51,56,4,,23,2
4551,1,,1,12,,,4
6442,1,,1,12,,,4
6261,1,,35,7,11,,,,,,20
19710,3,58,61,12,,,,,,,250
10056,1,,43,4,,4
10052,1,,40,4,,4
20651,1,,20,15,,,1
209800,1,1,1,12,,,4
191268,2,1,1,,8,,1,,,,20
15108,3,,40,4,,23,1,768
210765,1,1,1,12,,,1
12300,1,,1,12,,,4
12805,2,,46,4,,12,1
249394,3,25,30,4,,23,1
15107,3,,40,4,,23,1,768
4838,2,21,26,4,,23,2
6898,3,,25,4,,23,1,768
249395,3,25,30,4,,23,1
19426,4,60,65,4,,2,1
6093,2,,27,2,5,17,1
18207,1,,1,12,,,1,,,,100
15812,2,,56,4,1,3,1
5346,2,,14,2,2,15,1
286012,1,1,1,12,,,4
18597,1,,10,15,,,1
270870,3,1,1,15,4,,1
3733,2,,23,4,3,5,1
7929,2,40,42,4,3,7,2
6741,1,,29,2,8,17,1
5686,1,,1,12,,,4
215468,1,30,1,12,,,1
216610,1,,1,12,,,4
8645,1,,1,12,,,1
5460,1,,1,12,,,4
22136,1,1,1,15,3
20493,1,,1,12,,,4
22294,1,,1,15,3
1815,,12,17,2,4,21
2509,1,4,9,2,3,26
16664,2,49,54,4,3,9,2
4632,2,,20,15,,,,,,,,1
2444,1,45,50,4,6,14
17190,1,42,47,4,6,14
16191,1,,1,12,,,4
7936,2,44,49,4,4,8,2
7935,2,43,48,4,4,5,2
7927,2,40,44,4,4,10,2
7937,2,44,49,4,4,1,2
7926,2,40,44,4,4,7,2
7928,2,40,45,4,4,3,2
274029,1,,1,12,,,4
5507,1,,27,,14
12773,2,50,55,2,,13,1
227686,1,,50,12,,,4
227687,2,,1,12,,,1
9466,1,,1,12,,,4
1309,1,,1,12,,,4
16115,1,,1,12,,,4
13357,1,,1,12,,,1,,,,20
220446,2,,15,,8,,1
223148,2,,25,,8,,1
223149,2,,35,,8,,1
223150,2,,45,,8,,1
223151,2,,55,,8,,1
224836,2,,45,,8,,1
224848,2,,45,,8,,1
224849,2,,45,,8,,1
224850,2,,45,,8,,1
224851,2,,45,,8,,1
228615,2,,60,,8,,1
268359,1,,1,12,,,4
4516,1,,1,12,,,4
20927,4,,1,12,,,1,153
2186,1,,5,4,2,6,1
2691,1,,5,4,3,8,1
11192,1,,5,4,1,10,1
279253,4,60,65,4,2,1,2
19153,1,,1,,8,,1
19154,1,,1,,8,,1
11882,2,,56,4,3,7,1
19155,1,,1,,8,,1
19558,3,58,63,2,2,15,1
19559,3,48,53,2,2,15,1
19560,3,38,43,2,2,15,1
19561,3,28,33,2,2,15,1
20437,3,18,23,2,2,15,1
22673,4,60,65,4,3,7,1
22740,4,60,65,4,2,7,1
22741,4,60,65,4,2,7,1
22676,4,60,65,4,3,7,1
22651,4,60,65,4,4,7,1
22747,4,60,65,4,1,7,1
19562,3,58,63,2,2,15,1
19563,3,48,53,2,2,15,1
19564,3,38,43,2,2,15,1
19565,3,28,33,2,2,15,1
20438,3,18,23,2,2,15,1
15505,1,18,23,4,3,3
224893,2,1,50,,8
11724,1,,1,12,,,4
272186,3,1,43,4,2,9,1
4007,,40,45,4,3,5
4000,,39,44,4,3,6
4001,,41,46,4,3,8
4002,,43,48,4,3,9
4003,,44,49,4,1,16
4004,,42,47,4,3,10
4005,,38,43,4,3,7
4006,,37,42,4,3,3
8751,,39,44,4,3,1
15879,1,,1,12,,,4
263992,1,,1,13,,,1
272018,3,,60,12,,,4
1189,2,15,20,4,,11,2
7333,1,,1,12,,,4
270086,2,,43,4,1,10,1
10793,1,,1,12,,,4
11283,1,,1,12,,,4
5102,1,10,10,12,,,1
4796,2,20,25,4,2,9,2
4822,2,18,23,4,6,14,2
16981,2,,20,4,1,9,1
19119,2,,50,4,2,10,1
15205,2,,20,2,3,26,1
280614,3,,20,15,2,,1,,,,,,1309420
273319,1,1,1,15,4,,1
273321,1,1,1,15,4,,1
273320,1,1,1,15,4,,1
273318,1,1,1,15,4,,1
2806,1,,1,12,,,4
22293,1,,1,15,3
11912,1,,48,15,,,4
279481,1,,30,12,,,4
278462,1,,10,12,,,4
11022,1,,1,12,,,,,,,20
284664,2,,30,15,2,,1,,,,,,1316778
2160,1,22,27,4,1,5
3591,1,22,27,4,1,6
2156,1,22,27,4,1,8
3592,1,22,27,4,1,9
2158,1,22,27,4,1,10
5320,2,,16,4,3,8,1
16748,,,1,15,,,,,,,20
2159,1,22,27,4,1,7
14157,1,19,24,4,1,3
15974,2,21,26,4,,23,2
14158,2,21,26,4,1,5,2
4913,1,,5,4,3,6,1
4910,1,,5,4,3,10,1
10635,1,,5,4,3,7,1
782,1,,1,12,,,4,,,,20
19804,2,,45,15,,,1,,,,20
12255,2,41,46,4,1,7,2
15463,2,,25,4,3,10,1
4140,2,,34,4,1,3,1
2413,1,40,40,15,,,3,,,1
12354,4,60,60,15,5,,3,,,1,,,16082
12885,1,,1,,8,,4
12886,1,,1,,8,,4
12887,1,,1,12,,,4
12888,1,,1,12,,,4
13583,3,,20,15,2,,1,,,,,,17707
180089,1,,20,15,,,1
281166,3,,20,15,2,,1,,,,,,1310331
260211,3,,56,4,2,10,1
6670,2,,27,4,2,5,1
12942,1,,1,12,,,4
19914,3,,55,1,,18,1
4108,2,,40,4,2,7,1
10518,2,,45,4,1,16,2,,202,225
274761,3,50,55,4,,12,1
22287,1,,1,15,3
257808,1,,60,12,,,4,,,,20
257809,1,,60,12,,,4,,,,20
272932,1,,1,12,,,4
281348,1,,1,15,,,1,,141,500
281349,1,,1,15,,,1,,139,500
15585,2,,35,4,1,10,1
5534,1,,1,12,,,4
8496,1,,20,15,2,,,,,,,,10680
8492,1,,20,15,2,,,,,,,,10683
8494,1,,20,15,2,,,,,,,,10682
8495,1,,20,15,2,,,,,,,,10684
8425,,,1,15,,,,,,,20
213127,1,35,10,15,,,1
213632,2,,10,15,,,1,128
213633,2,,10,15,,,1,128
213634,2,,10,15,,,1,128
259461,1,35,1,15,,,1
271972,1,,1,12,,,4,,,,20
3181,,,15,15,,,,,,,5
5186,1,,1,12,,,4
227689,1,,50,12,,,4
5859,1,,1,,8,,,,,,10
6296,,,1,15,,,,,,,10
15850,1,,1,12,,,4
4581,,,1,15,,,,,,,5
11512,1,,1,12,,,1,,,,20
1790,,11,16,4,1,16
1787,,13,18,4,2,6
1788,,14,19,4,2,8
1789,,15,20,4,2,9
1791,,12,17,4,2,10
1794,,15,20,4,2,5
1792,,13,18,4,2,7
1793,,15,20,4,2,3
2237,1,,10,4,2,7,1
281283,2,,11,4,1,7,1
1433,,2,7,4,1,5
3370,,3,8,4,1,6
3373,,4,9,4,1,9
1429,,1,6,4,1,16
1430,,2,7,4,1,10
263422,1,,7,4,1,7,1
1431,,3,8,4,1,7
1427,,5,10,4,1,8
277217,2,40,45,4,1,7,1
277288,2,1,23,2,,21,1
281629,1,1,1,12,,,1
10318,1,,48,9,2,,,,197,200,,,12081
19216,1,,58,9,2,,1,,197,255,,,23664
227896,1,,58,9,2,,1,,197,290,,,23664
19217,1,,64,9,2,,1,,197,290,,,23665
227897,1,,64,9,2,,1,,197,300,,,23665
276961,2,,1,9,1,,1,,165,50,,,1301454
276963,2,,1,9,1,,1,,165,55,,,1301456
276959,2,,1,9,1,,1,,165,50,,,1301452
276960,2,,1,9,1,,1,,165,55,,,1301453
276958,2,,1,9,1,,1,,165,60,,,1301451
276986,2,,1,9,1,,1,,165,175,,,1301536
276987,2,,1,9,1,,1,,165,175,,,1301537
276962,2,,1,9,1,,1,,165,60,,,1301455
7085,2,,38,9,2,,,,197,155,,,8795
7089,1,,35,9,2,,1,,197,140,,,8786
7114,1,,29,9,2,,1,,197,120,,,3854
276973,2,,1,9,2,,1,,197,50,,,1301466
276990,2,,1,9,2,,1,,197,175,,,1301540
276971,2,,1,9,2,,1,,197,50,,,1301464
276991,2,,1,9,2,,1,,197,175,,,1301541
276972,2,,1,9,2,,1,,197,55,,,1301465
276974,2,,1,9,2,,1,,197,60,,,1301468
276975,2,,1,9,2,,1,,197,55,,,1301469
276970,2,,1,9,2,,1,,197,60,,,1301463
276965,2,,1,9,1,,1,,165,50,,,1301458
276988,2,,1,9,1,,1,,165,175,,,1301538
276989,2,,1,9,1,,1,,165,175,,,1301539
276969,2,,1,9,1,,1,,165,55,,,1301462
276964,2,,1,9,1,,1,,165,60,,,1301457
276966,2,,1,9,1,,1,,165,55,,,1301459
276968,2,,1,9,1,,1,,165,60,,,1301461
276967,2,,1,9,1,,1,,165,50,,,1301460
4301,3,,40,9,1,,,,165,175,,,3779
18949,1,,31,9,1,,,,165,130,,,23399
4297,2,,30,9,1,,,,165,125,,,3771
5973,1,,34,9,1,,1,,165,145,,,7149
251739,3,1,1,9,1,,,,165,285,,,1252983
251738,3,1,1,9,1,,,,165,285,,,1252982
251740,3,1,1,9,1,,,,165,285,,,1252984
251755,3,1,1,9,1,,,,165,285,,,1252997
251753,3,1,1,9,1,,,,165,285,,,1252995
251754,3,1,1,9,1,,,,165,285,,,1252996
18414,4,,62,9,2,,,,197,295,,,22866
22309,2,,65,9,2,,,,197,255,,,27660
8390,2,,48,9,1,,,,165,215,,,10562
8387,2,,44,9,1,,,,165,195,,,10531
217260,2,,44,9,1,,,,165,220,,,439105
8389,2,,48,9,1,,,,165,215,,,10560
8386,2,,43,9,1,,,,165,190,,,10520
217262,2,,43,9,1,,,,165,215,,,439108
275588,3,1,1,9,1,,1,,165,295,,,1297128
275586,3,1,1,9,2,,1,,165,285,,,1297126
275587,3,1,1,9,2,,1,,165,290,,,1297127
254044,3,1,45,9,2,,,,197,190,,,1257447
17025,1,,60,9,1,,1,,165,300,,,20855
15759,1,,58,9,1,,,,165,265,,,19085
252939,4,,60,9,1,,,,165,300,,,1254968
15781,3,,62,9,1,,,,165,290,,,19107
15770,3,,60,9,1,,,,165,270,,,19094
254102,3,1,55,9,2,,,,197,235,,,1257476
254028,3,1,40,9,2,,1,,197,165,,,1257439
254114,3,1,55,9,2,,1,,197,235,,,1257482
5775,2,,37,9,2,,,,197,150,,,6695
254008,3,1,35,9,2,,,,197,140,,,1257429
10728,1,,40,9,2,,1,,197,165,,,3873
254088,3,1,52,9,2,,1,,197,215,,,1257469
7289,1,,20,9,1,,,,165,75,,,9070
252761,3,,15,9,1,,,,165,35,,,1255146
20576,1,,20,9,1,,,,165,75,,,24940
19772,1,,65,9,1,,1,,165,300,,,24124
19773,1,,65,9,1,,1,,165,300,,,24125
19766,1,,65,9,2,,1,,197,300,,,24093
19765,1,,65,9,2,,1,,197,300,,,24092
19764,1,,65,9,2,,1,,197,300,,,24091
15751,1,,57,9,1,,,,165,260,,,19077
252938,4,,60,9,1,,,,165,300,,,1254969
15763,3,,59,9,1,,,,165,270,,,19089
6272,1,,14,9,2,,,,197,45,,,7633
6270,1,,12,9,2,,,,197,35,,,7630
6274,1,,20,9,2,,,,197,75,,,7639
252883,2,,58,9,1,,1,,165,265,,,1255024
252886,2,,59,9,1,,,,165,270,,,1255021
252888,2,,60,9,1,,,,165,275,,,1255019
252866,2,,53,9,1,,,,165,240,,,1255041
252890,2,,60,9,1,,,,165,280,,,1255017
252878,2,,56,9,1,,,,165,255,,,1255029
252859,2,,52,9,1,,,,165,235,,,1255048
252881,2,,57,9,1,,,,165,260,,,1255026
273995,4,1,1,9,2,,1,,197,300,,,1292964
4352,2,,35,9,2,,,,197,140,,,3860
217254,2,,35,9,2,,,,197,175,,,439097
14510,3,,62,9,2,,,,197,300,,,18455
228993,3,,62,9,2,,,,197,300,,,463972
254140,2,1,60,9,2,,,,197,300,,,1257495
252771,3,,20,9,1,,,,165,75,,,1255136
252765,3,,17,9,1,,1,,165,60,,,1255142
252786,3,,22,9,1,,1,,165,85,,,1255121
252777,3,,20,9,1,,1,,165,75,,,1255130
252814,3,,30,9,1,,,,165,125,,,1255093
252798,3,,25,9,1,,1,,165,100,,,1255109
252820,3,,30,9,1,,1,,165,125,,,1255087
252792,3,,25,9,1,,,,165,100,,,1255115
252805,3,,27,9,1,,1,,165,110,,,1255102
14627,1,,27,9,2,,1,,197,110,,,3869
14484,2,,55,9,2,,,,197,230,,,18420
14479,2,,54,9,2,,,,197,225,,,18415
14494,2,,58,9,2,,,,197,245,,,18439
14478,2,,54,9,2,,,,197,225,,,18414
227910,4,,62,9,1,,,,165,300,,,461653
275596,3,1,1,9,1,,1,,165,290,,,1297136
275595,3,1,1,9,1,,1,,165,285,,,1297135
275597,3,1,1,9,1,,1,,165,295,,,1297137
22310,1,,55,9,2,,1,,197,230,,,27724
274491,2,,44,9,1,,1,,165,165,,,1294289
252909,2,,51,9,1,,,,165,230,,,1254998
252936,2,,60,9,1,,,,165,280,,,1254971
252927,2,,56,9,1,,,,165,255,,,1254980
252930,2,,56,9,1,,,,165,255,,,1254977
252915,2,,53,9,1,,,,165,240,,,1254992
252934,2,,59,9,1,,,,165,270,,,1254973
252917,2,,55,9,1,,,,165,250,,,1254990
252932,2,,57,9,1,,,,165,260,,,1254975
15737,2,,55,9,1,,,,165,250,,,19063
15729,1,,53,9,1,,1,,165,240,,,19053
15746,2,,56,9,1,,,,165,255,,,19073
15755,2,,58,9,1,,,,165,265,,,19081
18517,4,,62,9,1,,,,165,300,,,22926
19331,1,,70,9,1,,1,,165,300,,,23708
14482,2,,55,9,2,,,,197,230,,,18418
14476,2,,54,9,2,,,,197,225,,,18412
14490,2,,56,9,2,,,,197,235,,,18434
14471,2,,52,9,2,,,,197,215,,,18408
279319,4,,1,9,2,,1,,197,300,,,1306544
14486,3,,55,9,2,,1,,197,235,,,18422
18418,3,,62,9,2,,1,,197,280,,,22870
276937,2,,1,9,1,,1,,165,50,,,1301430
276939,2,,1,9,1,,1,,165,55,,,1301432
276935,2,,1,9,1,,1,,165,50,,,1301428
276936,2,,1,9,1,,1,,165,55,,,1301429
276934,2,,1,9,1,,1,,165,60,,,1301427
276978,2,,1,9,1,,1,,165,175,,,1301528
276979,2,,1,9,1,,1,,165,175,,,1301529
276938,2,,1,9,1,,1,,165,60,,,1301431
276949,2,,1,9,2,,1,,197,50,,,1301442
276982,2,,1,9,2,,1,,197,175,,,1301532
276947,2,,1,9,2,,1,,197,50,,,1301440
276983,2,,1,9,2,,1,,197,175,,,1301533
276948,2,,1,9,2,,1,,197,55,,,1301441
276950,2,,1,9,2,,1,,197,60,,,1301443
276951,2,,1,9,2,,1,,197,55,,,1301444
276946,2,,1,9,2,,1,,197,60,,,1301439
276941,2,,1,9,1,,1,,165,50,,,1301434
276980,2,,1,9,1,,1,,165,175,,,1301530
276981,2,,1,9,1,,1,,165,175,,,1301531
276945,2,,1,9,1,,1,,165,55,,,1301438
276940,2,,1,9,1,,1,,165,60,,,1301433
276942,2,,1,9,1,,1,,165,55,,,1301435
276944,2,,1,9,1,,1,,165,60,,,1301437
276943,2,,1,9,1,,1,,165,50,,,1301436
10316,2,,24,9,2,,,,197,70,,,12047
8384,3,,40,9,1,,,,165,175,,,10490
18252,3,,60,9,1,,1,,165,300,,,22727
21371,3,,60,9,2,,,,197,300,,,26087
19332,1,,70,9,1,,1,,165,300,,,23709
17022,1,,59,9,1,,1,,165,295,,,20853
239150,4,1,1,9,1,,1,,197,290,,,1227724
7087,1,,36,9,2,,1,,197,145,,,8789
7088,1,,41,9,2,,1,,197,170,,,8802
217244,1,,41,9,2,,,,197,205,,,439085
7084,2,,38,9,2,,,,197,155,,,8793
217251,2,,38,9,2,,,,197,190,,,439093
239149,3,1,1,9,2,,1,,197,250,,,1227723
252762,3,,15,9,1,,,,165,35,,,1255145
7360,2,,25,9,1,,,,165,95,,,3765
4296,2,,28,9,1,,,,165,115,,,3769
2409,2,,20,9,1,,,,165,75,,,2169
6401,1,,31,9,2,,1,,197,120,,,3870
252892,4,,60,9,1,,,,165,300,,,1255015
19328,1,,58,9,1,,1,,165,265,,,23705
252773,3,,20,9,1,,,,165,75,,,1255134
252767,3,,17,9,1,,1,,165,60,,,1255140
252788,3,,22,9,1,,1,,165,85,,,1255119
252779,3,,20,9,1,,1,,165,75,,,1255128
252816,3,,30,9,1,,,,165,125,,,1255091
252800,3,,25,9,1,,1,,165,100,,,1255107
252822,3,,30,9,1,,1,,165,125,,,1255085
252794,3,,25,9,1,,,,165,100,,,1255113
252807,3,,27,9,1,,1,,165,110,,,1255100
274011,4,1,1,9,2,,1,,197,300,,,1292980
274009,4,1,1,9,2,,1,,197,300,,,1292978
274008,4,1,1,9,2,,1,,197,300,,,1292977
274010,4,1,1,9,2,,1,,197,300,,,1292979
6476,2,,23,9,1,,,,165,90,,,7955
6474,1,,18,9,1,,,,165,65,,,7953
6475,1,,21,9,1,,,,165,80,,,7954
228119,3,,58,9,1,,,,165,290,,,461722
228120,3,,60,9,1,,,,165,300,,,461724
15758,1,,58,9,1,,,,165,265,,,19084
15772,3,,60,9,1,,,,165,290,,,19097
251743,3,1,1,9,1,,,,165,285,,,1252987
251741,3,1,1,9,1,,,,165,285,,,1252985
251742,3,1,1,9,1,,,,165,285,,,1252986
251758,3,1,1,9,1,,,,165,285,,,1253000
251756,3,1,1,9,1,,,,165,285,,,1252998
251757,3,1,1,9,1,,,,165,285,,,1252999
7452,3,,40,9,1,,,,165,175,,,9207
7449,2,,33,9,1,,,,165,140,,,9195
7362,1,,27,9,1,,1,,165,110,,,9147
254000,2,1,35,9,2,,,,197,140,,,1257425
7086,2,,39,9,2,,,,197,160,,,8797
217249,2,,39,9,2,,,,197,195,,,439091
254020,2,1,40,9,2,,,,197,165,,,1257435
254018,2,1,39,9,2,,,,197,160,,,1257434
254016,2,1,37,9,2,,,,197,150,,,1257433
254034,2,1,41,9,2,,,,197,170,,,1257442
254014,2,1,36,9,2,,,,197,145,,,1257432
254094,2,1,54,9,2,,,,197,225,,,1257472
254078,2,1,52,9,2,,,,197,215,,,1257464
254138,2,1,61,9,2,,,,197,260,,,1257494
254132,2,1,60,9,2,,,,197,255,,,1257491
254076,2,1,52,9,2,,,,197,215,,,1257463
254126,2,1,58,9,2,,,,197,245,,,1257488
254120,2,1,57,9,2,,,,197,240,,,1257485
254122,2,1,59,9,2,,,,197,250,,,1257486
279303,4,,1,9,1,,1,,165,300,,,1306528
279301,4,,1,9,1,,1,,165,300,,,1306526
228477,4,,62,9,2,,,,197,300,,,462282
22307,1,,45,9,2,,,,197,190,,,27658
22308,1,,55,9,2,,,,197,230,,,27659
14630,1,,33,9,2,,1,,197,130,,,3857
217258,1,,33,9,2,,,,197,165,,,439102
279304,4,,1,9,1,,1,,165,300,,,1306529
215367,3,,40,9,1,,1,,165,200,,,435819
279318,4,,1,9,2,,1,,197,300,,,1306543
279320,4,,1,9,2,,1,,197,300,,,1306545
14492,2,,57,9,2,,,,197,240,,,18437
18415,3,,62,9,2,,1,,197,280,,,22867
14496,2,,58,9,2,,,,197,245,,,18442
14483,1,,55,9,2,,1,,197,230,,,18419
14506,2,,61,9,2,,,,197,260,,,18451
14508,2,,62,9,2,,,,197,265,,,18453
21722,2,,50,9,2,,1,,197,205,,,26403
21723,2,,50,9,2,,1,,197,205,,,26407
254042,3,1,45,9,2,,,,197,190,,,1257446
254100,3,1,55,9,2,,,,197,235,,,1257475
254026,3,1,40,9,2,,1,,197,165,,,1257438
254112,3,1,55,9,2,,1,,197,235,,,1257481
254006,3,1,35,9,2,,,,197,140,,,1257428
254086,3,1,52,9,2,,1,,197,215,,,1257468
253980,3,1,30,9,2,,,,197,125,,,1257415
253906,3,1,20,9,2,,,,197,75,,,1257378
253942,3,1,25,9,2,,,,197,100,,,1257396
253984,3,1,30,9,2,,,,197,125,,,1257417
253910,3,1,20,9,2,,,,197,75,,,1257380
253946,3,1,25,9,2,,,,197,100,,,1257398
253976,3,1,30,9,2,,,,197,125,,,1257413
253902,3,1,20,9,2,,,,197,75,,,1257376
253938,3,1,25,9,2,,,,197,100,,,1257394
253982,3,1,30,9,2,,,,197,125,,,1257416
253908,3,1,20,9,2,,,,197,75,,,1257379
253944,3,1,25,9,2,,,,197,100,,,1257397
253986,3,1,30,9,2,,,,197,125,,,1257418
253912,3,1,20,9,2,,,,197,75,,,1257381
253948,3,1,25,9,2,,,,197,100,,,1257399
253978,3,1,30,9,2,,,,197,125,,,1257414
253904,3,1,20,9,2,,,,197,75,,,1257377
253940,3,1,25,9,2,,,,197,100,,,1257395
2406,2,,15,9,1,,,,165,65,,,2158
2408,2,,15,9,1,,,,165,50,,,2164
5972,2,,21,9,1,,,,165,80,,,7133
253894,3,1,17,9,2,,1,,197,60,,,1257372
253954,3,1,25,9,2,,1,,197,100,,,1257402
253918,3,1,20,9,2,,1,,197,75,,,1257384
253966,3,1,27,9,2,,1,,197,110,,,1257408
253992,3,1,30,9,2,,1,,197,125,,,1257421
253930,3,1,22,9,2,,1,,197,85,,,1257390
17018,1,,62,9,2,,1,,197,300,,,20849
19220,1,,70,9,2,,1,,197,300,,,23667
17017,1,,61,9,2,,1,,197,300,,,20848
19219,1,,66,9,2,,1,,197,300,,,23666
18265,3,,64,9,2,,,,197,300,,,22759
252812,2,,30,9,1,,,,165,135,,,1255095
252784,2,,15,9,1,,,,165,80,,,1255123
252942,2,,50,9,1,,,,165,235,,,1254965
252834,2,,40,9,1,,1,,165,185,,,1255073
15740,1,,55,9,1,,1,,165,250,,,19066
15761,2,,59,9,1,,,,165,270,,,19087
15747,2,,57,9,1,,,,165,260,,,19074
15779,2,,62,9,1,,,,165,290,,,19104
14474,2,,53,9,2,,,,197,215,,,18411
14489,2,,56,9,2,,,,197,235,,,18424
14467,2,,51,9,2,,,,197,210,,,18404
14466,2,,51,9,2,,,,197,210,,,18403
254040,3,1,45,9,2,,,,197,190,,,1257445
254098,3,1,55,9,2,,,,197,235,,,1257474
254024,3,1,40,9,2,,1,,197,165,,,1257437
254110,3,1,55,9,2,,1,,197,235,,,1257480
254004,3,1,35,9,2,,,,197,140,,,1257427
254084,3,1,52,9,2,,1,,197,215,,,1257467
22683,1,,70,9,2,,1,,197,300,,,28210
14635,1,,37,9,1,,,,165,160,,,3778
14473,2,,53,9,2,,,,197,220,,,18410
254130,2,1,60,9,2,,,,197,255,,,1257490
254074,2,1,52,9,2,,,,197,215,,,1257462
14477,2,,54,9,2,,,,197,225,,,18413
254136,2,1,61,9,2,,,,197,260,,,1257493
254128,2,1,59,9,2,,,,197,250,,,1257489
14495,2,,58,9,2,,,,197,245,,,18441
14480,2,,55,9,2,,,,197,225,,,18416
254038,3,1,45,9,2,,,,197,190,,,1257444
254096,3,1,55,9,2,,,,197,235,,,1257473
254022,3,1,40,9,2,,,,197,165,,,1257436
254108,3,1,55,9,2,,1,,197,235,,,1257479
254002,3,1,35,9,2,,,,197,140,,,1257426
254082,3,1,52,9,2,,1,,197,215,,,1257466
228319,3,,62,9,1,,1,,165,300,,,461754
18514,3,,62,9,1,,1,,165,290,,,22921
273989,4,1,1,9,2,,1,,197,300,,,1292958
14511,4,,62,9,2,,,,197,295,,,18454
17722,2,,38,9,1,,,,165,165,,,21943
215152,4,,40,9,1,,1,,165,225,,,435904
215422,4,,40,9,1,,1,,165,225,,,435949
215423,4,,40,9,1,,1,,165,225,,,435951
215149,4,,40,9,1,,1,,197,225,,,435610
254046,3,1,45,9,2,,,,197,190,,,1257448
254104,3,1,55,9,2,,,,197,235,,,1257477
254030,3,1,40,9,2,,1,,197,165,,,1257440
19329,1,,64,9,1,,1,,165,295,,,23706
227895,1,,64,9,1,,1,,165,300,,,23706
254116,3,1,55,9,2,,1,,197,235,,,1257483
254010,3,1,35,9,2,,,,197,140,,,1257430
254090,3,1,52,9,2,,1,,197,215,,,1257470
2601,2,,21,9,2,,,,197,80,,,2403
6275,1,,23,9,2,,,,197,90,,,7643
15726,1,,52,9,1,,,,165,235,,,19050
15733,3,,54,9,1,,,,165,245,,,19060
17724,1,,38,9,2,,,,197,155,,,21945
7613,1,,31,9,1,,1,,165,130,,,3772
7090,2,,33,9,2,,,,197,130,,,8784
5774,2,,35,9,2,,,,197,140,,,6693
7450,2,,35,9,1,,,,165,150,,,9197
7451,2,,38,9,1,,1,,165,165,,,9202
34261,2,,1,9,2,,1,,197,250,,,44950
4292,2,,19,9,2,,,,197,75,,,3758
273999,4,1,1,9,1,,1,,165,300,,,1292968
273997,4,1,1,9,1,,1,,165,300,,,1292966
273996,4,1,1,9,1,,1,,165,300,,,1292965
273998,4,1,1,9,1,,1,,165,300,,,1292967
273963,4,1,1,9,1,,1,,165,300,,,1292932
273965,4,1,1,9,1,,1,,165,300,,,1292934
273953,4,1,1,9,1,,1,,165,300,,,1292921
273961,4,1,1,9,1,,1,,165,300,,,1292930
273956,4,1,1,9,1,,1,,165,300,,,1292925
273964,4,1,1,9,1,,1,,165,300,,,1292933
273960,4,1,1,9,1,,1,,165,300,,,1292929
273958,4,1,1,9,1,,1,,165,300,,,1292927
273957,4,1,1,9,1,,1,,165,300,,,1292926
273962,4,1,1,9,1,,1,,165,300,,,1292931
273959,4,1,1,9,1,,1,,165,300,,,1292928
273954,4,1,1,9,1,,1,,165,300,,,1292923
273966,4,1,1,9,1,,1,,165,300,,,1292935
273955,4,1,1,9,1,,1,,165,300,,,1292924
273967,4,1,1,9,1,,1,,165,300,,,1292936
273952,4,1,1,9,1,,1,,165,300,,,1292920
4299,2,,35,9,1,,,,165,150,,,3773
4298,3,,34,9,1,,,,165,145,,,3775
217266,3,,34,9,1,,,,165,170,,,439112
5974,2,,37,9,1,,,,165,160,,,7153
4300,2,,39,9,1,,,,165,170,,,3777
217264,2,,39,9,1,,,,165,195,,,439110
273993,4,1,1,9,2,,1,,197,300,,,1292962
7092,2,,29,9,2,,,,197,120,,,8780
227902,1,,58,9,1,,,,165,290,,,461655
227903,3,,62,9,1,,,,165,300,,,461657
227904,3,,60,9,1,,,,165,300,,,461659
7364,2,,29,9,1,,,,165,120,,,9149
18731,1,,30,9,1,,,,165,125,,,23190
15743,2,,56,9,1,,,,165,255,,,19070
252928,2,,56,9,1,,,,165,255,,,1254979
15724,1,,51,9,1,,1,,165,255,,,19048
15738,2,,55,9,1,,,,165,250,,,19064
15762,1,,59,9,1,,1,,165,270,,,19088
15748,2,,57,9,1,,,,165,260,,,19075
15774,2,,61,9,1,,,,165,280,,,19100
15727,2,,53,9,1,,,,165,240,,,19051
19202,1,,58,9,1,,1,,165,265,,,23628
19204,1,,64,9,1,,1,,165,295,,,23629
4346,2,,20,9,2,,,,197,80,,,3844
12716,3,,61,9,1,,,,165,290,,,16728
7361,2,,26,9,1,,,,165,110,,,9146
18518,4,,62,9,1,,,,165,300,,,22927
4294,2,,24,9,1,,,,165,95,,,3767
252804,2,,27,9,1,,,,165,110,,,1255103
4293,2,,20,9,1,,,,165,75,,,3762
275591,3,1,1,9,1,,1,,165,295,,,1297131
275589,3,1,1,9,1,,1,,165,285,,,1297129
275590,3,1,1,9,1,,1,,165,290,,,1297130
227898,1,,57,9,1,,,,165,285,,,461673
227899,3,,59,9,1,,,,165,295,,,461645
215368,3,,40,9,1,,1,,197,200,,,435827
4355,1,,40,9,2,,,,197,165,,,3862
228317,3,,62,9,2,,,,197,300,,,461750
228318,3,,58,9,2,,,,197,290,,,461752
228303,1,,61,9,2,,,,197,300,,,461708
228316,3,,60,9,2,,,,197,300,,,461747
18416,3,,62,9,2,,1,,197,280,,,22868
215369,2,,30,9,2,,,,197,150,,,435841
215370,2,,30,9,2,,,,197,150,,,435848
12728,4,,63,9,1,,,,165,295,,,16746
15760,3,,58,9,1,,,,165,265,,,19086
252895,4,,60,9,1,,,,165,300,,,1255012
15735,1,,54,9,1,,,,165,245,,,19062
5083,2,,11,9,1,,,,165,35,,,5244
19330,1,,66,9,1,,1,,165,300,,,23707
10314,1,,46,9,2,,,,197,190,,,12075
228121,2,,60,9,2,,,,197,300,,,461727
273992,4,1,1,9,2,,1,,197,300,,,1292961
277716,2,1,5,9,1,,1,,165,30,,,1302604
253665,2,1,5,9,2,,,,197,5,,,1257013
15771,3,,60,9,1,,,,165,290,,,19095
252891,4,,60,9,1,,,,165,300,,,1255016
228309,1,,52,9,1,,,,165,260,,,461720
228251,3,,54,9,1,,,,165,270,,,461677
227900,3,,54,9,1,,,,165,270,,,461649
15752,3,,57,9,1,,,,165,260,,,19078
15734,1,,54,9,1,,,,165,245,,,19061
254036,2,1,40,9,2,,1,,197,190,,,1257443
279316,4,,1,9,2,,1,,197,300,,,1306541
273975,4,1,1,9,2,,1,,197,300,,,1292944
273973,4,1,1,9,2,,1,,197,300,,,1292942
273974,4,1,1,9,2,,1,,197,300,,,1292943
273972,4,1,1,9,2,,1,,197,300,,,1292941
273990,4,1,1,9,2,,1,,197,300,,,1292959
19218,3,,64,9,2,,1,,197,290,,,23663
228276,4,,62,9,1,,,,165,300,,,461690
227906,2,,57,9,1,,,,165,285,,,461661
227908,2,,54,9,1,,,,165,270,,,461665
227907,2,,61,9,1,,,,165,300,,,461663
252832,3,,35,9,1,,,,165,150,,,1255075
252864,3,,52,9,1,,1,,165,235,,,1255043
252857,3,,50,9,1,,1,,165,225,,,1255050
252871,3,,55,9,1,,,,165,250,,,1255036
252842,3,,40,9,1,,1,,165,175,,,1255065
252847,3,,45,9,1,,,,165,200,,,1255060
252852,3,,47,9,1,,1,,165,210,,,1255055
252876,3,,55,9,1,,1,,165,250,,,1255031
252925,3,,55,9,1,,1,,165,250,,,1254982
252899,3,,45,9,1,,,,165,200,,,1255008
252907,3,,50,9,1,,1,,165,225,,,1255000
252921,3,,55,9,1,,,,165,250,,,1254986
252913,3,,52,9,1,,1,,165,235,,,1254994
252903,3,,47,9,1,,1,,165,210,,,1255004
19326,1,,58,9,1,,1,,165,265,,,23703
19333,1,,70,9,1,,1,,165,300,,,23710
17023,1,,60,9,1,,1,,165,300,,,20854
18515,3,,62,9,1,,1,,165,290,,,22922
14526,1,,55,9,2,,1,,197,230,,,18560
14499,2,,60,9,2,,,,197,255,,,18445
14509,3,,62,9,2,,,,197,280,,,18452
18417,3,,62,9,2,,1,,197,280,,,22869
14497,3,,58,9,2,,,,197,245,,,18440
254134,2,1,60,9,2,,1,,197,255,,,1257492
18487,1,,61,9,2,,,,197,275,,,22902
14507,3,,61,9,2,,,,197,275,,,18448
14501,3,,60,9,2,,,,197,270,,,18447
252764,3,,15,9,1,,,,165,35,,,1255143
6710,2,,18,9,1,,,,165,65,,,8322
279306,4,,1,9,1,,1,,165,300,,,1306531
5786,1,,18,9,1,,1,,165,65,,,6702
5789,2,,38,9,1,,1,,165,165,,,6705
5787,1,,19,9,1,,1,,165,70,,,6703
252763,3,,15,9,1,,,,165,35,,,1255144
252811,2,,30,9,1,,,,165,135,,,1255096
252783,2,,15,9,1,,,,165,80,,,1255124
252941,2,,50,9,1,,1,,165,235,,,1254966
252833,2,,1,9,1,,1,,165,185,,,1255074
254066,3,1,50,9,2,,1,,197,205,,,1257458
254054,3,1,47,9,2,,1,,197,195,,,1257452
254064,3,1,50,9,2,,1,,197,205,,,1257457
254052,3,1,47,9,2,,1,,197,195,,,1257451
254062,3,1,50,9,2,,1,,197,205,,,1257456
254050,3,1,47,9,2,,1,,197,195,,,1257450
254072,3,1,50,9,2,,1,,197,205,,,1257461
254060,3,1,47,9,2,,1,,197,195,,,1257455
254068,3,1,50,9,2,,1,,197,205,,,1257459
254056,3,1,47,9,2,,1,,197,195,,,1257453
254070,3,1,50,9,2,,1,,197,205,,,1257460
254058,3,1,47,9,2,,1,,197,195,,,1257454
8388,2,,46,9,1,,,,165,205,,,10550
8409,2,,42,9,1,,1,,165,185,,,10516
253886,3,1,15,9,2,,,,197,50,,,1257368
253888,3,1,15,9,2,,,,197,50,,,1257369
10311,1,,44,9,2,,,,197,185,,,12064
279302,4,,1,9,1,,1,,165,300,,,1306527
273988,4,1,1,9,2,,1,,197,300,,,1292957
273994,4,1,1,9,2,,1,,197,300,,,1292963
253898,3,1,17,9,2,,1,,197,60,,,1257374
253958,3,1,25,9,2,,1,,197,100,,,1257404
253922,3,1,20,9,2,,1,,197,75,,,1257386
253970,3,1,27,9,2,,1,,197,110,,,1257410
253996,3,1,30,9,2,,1,,197,125,,,1257423
253934,3,1,22,9,2,,1,,197,85,,,1257392
211247,2,,30,9,2,,1,,197,125,,,428424
4348,2,,25,9,2,,,,197,100,,,3868
4349,2,,25,9,2,,,,197,100,,,3851
7363,2,,28,9,1,,,,165,115,,,9148
10317,1,,47,9,2,,,,197,195,,,12080
19771,1,,65,9,1,,1,,165,300,,,24123
19770,1,,65,9,1,,1,,165,300,,,24122
19769,1,,65,9,1,,1,,165,300,,,24121
253890,3,1,17,9,2,,1,,197,60,,,1257370
253950,3,1,25,9,2,,1,,197,100,,,1257400
253914,3,1,20,9,2,,1,,197,75,,,1257382
253962,3,1,27,9,2,,1,,197,110,,,1257406
253988,3,1,30,9,2,,1,,197,125,,,1257419
253926,3,1,22,9,2,,1,,197,85,,,1257388
252940,4,,60,9,1,,,,165,300,,,1254967
252826,3,,35,9,1,,,,165,150,,,1255081
252860,3,,52,9,1,,1,,165,235,,,1255047
252853,3,,50,9,1,,1,,165,225,,,1255054
252867,3,,55,9,1,,,,165,250,,,1255040
252836,3,,40,9,1,,1,,165,175,,,1255071
252843,3,,45,9,1,,,,165,200,,,1255064
252848,3,,47,9,1,,1,,165,210,,,1255059
252872,3,,55,9,1,,1,,165,250,,,1255035
215424,4,,40,9,1,,1,,165,225,,,435953
254048,3,1,45,9,2,,,,197,190,,,1257449
254106,3,1,55,9,2,,,,197,235,,,1257478
254032,3,1,40,9,2,,1,,197,165,,,1257441
254118,3,1,55,9,2,,1,,197,235,,,1257484
254012,3,1,35,9,2,,,,197,140,,,1257431
254092,3,1,52,9,2,,1,,197,215,,,1257471
13288,2,,33,9,1,,,,165,140,,,4097
13287,2,,33,9,1,,,,165,140,,,4096
15730,3,,61,9,1,,1,,165,290,,,19054
252937,4,,60,9,1,,,,165,300,,,1254970
5771,1,,14,9,2,,,,197,50,,,6686
2598,2,,10,9,2,,,,197,25,,,2389
6271,2,,12,9,2,,,,197,35,,,7629
10312,2,,45,9,2,,,,197,190,,,12066
10320,2,,48,9,2,,,,197,200,,,12084
10302,2,,43,9,2,,,,197,180,,,12060
10315,2,,47,9,2,,,,197,195,,,12078
10300,2,,43,9,2,,,,197,180,,,12056
7290,1,,24,9,1,,,,165,95,,,9072
34319,2,,1,9,2,,1,,197,250,,,44958
5772,1,,23,9,2,,,,197,90,,,6688
4345,2,,19,9,2,,,,197,75,,,3847
4347,2,,24,9,2,,,,197,95,,,3849
4354,3,,37,9,2,,,,197,150,,,3872
279317,4,,1,9,2,,1,,197,300,,,1306542
14513,4,,62,9,2,,,,197,295,,,18457
14514,4,,62,9,2,,,,197,295,,,18458
14493,3,,57,9,2,,1,,197,245,,,18436
5773,2,,30,9,2,,,,197,125,,,6692
279315,4,,1,9,2,,1,,197,300,,,1306540
7288,2,,11,9,1,,,,165,30,,,9064
14468,1,,52,9,2,,,,197,215,,,18405
14488,1,,56,9,2,,1,,197,235,,,18423
14472,1,,53,9,2,,1,,197,220,,,18409
254124,2,1,57,9,2,,1,,197,250,,,1257487
14481,1,,55,9,2,,1,,197,230,,,18417
14498,2,,59,9,2,,,,197,250,,,18444
14491,2,,57,9,2,,,,197,240,,,18438
254080,2,1,50,9,2,,1,,197,215,,,1257465
14469,1,,52,9,2,,1,,197,215,,,18406
14504,2,,61,9,2,,,,197,260,,,18449
14470,2,,52,9,2,,,,197,215,,,18407
20548,3,,62,9,2,,,,197,285,,,24902
20547,3,,62,9,2,,,,197,285,,,24903
20546,3,,62,9,2,,,,197,285,,,24901
15776,2,,61,9,1,,,,165,285,,,19102
15745,2,,56,9,1,,,,165,255,,,19072
15739,2,,55,9,1,,,,165,250,,,19065
15731,2,,54,9,1,,,,165,245,,,19055
15756,1,,58,9,1,,1,,165,265,,,19082
15765,2,,60,9,1,,,,165,275,,,19091
15777,2,,62,9,1,,,,165,285,,,19103
22312,1,,65,9,2,,1,,197,255,,,27725
275593,3,1,1,9,1,,1,,165,290,,,1297133
275592,3,1,1,9,1,,1,,165,285,,,1297132
275594,3,1,1,9,1,,1,,165,295,,,1297134
238928,2,1,1,9,1,,1,,165,275,,,1226690
238301,3,1,1,9,2,,,,197,250,,,1224610
238298,3,1,1,9,2,,,,197,280,,,1224607
238304,3,1,1,9,2,,,,197,270,,,1224613
238299,3,1,1,9,2,,,,197,280,,,1224608
238302,3,1,1,9,2,,,,197,260,,,1224611
238305,3,1,1,9,2,,,,197,260,,,1224614
238303,3,1,1,9,2,,,,197,250,,,1224612
238300,3,1,1,9,2,,,,197,280,,,1224609
238321,3,1,1,9,1,,,,165,260,,,1224630
238316,3,1,1,9,1,,,,165,280,,,1224625
238319,3,1,1,9,1,,,,165,250,,,1224628
238314,3,1,1,9,1,,,,165,280,,,1224623
238318,3,1,1,9,1,,,,165,260,,,1224627
238320,3,1,1,9,1,,,,165,270,,,1224629
238315,3,1,1,9,1,,,,165,280,,,1224624
238317,3,1,1,9,1,,,,165,250,,,1224626
238306,3,1,1,9,1,,,,165,280,,,1224615
238311,3,1,1,9,1,,,,165,250,,,1224620
238309,3,1,1,9,1,,,,165,250,,,1224618
238310,3,1,1,9,1,,,,165,260,,,1224619
238313,3,1,1,9,1,,,,165,260,,,1224622
238307,3,1,1,9,1,,,,165,280,,,1224616
238312,3,1,1,9,1,,,,165,270,,,1224621
238308,3,1,1,9,1,,,,165,280,,,1224617
238927,2,1,1,9,1,,1,,165,275,,,1226689
253896,3,1,17,9,2,,1,,197,60,,,1257373
253956,3,1,25,9,2,,1,,197,100,,,1257403
253920,3,1,20,9,2,,1,,197,75,,,1257385
253968,3,1,27,9,2,,1,,197,110,,,1257409
4351,2,,34,9,2,,,,197,135,,,3858
253994,3,1,30,9,2,,1,,197,125,,,1257422
253932,3,1,22,9,2,,1,,197,85,,,1257391
10463,2,,49,9,2,,,,197,200,,,12086
18239,1,,40,9,1,,,,165,175,,,22711
18519,4,,62,9,1,,,,165,300,,,22928
253900,3,1,17,9,2,,1,,197,60,,,1257375
253960,3,1,25,9,2,,1,,197,100,,,1257405
253924,3,1,20,9,2,,1,,197,75,,,1257387
253972,3,1,27,9,2,,1,,197,110,,,1257411
253998,3,1,30,9,2,,1,,197,125,,,1257424
253936,3,1,22,9,2,,1,,197,85,,,1257393
253974,2,1,25,9,2,,1,,197,125,,,1257412
253892,3,1,17,9,2,,1,,197,60,,,1257371
253952,3,1,25,9,2,,1,,197,100,,,1257401
253916,3,1,20,9,2,,1,,197,75,,,1257383
253964,3,1,27,9,2,,1,,197,110,,,1257407
253990,3,1,30,9,2,,1,,197,125,,,1257420
253928,3,1,22,9,2,,1,,197,85,,,1257389
252830,3,,35,9,1,,,,165,150,,,1255077
252840,3,,40,9,1,,1,,165,175,,,1255067
252924,3,,55,9,1,,1,,165,250,,,1254983
252898,3,,45,9,1,,,,165,200,,,1255009
252906,3,,50,9,1,,1,,165,225,,,1255001
252920,3,,55,9,1,,,,165,250,,,1254987
252912,3,,52,9,1,,1,,165,235,,,1254995
252902,3,,47,9,1,,1,,165,210,,,1255005
252827,3,,35,9,1,,,,165,150,,,1255080
252861,3,,52,9,1,,1,,165,235,,,1255046
252854,3,,50,9,1,,1,,165,225,,,1255053
252868,3,,55,9,1,,,,165,250,,,1255039
252837,3,,40,9,1,,1,,165,175,,,1255070
252844,3,,45,9,1,,,,165,200,,,1255063
252849,3,,47,9,1,,1,,165,210,,,1255058
252873,3,,55,9,1,,1,,165,250,,,1255034
252831,3,,35,9,1,,,,165,150,,,1255076
252863,3,,52,9,1,,1,,165,235,,,1255044
252856,3,,50,9,1,,1,,165,225,,,1255051
252870,3,,55,9,1,,,,165,250,,,1255037
252841,3,,40,9,1,,1,,165,175,,,1255066
252846,3,,45,9,1,,,,165,200,,,1255061
252851,3,,47,9,1,,1,,165,210,,,1255056
252875,3,,55,9,1,,1,,165,250,,,1255032
252923,3,,55,9,1,,1,,165,250,,,1254984
252897,3,,45,9,1,,,,165,200,,,1255010
252905,3,,50,9,1,,1,,165,225,,,1255002
252919,3,,55,9,1,,,,165,250,,,1254988
252911,3,,52,9,1,,1,,165,235,,,1254996
252901,3,,47,9,1,,1,,165,210,,,1255006
251737,3,1,1,9,2,,,,197,285,,,1252981
251736,3,1,1,9,2,,,,197,285,,,1252980
251735,3,1,1,9,2,,,,197,285,,,1252979
251752,3,1,1,9,2,,,,197,285,,,1252993
251751,3,1,1,9,2,,,,197,285,,,1252992
251750,3,1,1,9,2,,,,197,285,,,1252991
21358,1,,52,9,2,,,,197,215,,,26085
4353,2,,36,9,2,,,,197,145,,,3863
4350,2,,28,9,2,,,,197,115,,,3856
276545,4,1,1,9,1,,1,,165,300,,,1299917
274006,4,1,1,9,1,,1,,165,300,,,1292975
274005,4,1,1,9,1,,1,,165,300,,,1292974
276543,4,1,1,9,1,,1,,165,300,,,1299915
274007,4,1,1,9,1,,1,,165,300,,,1292976
274001,4,1,1,9,1,,1,,165,300,,,1292970
276542,4,1,1,9,1,,1,,165,300,,,1299914
274000,4,1,1,9,1,,1,,165,300,,,1292969
276544,4,1,1,9,1,,1,,165,300,,,1299916
274004,4,1,1,9,1,,1,,165,300,,,1292973
274002,4,1,1,9,1,,1,,165,300,,,1292971
274003,4,1,1,9,1,,1,,165,300,,,1292972
252828,3,,35,9,1,,,,165,150,,,1255079
252838,3,,40,9,1,,1,,165,175,,,1255069
252922,3,,55,9,1,,1,,165,250,,,1254985
252896,3,,45,9,1,,,,165,200,,,1255011
252904,3,,50,9,1,,1,,165,225,,,1255003
252918,3,,55,9,1,,,,165,250,,,1254989
252910,3,,52,9,1,,1,,165,235,,,1254997
252900,3,,47,9,1,,1,,165,210,,,1255007
4356,2,,40,9,2,,,,197,165,,,3864
12703,3,,59,9,1,,,,165,270,,,16661
254686,2,1,50,9,2,,,,197,205,,,12090
254682,2,1,1,9,2,,1,,197,185,,,12063
254684,2,1,48,9,2,,,,197,200,,,12083
254681,2,1,44,9,2,,,,197,185,,,12062
254685,2,1,49,9,2,,,,197,200,,,12087
254683,2,1,45,9,2,,,,197,190,,,12068
252775,3,,20,9,1,,,,165,75,,,1255132
252769,3,,17,9,1,,1,,165,60,,,1255138
252790,3,,22,9,1,,1,,165,85,,,1255117
252781,3,,20,9,1,,1,,165,75,,,1255126
252818,3,,30,9,1,,,,165,125,,,1255089
252802,3,,25,9,1,,1,,165,100,,,1255105
252824,3,,30,9,1,,1,,165,125,,,1255083
252796,3,,25,9,1,,,,165,100,,,1255111
252809,3,,27,9,1,,1,,165,110,,,1255098
15753,3,,57,9,1,,,,165,260,,,19079
21548,3,,62,9,1,,,,165,290,,,26279
15741,1,,55,9,1,,,,165,250,,,19067
15764,3,,59,9,1,,,,165,270,,,19090
6390,2,,24,9,2,,,,197,95,,,7892
6391,2,,24,9,2,,,,197,95,,,7893
252929,2,,56,9,1,,,,165,255,,,1254978
252908,2,,51,9,1,,,,165,230,,,1254999
252916,2,,55,9,1,,,,165,250,,,1254991
252931,2,,57,9,1,,,,165,260,,,1254976
252914,2,,53,9,1,,,,165,240,,,1254993
252935,2,,60,9,1,,,,165,280,,,1254972
252926,2,,56,9,1,,,,165,255,,,1254981
252933,2,,59,9,1,,1,,165,270,,,1254974
275584,3,1,1,9,2,,1,,197,290,,,1297124
275585,3,1,1,9,2,,1,,197,295,,,1297125
275583,3,1,1,9,2,,1,,197,285,,,1297123
7453,2,,40,9,1,,,,165,175,,,9208
18516,3,,62,9,1,,1,,165,290,,,22923
228301,3,,62,9,1,,1,,165,300,,,461706
22773,1,,70,9,2,,1,,197,300,,,28481
22772,1,,70,9,2,,1,,197,300,,,28482
22774,1,,70,9,2,,1,,197,300,,,28480
5788,2,,34,9,1,,1,,165,145,,,6704
19327,1,,64,9,1,,1,,165,295,,,23704
252893,4,,60,9,1,,,,165,300,,,1255014
252877,2,,56,9,1,,1,,165,255,,,1255030
252858,2,,52,9,1,,,,165,235,,,1255049
252865,2,,53,9,1,,,,165,240,,,1255042
252885,2,,59,9,1,,,,165,270,,,1255022
252882,2,,58,9,1,,,,165,265,,,1255025
252887,2,,60,9,1,,,,165,275,,,1255020
252880,2,,57,9,1,,,,165,260,,,1255027
252889,2,,60,9,1,,,,165,280,,,1255018
252774,3,,20,9,1,,,,165,75,,,1255133
252768,3,,17,9,1,,1,,165,60,,,1255139
252789,3,,22,9,1,,1,,165,85,,,1255118
252780,3,,20,9,1,,1,,165,75,,,1255127
252817,3,,30,9,1,,,,165,125,,,1255090
252801,3,,25,9,1,,1,,165,100,,,1255106
252823,3,,30,9,1,,1,,165,125,,,1255084
252795,3,,25,9,1,,,,165,100,,,1255112
252808,3,,27,9,1,,1,,165,110,,,1255099
8399,2,,47,9,1,,,,165,210,,,10554
8397,2,,44,9,1,,,,165,195,,,10533
8395,2,,44,9,1,,,,165,195,,,10525
8398,2,,45,9,1,,,,165,200,,,10542
8402,2,,50,9,1,,,,165,225,,,10570
8401,2,,49,9,1,,,,165,220,,,10568
8400,2,,48,9,1,,,,165,215,,,10564
279305,4,,1,9,1,,1,,165,300,,,1306530
252772,3,,20,9,1,,,,165,75,,,1255135
252766,3,,17,9,1,,1,,165,60,,,1255141
252787,3,,22,9,1,,1,,165,85,,,1255120
252778,3,,20,9,1,,1,,165,75,,,1255129
252815,3,,30,9,1,,,,165,125,,,1255092
252799,3,,25,9,1,,1,,165,100,,,1255108
252821,3,,30,9,1,,1,,165,125,,,1255086
252793,3,,25,9,1,,,,165,100,,,1255114
252806,3,,27,9,1,,1,,165,110,,,1255101
273991,4,1,1,9,2,,1,,197,300,,,1292960
7091,2,,30,9,2,,,,197,125,,,8782
14512,4,,62,9,2,,,,197,295,,,18456
8385,1,,41,9,1,,1,,165,180,,,10509
217271,1,,41,9,1,,,,165,205,,,439118
10326,1,,50,9,2,,,,197,140,,,12093
10323,1,,49,9,2,,,,197,140,,,12089
10321,1,,48,9,2,,,,197,200,,,12085
275581,3,1,1,9,2,,1,,197,290,,,1297121
275582,3,1,1,9,2,,1,,197,295,,,1297122
275580,3,1,1,9,2,,1,,197,285,,,1297120
15749,2,,57,9,1,,,,165,260,,,19076
15732,2,,54,9,1,,,,165,245,,,19059
15775,2,,61,9,1,,,,165,280,,,19101
15742,1,,55,9,1,,,,165,250,,,19068
20253,1,,55,9,1,,1,,165,250,,,19068
252894,4,,60,9,1,,,,165,300,,,1255013
20254,1,,57,9,1,,1,,165,260,,,19080
252829,3,,35,9,1,,,,165,150,,,1255078
252862,3,,52,9,1,,1,,165,235,,,1255045
252855,3,,50,9,1,,1,,165,225,,,1255052
252869,3,,55,9,1,,,,165,250,,,1255038
252839,3,,40,9,1,,1,,165,175,,,1255068
252845,3,,45,9,1,,,,165,200,,,1255062
252850,3,,47,9,1,,1,,165,210,,,1255057
252874,3,,55,9,1,,1,,165,250,,,1255033
10301,2,,43,9,2,,,,197,180,,,12059
2407,2,,13,9,1,,,,165,40,,,2163
10325,1,,50,9,2,,,,197,140,,,12091
15773,2,,61,9,1,,,,165,280,,,19098
15768,2,,60,9,1,,,,165,275,,,19092
252879,2,,57,9,1,,,,165,260,,,1255028
15728,2,,53,9,1,,,,165,240,,,19052
15725,1,,52,9,1,,1,,165,235,,,19049
15744,2,,56,9,1,,,,165,255,,,19071
15757,2,,58,9,1,,,,165,265,,,19083
252884,2,,59,9,1,,,,165,270,,,1255023
279307,4,,1,9,1,,1,,165,300,,,1306532
8406,2,,49,9,1,,1,,165,220,,,10566
8408,2,,50,9,1,,1,,165,225,,,10574
8405,2,,45,9,1,,1,,165,200,,,10546
8407,2,,50,9,1,,1,,165,225,,,10572
8403,2,,44,9,1,,1,,165,195,,,10529
8404,2,,45,9,1,,1,,165,200,,,10544
273969,4,1,1,9,1,,1,,165,300,,,1292938
273971,4,1,1,9,1,,1,,165,300,,,1292940
273968,4,1,1,9,1,,1,,165,300,,,1292937
273970,4,1,1,9,1,,1,,165,300,,,1292939
12691,2,,54,9,1,,,,165,245,,,16650
34262,2,,1,9,1,,1,,165,285,,,44953
19215,1,,58,9,2,,1,,197,255,,,23662
252776,3,,20,9,1,,,,165,75,,,1255131
252770,3,,17,9,1,,1,,165,60,,,1255137
252791,3,,22,9,1,,1,,165,85,,,1255116
252782,3,,20,9,1,,1,,165,75,,,1255125
252819,3,,30,9,1,,,,165,125,,,1255088
252803,3,,25,9,1,,1,,165,100,,,1255104
252825,3,,30,9,1,,1,,165,125,,,1255082
252797,3,,25,9,1,,,,165,100,,,1255110
252810,3,,27,9,1,,1,,165,110,,,1255097
14485,2,,55,9,2,,,,197,230,,,18421
14500,2,,60,9,2,,,,197,255,,,18446
14505,2,,61,9,2,,,,197,260,,,18450
253668,2,1,10,9,2,,,,197,70,,,1257017
2868,2,20,25,4,3,9,2
281276,2,,50,4,2,3,1
22101,3,,65,4,3,3,1
21639,4,60,77,4,4,3,1
277236,3,,45,4,4,3,1
3879,1,,1,12,,,4
267223,1,1,1,12,,,4
249865,1,1,5,,5,,,,,,20
2447,1,,5,7,9,,,,,,20
257336,1,,10,4,6,14,1
263340,2,,13,4,3,7,1
263333,2,,13,4,3,5,1
257276,1,,5,2,4,21,1
5542,2,14,19,4,1,16,2
5540,2,18,23,2,15,13,2
253897,3,12,17,4,1,8,1
253957,3,20,25,4,1,1,1
253921,3,15,20,4,1,10,1
253969,3,22,27,4,1,5,1
253995,3,25,30,4,1,7,1
253933,3,17,22,4,1,6,1
19598,2,,60,4,,2,1,128
19599,3,,60,4,,2,1,128
19600,3,,68,4,,2,1,128
19483,1,,1,15
279279,1,1,1,12,,,4
238501,1,1,1,12,,,4
8182,1,2,7,2,3,26
247846,1,,1,,8,,1
281295,2,,29,4,2,7,1
22947,4,60,85,4,,2,1
4614,2,30,35,4,,2,1
3617,1,,1,12,,,4
19371,4,60,74,4,,2,1
21700,4,60,73,4,,2,1
15885,1,,1,12,,,4
21506,4,60,70,4,,2,1
272394,4,60,60,4,1,6,1,16
2481,1,1,4,2,7,21
3684,1,,1,12,,,4
20017,1,,1,15,,,4,,,,5
6471,1,,1,7,6,,,,,,20
280132,1,1,1,12,,,4,,,,12
18972,1,40,40,12,,,1
23163,1,,1,,8,,1
21829,1,,1,15,3
268883,1,12,22,,1,,,,,,5
268882,1,3,13,,1,,,,,,5
268881,1,1,5,,1,,,,,,5
23719,1,,1,,8,,1
23721,1,,1,,8,,1
23718,1,,1,,8,,1
23715,1,,1,,8,,1
23722,1,,1,,8,,1
23794,2,55,65,,8,,1
23795,2,55,65,,8,,1
23796,2,55,65,,8,,1
23714,1,,20,4,,12,1
3332,1,4,9,4,3,8
221344,3,,55,4,,23,1,128
22384,4,58,63,2,4,13,2
5347,1,30,35,2,19,26
11844,1,,1,12,,,4
11825,1,,41,,14,,,,,,,,15048
13342,1,,20,15,2,,3
20030,,,1,15
13343,1,,20,15,2,,3
18708,1,60,71,12,,,1,4
254841,1,1,1,12,,,4,,,,3
21685,4,60,76,4,,12,1
258735,1,1,1,12,,,4
271992,2,1,1,12,,,4
272181,2,,43,2,15,21,1
7961,3,44,49,2,7,13,2
5251,1,,1,12,,,4
281635,3,,35,4,,11,1
9149,1,,45,4,,,1
210781,3,25,30,4,1,9,2
4331,2,20,25,4,1,10,2
4317,2,20,25,4,1,7,2
2263,2,,25,2,7,21,1,,182,100
19305,1,15,25,,5,,,,,,20
248002,1,,1,12,,,4
5371,,,1,15,,,,,,,5
11227,1,,1,12,,,4
11504,1,,1,12,,,4
223336,2,,50,12,,,1
23007,1,,1,15,3,,1,,,,,,28739
6078,1,,5,4,6,14,1
241128,1,1,1,12,,,4
271882,2,1,1,12,,,4
213381,2,,40,7,1,,1,,,,20
257945,1,,1,12,,,4,,,,20
7358,2,23,28,4,2,10,2
263512,1,5,15,,5,,,,,,20
206177,1,1,7,,8,,1,,,,20
206175,1,,1,12,,,4
10290,1,,50,7,11,,,,,,20
10055,1,,47,4,,4
22114,1,,20,15,,,,,,,,,27241
2414,3,40,40,15,5,,3,,,1,,,472
6517,1,5,10,4,2,6
6518,1,6,11,4,2,8
6519,1,5,10,4,2,9
7109,1,4,9,4,6,14
6520,1,4,9,4,1,16
6521,1,6,11,4,2,10
10043,2,,31,4,1,7,1
19986,3,,52,4,2,1,1
9276,1,,45,15
4507,2,,42,4,6,14,1
249426,2,,60,7,7,,,,,,20
1485,,20,25,2,6,17
5238,1,40,45,2,19,26
2057,1,1,4,2,7,21
279951,1,,60,,8,,,,129,300,20
10650,1,,1,12,,,4,,,,20
13466,1,,57,7,9,,,,,,20
276341,2,,58,4,4,8,1
280697,1,,30,15,2,,,,,,,,1309545
13174,1,,1,12,,,4,,,,30
225929,1,1,1,15,,,1,,,,3
22510,4,60,88,4,1,6,1
22511,4,60,88,4,1,9,1
22506,4,60,88,4,1,1,1
22509,4,60,88,4,1,10,1
22505,4,60,88,4,1,7,1
23063,4,60,92,4,,11,1,256
22504,4,60,92,4,1,20,1
22508,4,60,86,4,1,8,1
22507,4,60,86,4,1,3,1
15043,1,,1,12,,,4,,,,100
242018,1,1,1,12,,,4,,,,20
221280,4,1,1,15
277215,2,,58,4,1,10,1
8383,1,,1,15,,,1
274976,1,25,35,,5,,,,,,20
2612,1,3,8,4,1,20
257278,1,,5,4,1,7,1
271793,1,,1,12,,,4,,,,20
4973,1,,10,4,2,9,1
15470,2,,29,4,3,7,1
11876,2,,56,4,2,5,1
5087,1,,1,12,,,4,,,,20
4740,1,,1,12,,,4,,,,20
4894,1,,1,12,,,4,,,,20
4739,1,,1,12,,,4,,,,20
4806,1,,1,12,,,4
4759,1,,1,12,,,4,,,,20
251358,3,,22,9,4,,1,,164,85,,,1252255
251368,3,,17,9,4,,1,,164,45,,,1252265
251353,3,,30,9,4,,1,,164,125,,,1252250
251348,3,,25,9,4,,1,,164,95,,,1252245
251343,3,,20,9,4,,1,,164,80,,,1252240
251363,3,,20,9,4,,1,,164,80,,,1252260
251383,3,,25,9,4,,1,,164,95,,,1252280
251378,3,,30,9,4,,1,,164,125,,,1252275
251373,3,,27,9,4,,1,,164,110,,,1252270
12835,3,,63,9,4,,,,164,300,,,16991
285291,3,1,1,9,4,,1,,164,270,,,1317964
12834,3,,63,9,4,,,,164,300,,,16990
12838,3,,63,9,4,,,,164,300,,,16994
279314,4,,1,9,4,,1,,164,300,,,1306539
276955,2,,1,9,4,,1,,164,50,,,1301448
276952,2,,1,9,4,,1,,164,60,,,1301445
276954,2,,1,9,4,,1,,164,55,,,1301447
276957,2,,1,9,4,,1,,164,55,,,1301450
276984,2,,1,9,4,,1,,164,175,,,1301534
276956,2,,1,9,4,,1,,164,60,,,1301449
276985,2,,1,9,4,,1,,164,175,,,1301535
276953,2,,1,9,4,,1,,164,50,,,1301446
251470,3,,60,9,4,,1,,164,300,,,1252367
7981,2,,36,9,4,,,,164,155,,,9818
7979,2,,32,9,4,,,,164,135,,,9813
7982,2,,37,9,4,,,,164,160,,,9820
7980,2,,35,9,4,,,,164,150,,,9814
7978,2,,32,9,4,,,,164,135,,,9811
19208,1,,66,9,4,,1,,164,300,,,23638
22220,3,,70,9,4,,,,164,300,,,27589
19209,1,,66,9,4,,1,,164,300,,,23639
19211,1,,70,9,4,,1,,164,300,,,23652
12825,2,,56,9,4,,,,164,255,,,16978
251444,2,,59,9,4,,1,,164,270,,,1252341
251439,2,,52,9,4,,1,,164,240,,,1252336
251442,2,,57,9,4,,1,,164,255,,,1252339
251446,2,,60,9,4,,1,,164,280,,,1252343
251440,2,,54,9,4,,1,,164,245,,,1252337
251445,2,,60,9,4,,1,,164,275,,,1252342
251443,2,,59,9,4,,1,,164,270,,,1252340
251438,2,,52,9,4,,1,,164,240,,,1252335
19776,1,,65,9,4,,1,,164,300,,,24136
19778,1,,65,9,4,,1,,164,300,,,24138
19777,1,,65,9,4,,1,,164,300,,,24137
7992,2,,44,9,4,,,,164,195,,,9995
251468,3,,57,9,4,,1,,164,270,,,1252365
251454,2,,21,9,4,,1,,164,80,,,1252351
251453,4,,60,9,4,,1,,164,300,,,1252350
251455,2,,25,9,4,,1,,164,95,,,1252352
251450,4,,60,9,4,,1,,164,300,,,1252347
251464,2,,48,9,4,,1,,164,215,,,1252361
276931,2,,1,9,4,,1,,164,50,,,1301424
276928,2,,1,9,4,,1,,164,60,,,1301421
276930,2,,1,9,4,,1,,164,55,,,1301423
276933,2,,1,9,4,,1,,164,55,,,1301426
276976,2,,1,9,4,,1,,164,175,,,1301526
276932,2,,1,9,4,,1,,164,60,,,1301425
276977,2,,1,9,4,,1,,164,175,,,1301527
276929,2,,1,9,4,,1,,164,50,,,1301422
275601,3,1,1,9,1,,1,,164,285,,,1297141
275603,3,1,1,9,1,,1,,164,295,,,1297143
275602,3,1,1,9,1,,1,,164,290,,,1297142
3609,2,,10,9,4,,,,164,30,,,3321
12830,1,,58,9,4,,,,164,265,,,16985
285289,2,1,1,9,4,,1,,164,110,,,1317962
251359,3,,22,9,4,,1,,164,85,,,1252256
251369,3,,17,9,4,,1,,164,45,,,1252266
251354,3,,30,9,4,,1,,164,125,,,1252251
251349,3,,25,9,4,,1,,164,95,,,1252246
251344,3,,20,9,4,,1,,164,80,,,1252241
251364,3,,20,9,4,,1,,164,80,,,1252261
251384,3,,25,9,4,,1,,164,95,,,1252281
251379,3,,30,9,4,,1,,164,125,,,1252276
251374,3,,27,9,4,,1,,164,110,,,1252271
20040,1,,70,9,4,,1,,164,300,,,24399
17051,3,,59,9,4,,1,,164,270,,,20874
17060,3,,65,9,4,,1,,164,300,,,20897
19207,1,,70,9,4,,1,,164,300,,,23637
19206,1,,66,9,4,,1,,164,300,,,23636
17052,3,,60,9,4,,1,,164,300,,,20876
11614,2,,54,9,4,,1,,164,245,,,15293
11612,3,,57,9,4,,,,164,260,,,15296
11610,3,,53,9,4,,,,164,240,,,15292
17059,3,,65,9,4,,1,,164,300,,,20890
11615,2,,56,9,4,,1,,164,255,,,15295
11611,3,,55,9,4,,,,164,250,,,15294
20554,3,,63,9,4,,,,164,300,,,24914
20553,3,,63,9,4,,,,164,300,,,24912
20555,3,,63,9,4,,,,164,300,,,24913
19779,1,,65,9,4,,1,,164,300,,,24139
19780,1,,65,9,4,,1,,164,300,,,24140
19781,1,,65,9,4,,1,,164,300,,,24141
12821,3,,55,9,4,,,,164,250,,,16970
12698,3,,58,9,4,,,,164,265,,,16660
7993,2,,48,9,4,,,,164,215,,,10005
2883,2,,25,9,4,,,,164,100,,,3295
12696,3,,57,9,4,,1,,164,260,,,16667
279312,4,,1,9,4,,1,,164,300,,,1306537
251745,3,1,1,9,4,,,,164,285,,,1252989
251744,3,1,1,9,4,,,,164,285,,,1252988
251746,3,1,1,9,4,,,,164,285,,,1252990
251760,3,1,1,9,4,,,,164,285,,,1253002
251759,3,1,1,9,4,,,,164,285,,,1253001
251761,3,1,1,9,4,,,,164,285,,,1253003
19210,1,,70,9,4,,1,,164,300,,,23650
8030,1,,51,9,4,,1,,164,230,,,10013
17706,2,,38,9,4,,,,164,165,,,21913
18264,3,,60,9,4,,1,,164,300,,,22757
12824,2,,56,9,4,,,,164,255,,,16973
12727,3,,63,9,4,,1,,164,300,,,16745
12725,3,,63,9,4,,1,,164,300,,,16742
12726,3,,63,9,4,,1,,164,300,,,16744
251447,3,,60,9,4,,1,,164,300,,,1252344
251449,3,,60,9,4,,1,,164,300,,,1252346
251448,3,,60,9,4,,1,,164,300,,,1252345
279311,4,,1,9,4,,1,,164,300,,,1306536
17049,3,,59,9,4,,1,,164,270,,,20872
17053,3,,62,9,4,,1,,164,300,,,20873
12699,3,,58,9,4,,1,,164,265,,,16655
227909,3,,58,9,4,,1,,164,290,,,461651
228311,2,,56,9,4,,,,164,280,,,461733
279309,4,,1,9,4,,1,,164,300,,,1306534
3868,2,,40,9,4,,,,164,175,,,3497
12836,3,,63,9,4,,,,164,300,,,16992
274013,4,1,1,9,4,,1,,164,300,,,1292982
251332,3,,15,9,4,,1,,164,35,,,1252229
3610,2,,15,9,4,,,,164,35,,,3325
19203,1,,58,9,4,,1,,164,265,,,23632
19205,1,,64,9,4,,1,,164,300,,,23633
251334,3,,15,9,4,,1,,164,35,,,1252231
3867,2,,34,9,4,,,,164,145,,,3495
3875,3,,40,9,4,,,,164,175,,,3515
217276,3,,40,9,4,,,,164,200,,,439122
6047,1,,38,9,4,,1,,164,165,,,3503
217280,1,,38,9,4,,,,164,190,,,439126
3873,2,,39,9,4,,,,164,170,,,3511
217278,2,,39,9,4,,,,164,195,,,439124
9367,2,,41,9,4,,,,164,180,,,11643
217274,2,,41,9,4,,,,164,205,,,439120
3872,2,,34,9,4,,,,164,145,,,3507
217286,2,,34,9,4,,,,164,170,,,439132
3871,3,,35,9,4,,,,164,150,,,3505
217284,3,,35,9,4,,,,164,175,,,439130
275598,3,1,1,9,1,,1,,164,285,,,1297138
275600,3,1,1,9,1,,1,,164,295,,,1297140
275599,3,1,1,9,1,,1,,164,290,,,1297139
274015,4,1,1,9,4,,1,,164,300,,,1292984
3611,2,,29,9,4,,,,164,120,,,3334
3612,2,,30,9,4,,,,164,125,,,3336
3870,2,,32,9,4,,,,164,135,,,3504
279310,4,,1,9,4,,1,,164,300,,,1306535
251356,3,,22,9,4,,1,,164,85,,,1252253
251366,3,,17,9,4,,1,,164,45,,,1252263
251351,3,,30,9,4,,1,,164,125,,,1252248
251346,3,,25,9,4,,1,,164,95,,,1252243
251341,3,,20,9,4,,1,,164,80,,,1252238
251361,3,,20,9,4,,1,,164,80,,,1252258
251381,3,,25,9,4,,1,,164,95,,,1252278
251376,3,,30,9,4,,1,,164,125,,,1252273
251371,3,,27,9,4,,1,,164,110,,,1252268
12833,3,,63,9,4,,,,164,300,,,16988
274017,4,1,1,9,4,,1,,164,300,,,1292986
251386,2,,35,9,4,,1,,164,150,,,1252283
251387,2,,37,9,4,,1,,164,160,,,1252284
251389,2,,40,9,4,,1,,164,170,,,1252286
251385,2,,34,9,4,,1,,164,145,,,1252282
251390,2,,40,9,4,,1,,164,175,,,1252287
251388,2,,38,9,4,,1,,164,165,,,1252285
251391,2,,40,9,4,,1,,164,175,,,1252288
228310,3,,63,9,4,,,,164,300,,,461730
12162,1,,32,9,4,,,,164,135,,,3492
12839,3,,63,9,4,,,,164,300,,,16995
7990,2,,49,9,4,,,,164,220,,,9970
7975,2,,42,9,4,,,,164,185,,,9933
279313,4,,1,9,4,,1,,164,300,,,1306538
12823,1,,56,9,4,,1,,164,255,,,16971
22705,1,,80,9,4,,1,,164,300,,,28244
22703,1,,80,9,4,,1,,164,300,,,28242
22704,1,,80,9,4,,1,,164,300,,,28243
12688,2,,53,9,4,,1,,164,240,,,16647
12700,2,,59,9,4,,1,,164,270,,,16657
12690,2,,54,9,4,,1,,164,245,,,16649
12705,2,,60,9,4,,1,,164,275,,,16663
251441,2,,57,9,4,,1,,164,255,,,1252338
12701,2,,59,9,4,,1,,164,270,,,16658
12715,2,,61,9,4,,1,,164,280,,,16730
12687,2,,53,9,4,,1,,164,240,,,16646
10713,1,,40,9,4,,,,164,200,,,11454
228312,4,,63,9,4,,,,164,300,,,461735
5543,2,,28,9,4,,,,164,115,,,6518
6045,2,,33,9,4,,,,164,140,,,7222
251456,2,,31,9,4,,1,,164,130,,,1252353
251458,2,,38,9,4,,1,,164,165,,,1252355
6044,2,,30,9,4,,,,164,125,,,7221
6735,2,,20,9,4,,,,164,100,,,8367
279308,4,,1,9,4,,1,,164,300,,,1306533
3866,2,,35,9,4,,,,164,150,,,3493
22219,1,,70,9,4,,1,,164,300,,,27586
251412,3,,35,9,4,,1,,164,150,,,1252309
251402,3,,45,9,4,,1,,164,200,,,1252299
251422,3,,40,9,4,,1,,164,175,,,1252319
251407,3,,55,9,4,,1,,164,250,,,1252304
251432,3,,47,9,4,,1,,164,210,,,1252329
251417,3,,52,9,4,,1,,164,240,,,1252314
251427,3,,55,9,4,,1,,164,250,,,1252324
251437,3,,50,9,4,,1,,164,225,,,1252334
273982,4,1,1,9,4,,1,,164,300,,,1292951
273977,4,1,1,9,4,,1,,164,300,,,1292946
273981,4,1,1,9,4,,1,,164,300,,,1292950
273979,4,1,1,9,4,,1,,164,300,,,1292948
273985,4,1,1,9,4,,1,,164,300,,,1292954
273976,4,1,1,9,4,,1,,164,300,,,1292945
273984,4,1,1,9,4,,1,,164,300,,,1292953
273980,4,1,1,9,4,,1,,164,300,,,1292949
273986,4,1,1,9,4,,1,,164,300,,,1292955
273987,4,1,1,9,4,,1,,164,300,,,1292956
273978,4,1,1,9,4,,1,,164,300,,,1292947
273983,4,1,1,9,4,,1,,164,300,,,1292952
274016,4,1,1,9,4,,1,,164,300,,,1292985
251471,3,,60,9,4,,1,,164,300,,,1252368
274012,4,1,1,9,4,,1,,164,300,,,1292981
12717,4,,61,9,4,,,,164,300,,,16729
215384,3,,45,9,4,,1,,164,200,,,435910
210779,2,,38,9,4,,1,,164,150,,,427061
251452,4,,60,9,4,,1,,164,300,,,1252349
12164,1,,37,9,4,,1,,164,160,,,3498
12837,3,,63,9,4,,,,164,300,,,16993
3608,2,,29,9,4,,,,164,120,,,3297
285290,2,1,1,9,4,,1,,164,195,,,1317963
251461,2,,45,9,4,,1,,164,195,,,1252358
251462,2,,45,9,4,,1,,164,195,,,1252359
7995,1,,43,9,4,,1,,164,190,,,9937
7991,3,,47,9,4,,,,164,210,,,9966
7976,3,,43,9,4,,,,164,190,,,9939
251459,2,,41,9,4,,1,,164,180,,,1252356
7989,2,,47,9,4,,,,164,210,,,9964
251463,2,,47,9,4,,1,,164,210,,,1252360
251460,2,,43,9,4,,1,,164,190,,,1252357
12163,1,,36,9,4,,1,,164,155,,,3496
217282,1,,36,9,4,,,,164,180,,,439128
19212,1,,70,9,4,,1,,164,300,,,23653
22221,1,,72,9,4,,1,,164,300,,,27590
251408,3,,35,9,4,,1,,164,150,,,1252305
251398,3,,45,9,4,,1,,164,200,,,1252295
251418,3,,40,9,4,,1,,164,175,,,1252315
251403,3,,55,9,4,,1,,164,250,,,1252300
251428,3,,47,9,4,,1,,164,210,,,1252325
251413,3,,52,9,4,,1,,164,240,,,1252310
251423,3,,55,9,4,,1,,164,250,,,1252320
251433,3,,50,9,4,,1,,164,225,,,1252330
7984,2,,44,9,4,,1,,164,195,,,9950
7983,2,,44,9,4,,1,,164,195,,,9945
7985,2,,45,9,4,,1,,164,200,,,9952
12819,2,,55,9,4,,1,,164,250,,,16969
274018,4,1,1,9,4,,1,,164,300,,,1292987
22390,4,,63,9,4,,,,164,300,,,27830
3874,2,,37,9,4,,,,164,160,,,3513
251411,3,,35,9,4,,1,,164,150,,,1252308
251401,3,,45,9,4,,1,,164,200,,,1252298
251421,3,,40,9,4,,1,,164,175,,,1252318
251406,3,,55,9,4,,1,,164,250,,,1252303
251431,3,,47,9,4,,1,,164,210,,,1252328
251416,3,,52,9,4,,1,,164,240,,,1252313
251426,3,,55,9,4,,1,,164,250,,,1252323
251436,3,,50,9,4,,1,,164,225,,,1252333
251357,3,,22,9,4,,1,,164,85,,,1252254
251367,3,,17,9,4,,1,,164,45,,,1252264
251352,3,,30,9,4,,1,,164,125,,,1252249
251347,3,,25,9,4,,1,,164,95,,,1252244
251342,3,,20,9,4,,1,,164,80,,,1252239
251362,3,,20,9,4,,1,,164,80,,,1252259
251382,3,,25,9,4,,1,,164,95,,,1252279
251377,3,,30,9,4,,1,,164,125,,,1252274
251372,3,,27,9,4,,1,,164,110,,,1252269
12685,2,,52,9,4,,,,164,235,,,16645
12697,2,,58,9,4,,,,164,265,,,16656
12689,2,,54,9,4,,,,164,245,,,16648
12702,2,,59,9,4,,,,164,270,,,16659
12695,2,,57,9,4,,,,164,260,,,16654
12713,2,,61,9,4,,,,164,280,,,16725
228117,3,,63,9,4,,,,164,300,,,461669
228114,3,,63,9,4,,,,164,300,,,461675
215383,4,,45,9,4,,1,,164,225,,,435906
277673,2,,1,9,4,,1,,164,50,,,1302598
2881,2,,18,9,4,,,,164,55,,,2667
8028,3,,49,9,4,,,,164,220,,,10009
12718,2,,62,9,4,,1,,164,285,,,16731
12707,2,,60,9,4,,1,,164,275,,,16665
12714,2,,61,9,4,,1,,164,280,,,16726
12719,2,,62,9,4,,1,,164,285,,,16732
12706,2,,60,9,4,,1,,164,275,,,16664
274019,4,1,1,9,4,,1,,164,300,,,1292988
22389,4,,64,9,4,,,,164,300,,,27832
228315,4,,64,9,4,,,,164,300,,,461743
238324,3,1,1,9,4,,,,164,280,,,1224633
238326,3,1,1,9,4,,,,164,260,,,1224636
238322,3,1,1,9,4,,,,164,280,,,1224631
238328,3,1,1,9,4,,,,164,270,,,1224638
238325,3,1,1,9,4,,,,164,250,,,1224635
238323,3,1,1,9,4,,,,164,280,,,1224632
238329,3,1,1,9,4,,,,164,260,,,1224639
238327,3,1,1,9,4,,,,164,250,,,1224637
12261,2,,38,9,4,,,,164,165,,,15973
251409,3,,35,9,4,,1,,164,150,,,1252306
251399,3,,45,9,4,,1,,164,200,,,1252296
251419,3,,40,9,4,,1,,164,175,,,1252316
251404,3,,55,9,4,,1,,164,250,,,1252301
251429,3,,47,9,4,,1,,164,210,,,1252326
251414,3,,52,9,4,,1,,164,240,,,1252311
251424,3,,55,9,4,,1,,164,250,,,1252321
251434,3,,50,9,4,,1,,164,225,,,1252331
12827,2,,57,9,4,,,,164,260,,,16983
3869,2,,40,9,4,,,,164,175,,,3500
251394,2,,45,9,4,,1,,164,200,,,1252291
251392,2,,45,9,4,,1,,164,195,,,1252289
251397,2,,49,9,4,,1,,164,220,,,1252294
251395,3,,48,9,4,,1,,164,215,,,1252292
251396,2,,49,9,4,,1,,164,220,,,1252293
251393,2,,45,9,4,,1,,164,195,,,1252290
274014,4,1,1,9,4,,1,,164,300,,,1292983
5578,2,,26,9,4,,,,164,105,,,2673
10424,2,,31,9,4,,,,164,130,,,12259
2882,2,,25,9,4,,,,164,100,,,3330
227905,3,,63,9,4,,,,164,300,,,461647
10858,1,,31,9,4,,1,,164,130,,,3494
251451,4,,60,9,4,,1,,164,300,,,1252348
251457,2,,37,9,4,,1,,164,160,,,1252354
6046,2,,38,9,4,,,,164,165,,,7224
251335,2,,25,9,4,,1,,164,100,,,1252232
251339,2,,30,9,4,,1,,164,125,,,1252236
251337,2,,26,9,4,,1,,164,105,,,1252234
251336,2,,26,9,4,,1,,164,105,,,1252233
251338,2,,27,9,4,,1,,164,110,,,1252235
251469,3,,60,9,4,,1,,164,300,,,1252366
251333,3,,15,9,4,,1,,164,35,,,1252230
228118,4,,62,9,4,,,,164,300,,,16741
228250,4,,62,9,4,,,,164,300,,,461671
12720,4,,62,9,4,,,,164,300,,,16741
18592,4,,63,9,4,,,,164,300,,,21161
227727,4,,63,9,4,,,,164,300,,,460460
227901,3,,57,9,4,,,,164,285,,,461667
215155,4,,45,9,4,,1,,164,225,,,435908
228313,3,,59,9,4,,,,164,295,,,461737
22222,3,,72,9,4,,,,164,300,,,27587
12682,2,,50,9,4,,,,164,225,,,16642
12683,2,,50,9,4,,,,164,225,,,16643
12693,2,,56,9,4,,,,164,255,,,16652
12684,2,,51,9,4,,,,164,230,,,16644
251466,3,,55,9,4,,1,,164,250,,,1252363
251465,3,,55,9,4,,1,,164,250,,,1252362
12694,2,,56,9,4,,,,164,255,,,16653
12704,2,,60,9,4,,,,164,275,,,16662
251467,3,,57,9,4,,1,,164,260,,,1252364
12692,2,,55,9,4,,,,164,250,,,16651
22388,4,,61,9,4,,,,164,300,,,27829
251355,3,,22,9,4,,1,,164,85,,,1252252
251365,3,,17,9,4,,1,,164,45,,,1252262
251350,3,,30,9,4,,1,,164,125,,,1252247
251345,3,,25,9,4,,1,,164,95,,,1252242
251340,3,,20,9,4,,1,,164,80,,,1252237
251360,3,,20,9,4,,1,,164,80,,,1252257
251380,3,,25,9,4,,1,,164,95,,,1252277
251375,3,,30,9,4,,1,,164,125,,,1252272
251370,3,,27,9,4,,1,,164,110,,,1252267
12828,2,,58,9,4,,,,164,265,,,16984
228314,3,,61,9,4,,,,164,300,,,461739
251410,3,,35,9,4,,1,,164,150,,,1252307
251400,3,,45,9,4,,1,,164,200,,,1252297
251420,3,,40,9,4,,1,,164,175,,,1252317
251405,3,,55,9,4,,1,,164,250,,,1252302
251430,3,,47,9,4,,1,,164,210,,,1252327
251415,3,,52,9,4,,1,,164,240,,,1252312
251425,3,,55,9,4,,1,,164,250,,,1252322
251435,3,,50,9,4,,1,,164,225,,,1252332
12711,3,,60,9,4,,,,164,290,,,16724
8029,2,,45,9,4,,1,,164,200,,,9997
286411,,1,1,15,,,,,,,20
263312,2,,10,2,5,17,1
3988,,60,65,4,6,14
286152,1,35,45,,5,,,,,,20
3991,,63,68,4,6,14
8094,1,45,50,4,4,5
8088,1,45,50,4,4,6
8089,1,45,50,4,4,8
8090,1,45,50,4,4,9
8091,1,45,50,4,4,10
8092,1,45,50,4,4,1
8093,1,45,50,4,4,7
22155,1,,1,15,3
22154,1,,1,15,3
22156,1,,1,15,3
21975,1,,1,15,3
22158,1,,1,15,3
22157,1,,1,15,3
22159,1,,1,15,3
22160,1,,1,15,3
22161,1,,1,15,3
22178,1,,1,15,3
22162,1,,1,15,3
22163,1,,1,15,3
22120,1,,1,15,3,,,,,,20
22119,1,,1,15,3,,,,,,20
22123,1,,1,15,3,,,,,,20
22117,1,,1,15,3,,,,,,20
22122,1,,1,15,3,,,,,,20
22121,1,,1,15,3,,,,,,20
15792,2,,58,4,2,3,1
7096,,,1,15,,,,,,,5
13932,1,35,45,,5,,,,,,20
269503,2,56,60,4,2,8,2
10590,1,30,30,12,,,1
5263,,,1,15,,,,,,,10
16209,1,,1,12,,,4
5344,2,,14,2,,21,1
770,,,1,15,,,,,,,10
3931,,,1,15,,,,,,,5
5823,1,5,15,,8,,,,,,10
22781,1,,1,15,,,,,,,,,28505
22663,4,60,80,4,2,9,2
22662,4,60,80,4,2,10,2
23020,4,60,83,4,2,1,1
22701,4,,80,4,2,7,1
22941,4,60,83,4,2,3,1
22661,4,60,80,4,2,5,2
260704,,,1,4,1,1,1
276335,2,,60,2,8,17,1
249398,3,20,25,4,9,28,1,64
2148,1,22,27,4,3,6
2149,1,22,27,4,3,8
2150,1,22,27,4,3,9
2151,1,22,27,4,3,10
2152,1,22,27,4,3,7
2153,1,22,27,4,3,5
2505,1,1,4,2,2,15
3846,2,32,37,4,3,8,2
213383,3,,40,7,1,,,,,,20
16889,2,,24,2,10,17,1
277209,2,,40,4,,11,1
2208,1,14,19,2,15,13
4118,2,,50,4,3,9,1
237023,1,10,1,,8,,,,,,20
962,1,,1,12,,,4
4403,1,,33,,14,,,,202,165
224912,2,1,50,,8
19277,4,1,1,12
235275,4,1,1,15
237011,3,,1,13,,,1
255715,1,,36,7,11,,,,,,20
250955,1,40,55,,1,,,,,,20
9224,1,40,50,,2,,,,,,20
250954,1,40,55,,1,,,,,,20
274709,1,1,23,,1
274710,1,1,38,,1
274711,1,1,57,,1
274712,1,1,60,,1
1450,1,15,25,,1,,,,,,10
3386,1,14,55,,2,,,,,,20
250327,1,45,45,,2,,,,,,20
250950,1,30,55,,1,,,,,,20
281234,1,1,1,,1,,1,,,,5
278162,1,1,1,12,,,4
21211,1,,1,12,,,4
277199,1,,1,12,,,4
278543,1,,32,,,,4,,,,20
289439,3,1,1,15,,,1
887,,,25,15,,,,,,,5
7127,1,,1,,8,,4,,,,20
23545,4,60,60,12,,,1
275688,1,,60,,8,,1
19440,1,,58,,8,,,,2942,300,10
12804,1,,55,7,11,,,,,,20
255719,1,,58,7,11,,,,,,10
18594,1,,55,,,,,,202,275,10
8546,1,,50,,8,,,,129,200
205182,1,,1,15,,,1
6785,1,,1,12,,,4
6712,1,,20,15,,,,,,,,1
8177,1,2,7,2,8,17
15180,2,48,53,4,2,6,2
4803,1,,1,12,,,4,,,,20
206466,1,1,1,,8
205995,1,1,1,,8,,,4,,,20
10394,1,,30,15,2,,,,,,,,10709
206469,1,1,1,,8,,,1024,,,20
4804,1,,1,12,,,4
4758,1,,1,12,,,4,,,,20
277508,1,,20,15,2,,,,,,,,1302196
9630,2,,45,4,2,8,1
9631,2,,45,4,2,10,1
19041,2,,48,4,2,5,1
9235,1,,1,12,,,4
10458,1,,1,12,,,4
255155,1,8,1,12,,,1
221370,1,1,1,15,,,1
217315,2,23,27,2,2,15,1
250559,3,30,35,4,3,6,1
250549,3,40,45,4,4,8,1
250569,3,35,40,4,3,10,1
250554,3,50,55,4,4,10,1
250579,3,42,47,4,4,3,1
250564,3,47,52,4,4,8,1
250574,3,50,55,4,4,6,1
250584,3,45,50,4,4,9,1
250075,1,45,55,,5,,,,,,20
260208,2,,55,4,,23,1
272707,3,55,60,4,2,9,1,1024
272732,3,55,60,4,2,3,1,1024
272705,3,55,60,4,2,8,1,1024
272711,3,55,60,4,2,6,1,1024
272709,3,55,60,4,2,10,1,1024
272731,3,55,60,4,2,7,1,1024
272733,3,55,60,4,2,1,1,1024
272730,3,55,60,4,2,5,1,1024
272534,4,60,65,4,3,8,1,4
272519,4,60,65,4,2,8,1,1024
272554,4,60,65,4,1,8,1,256
273418,4,60,65,4,2,8,1,1024
274251,4,60,65,4,4,8,1,2
272538,4,60,65,4,3,8,1,64
272504,4,60,65,4,1,8,1,128
273336,4,60,65,4,3,8,1,64
272510,4,60,65,4,4,8,1,1
273344,4,60,65,4,3,8,1,64
272570,4,60,65,4,1,8,1,16
274237,4,60,65,4,4,8,1,2
272523,4,60,65,4,2,8,1,8
273429,4,60,65,4,1,8,1,16
273410,4,60,65,4,2,8,1,1024
272496,3,55,60,4,3,8,1,4
272483,3,55,60,4,3,9,1,4
272490,3,55,60,4,3,5,1,4
272495,3,55,60,4,3,10,1,4
272494,3,55,60,4,3,6,1,4
272492,3,55,60,4,3,7,1,4
272640,3,55,60,4,3,3,1,4
272830,3,55,60,4,3,9,1,4
272713,3,55,60,4,3,8,1,4
272715,3,55,60,4,3,10,1,4
272712,3,55,60,4,3,6,1,4
272734,3,55,60,4,3,5,1,4
272737,3,55,60,4,3,1,1,4
272735,3,55,60,4,3,7,1,4
272736,3,55,60,4,3,3,1,4
272536,4,60,65,4,3,10,1,4
272520,4,60,65,4,2,10,1,1024
272556,4,60,65,4,1,10,1,256
273419,4,60,65,4,2,10,1,1024
274250,4,60,65,4,4,10,1,2
272539,4,60,65,4,3,10,1,64
272505,4,60,65,4,1,10,1,128
273337,4,60,65,4,3,10,1,64
272513,4,60,65,4,4,10,1,1
273345,4,60,65,4,3,10,1,64
272572,4,60,65,4,1,10,1,16
274236,4,60,65,4,4,10,1,2
272525,4,60,65,4,2,10,1,8
273431,4,60,65,4,1,10,1,16
273411,4,60,65,4,2,10,1,1024
272721,3,55,60,4,4,9,1,2
272742,3,55,60,4,4,5,1,2
272720,3,55,60,4,4,6,1,2
272719,3,55,60,4,4,10,1,2
272743,3,55,60,4,4,1,1,2
272744,3,55,60,4,4,7,1,2
272718,3,55,60,4,4,8,1,2
272745,3,55,60,4,4,3,1,2
272582,3,55,60,4,2,9,1,1024
272462,3,55,60,4,2,8,1,1024
272472,3,55,60,4,2,5,1,1024
272614,3,55,60,4,2,10,1,1024
272471,3,55,60,4,2,1,1,1024
272469,3,55,60,4,2,3,1,1024
272470,3,55,60,4,2,7,1,1024
272463,3,55,60,4,2,6,1,1024
272797,3,55,60,4,1,6,1,256
272794,3,55,60,4,1,8,1,256
272795,3,55,60,4,1,9,1,256
272671,3,55,60,4,1,1,1,256
272796,3,55,60,4,1,10,1,256
272657,3,55,60,4,1,7,1,256
272801,3,55,60,4,1,3,1,256
272800,3,55,60,4,1,20,1,256
272834,3,55,60,4,2,9,1,1024
273379,3,55,60,4,2,8,1,1024
273378,3,55,60,4,2,6,1,1024
273377,3,55,60,4,2,10,1,1024
273374,3,55,60,4,2,1,1,1024
273373,3,55,60,4,2,7,1,1024
273375,3,55,60,4,2,3,1,1024
273380,3,55,60,4,2,5,1,1024
275244,4,60,65,4,,,1
275238,4,60,65,4,,,1
275243,4,60,65,4,,,1
275239,4,60,65,4,,,1
275241,4,60,65,4,,,1
275242,4,60,65,4,,,1
275229,4,60,65,4,,,1
275240,4,60,65,4,,,1
272550,3,55,60,4,1,6,1,256
272552,3,55,60,4,1,8,1,256
272551,3,55,60,4,1,9,1,256
272643,3,55,60,4,1,1,1,256
272553,3,55,60,4,1,10,1,256
272630,3,55,60,4,1,7,1,256
272548,3,55,60,4,1,20,1,256
272549,3,55,60,4,1,3,1,256
272761,4,60,65,4,2,5,1,1024
272760,4,60,65,4,2,1,1,1024
272775,4,60,65,4,3,5,1,4
272774,4,60,65,4,3,1,1,4
272782,4,60,65,4,4,5,1,2
272783,4,60,65,4,4,1,1,2
272802,4,60,65,4,1,1,1,256
272805,4,60,65,4,1,20,1,256
273403,4,60,65,4,2,5,1,1024
273402,4,60,65,4,2,1,1,1024
274187,4,60,65,4,3,5,1,64
274188,4,60,65,4,3,1,1,64
272762,4,60,65,4,2,5,1,8
272764,4,60,65,4,2,1,1,8
274210,4,60,65,4,3,5,1,64
274211,4,60,65,4,3,1,1,64
273331,4,60,65,4,4,5,1,2
273332,4,60,65,4,4,1,1,2
273395,4,60,65,4,2,5,1,1024
273394,4,60,65,4,2,1,1,1024
273421,4,60,65,4,1,1,1,16
273424,4,60,65,4,1,20,1,16
272786,4,60,65,4,4,5,1,1
272787,4,60,65,4,4,1,1,1
274202,4,60,65,4,3,5,1,64
274203,4,60,65,4,3,1,1,64
272750,4,60,65,4,1,1,1,128
272752,4,60,65,4,1,20,1,128
272818,4,60,65,4,1,1,1,16
272821,4,60,65,4,1,20,1,16
274214,3,55,60,4,3,6,1,64
274192,3,55,60,4,3,8,1,64
274177,3,55,60,4,3,10,1,64
274194,3,55,60,4,3,5,1,64
274196,3,55,60,4,3,1,1,64
274180,3,55,60,4,3,7,1,64
274181,3,55,60,4,3,3,1,64
274182,3,55,60,4,3,9,1,64
272532,4,60,65,4,3,7,1,4
272533,4,60,65,4,3,3,1,4
272516,4,60,65,4,2,3,1,1024
272517,4,60,65,4,2,7,1,1024
272558,4,60,65,4,1,3,1,256
272561,4,60,65,4,1,7,1,256
273415,4,60,65,4,2,3,1,1024
273416,4,60,65,4,2,7,1,1024
274254,4,60,65,4,4,7,1,2
274255,4,60,65,4,4,3,1,2
272544,4,60,65,4,3,7,1,64
272545,4,60,65,4,3,3,1,64
272501,4,60,65,4,1,3,1,128
272499,4,60,65,4,1,7,1,128
273342,4,60,65,4,3,7,1,64
273343,4,60,65,4,3,3,1,64
272508,4,60,65,4,4,7,1,1
272509,4,60,65,4,4,3,1,1
273350,4,60,65,4,3,7,1,64
273351,4,60,65,4,3,3,1,64
272577,4,60,65,4,1,7,1,16
272574,4,60,65,4,1,3,1,16
274240,4,60,65,4,4,7,1,2
274241,4,60,65,4,4,3,1,2
272529,4,60,65,4,2,7,1,8
272527,4,60,65,4,2,3,1,8
273436,4,60,65,4,1,7,1,16
273433,4,60,65,4,1,3,1,16
273407,4,60,65,4,2,3,1,1024
273408,4,60,65,4,2,7,1,1024
272838,4,60,65,4,6,14,1
278468,4,60,65,4,6,14,1
272848,4,60,65,2,5,17,1
272841,4,60,65,2,2,15,1
272851,4,60,65,2,8,17,1
272858,4,60,65,2,5,17,1
272843,4,60,65,2,15,13,1
272849,4,60,65,2,6,17,1
272846,4,60,65,2,3,26,1
272839,4,60,65,2,,13,1
272845,4,60,65,2,13,22,1
272693,4,60,65,2,7,13,1
272856,4,60,65,2,15,21,1
272847,4,60,65,2,4,13,1
272842,4,60,65,2,18,26,1
272844,4,60,65,2,13,21,1
272850,4,60,65,2,10,17,1
272840,4,60,65,2,1,17,1
272859,4,60,65,2,7,13,1
278158,4,60,65,4,,23,1
278157,4,60,65,4,,23,1
272857,4,60,65,2,4,21,1
278469,4,60,65,4,6,14,1
272593,4,60,65,2,1,17,1
272681,4,60,65,2,4,21,1
272452,4,60,65,2,7,13,1
272600,4,60,65,2,4,13,1
272592,4,60,65,2,,13,1
272595,4,60,65,2,18,26,1
272682,4,60,65,2,5,17,1
272604,4,60,65,2,8,17,1
272598,4,60,65,2,13,22,1
272602,4,60,65,2,6,17,1
272601,4,60,65,2,5,17,1
272684,4,60,65,2,7,13,1
272596,4,60,65,2,15,13,1
272594,4,60,65,2,2,15,1
272597,4,60,65,2,13,21,1
272591,4,60,65,4,6,14,1
272683,4,60,65,2,15,21,1
272599,4,60,65,2,3,26,1
272685,4,60,65,4,,23,1
272686,4,60,65,4,,23,1
272603,4,60,65,2,10,17,1
272754,4,60,65,4,2,9,1,1024
272756,4,60,65,4,2,6,1,1024
272770,4,60,65,4,3,9,1,4
272773,4,60,65,4,3,6,1,4
272778,4,60,65,4,4,9,1,2
272779,4,60,65,4,4,6,1,2
272806,4,60,65,4,1,9,1,256
272809,4,60,65,4,1,6,1,256
273397,4,60,65,4,2,9,1,1024
273398,4,60,65,4,2,6,1,1024
274186,4,60,65,4,3,9,1,64
274185,4,60,65,4,3,6,1,64
272769,4,60,65,4,2,9,1,8
272767,4,60,65,4,2,6,1,8
274209,4,60,65,4,3,9,1,64
274208,4,60,65,4,3,6,1,64
273327,4,60,65,4,4,9,1,2
273328,4,60,65,4,4,6,1,2
273389,4,60,65,4,2,9,1,1024
273390,4,60,65,4,2,6,1,1024
273425,4,60,65,4,1,9,1,16
273428,4,60,65,4,1,6,1,16
272790,4,60,65,4,4,9,1,1
272791,4,60,65,4,4,6,1,1
274201,4,60,65,4,3,9,1,64
274200,4,60,65,4,3,6,1,64
272747,4,60,65,4,1,9,1,128
272748,4,60,65,4,1,6,1,128
272822,4,60,65,4,1,9,1,16
272825,4,60,65,4,1,6,1,16
272768,4,60,65,4,2,8,1,1024
272771,4,60,65,4,3,8,1,4
272781,4,60,65,4,4,8,1,2
272807,4,60,65,4,1,8,1,256
273404,4,60,65,4,2,8,1,1024
274183,4,60,65,4,3,8,1,64
272755,4,60,65,4,2,8,1,8
274206,4,60,65,4,3,8,1,64
273330,4,60,65,4,4,8,1,2
273396,4,60,65,4,2,8,1,1024
273426,4,60,65,4,1,8,1,16
272792,4,60,65,4,4,8,1,1
274198,4,60,65,4,3,8,1,64
272746,4,60,65,4,1,8,1,128
272823,4,60,65,4,1,8,1,16
272461,3,55,60,4,2,9,1,1024
272626,3,55,60,4,2,5,1,1024
272464,3,55,60,4,2,10,1,1024
272641,3,55,60,4,2,1,1,1024
272627,3,55,60,4,2,7,1,1024
272642,3,55,60,4,2,3,1,1024
272606,3,55,60,4,2,8,1,1024
273367,3,55,60,4,2,6,1,1024
274257,3,55,60,4,4,9,1,2
274244,3,55,60,4,4,5,1,2
274259,3,55,60,4,4,6,1,2
274256,3,55,60,4,4,10,1,2
274246,3,55,60,4,4,1,1,2
274245,3,55,60,4,4,7,1,2
274258,3,55,60,4,4,8,1,2
274247,3,55,60,4,4,3,1,2
272726,3,55,60,4,2,5,1,8
272710,3,55,60,4,2,6,1,8
272704,3,55,60,4,2,8,1,8
272706,3,55,60,4,2,9,1,8
272708,3,55,60,4,2,10,1,8
272728,3,55,60,4,2,7,1,8
272729,3,55,60,4,2,3,1,8
272727,3,55,60,4,2,1,1,8
272537,4,60,65,4,3,6,1,4
272535,4,60,65,4,3,9,1,4
272521,4,60,65,4,2,6,1,1024
272518,4,60,65,4,2,9,1,1024
272557,4,60,65,4,1,6,1,256
272555,4,60,65,4,1,9,1,256
273420,4,60,65,4,2,6,1,1024
273417,4,60,65,4,2,9,1,1024
274248,4,60,65,4,4,9,1,2
274249,4,60,65,4,4,6,1,2
272541,4,60,65,4,3,9,1,64
272540,4,60,65,4,3,6,1,64
272503,4,60,65,4,1,9,1,128
272502,4,60,65,4,1,6,1,128
273339,4,60,65,4,3,9,1,64
273338,4,60,65,4,3,6,1,64
272511,4,60,65,4,4,9,1,1
272512,4,60,65,4,4,6,1,1
273347,4,60,65,4,3,9,1,64
273346,4,60,65,4,3,6,1,64
272571,4,60,65,4,1,9,1,16
272573,4,60,65,4,1,6,1,16
274234,4,60,65,4,4,9,1,2
274235,4,60,65,4,4,6,1,2
272524,4,60,65,4,2,9,1,8
272522,4,60,65,4,2,6,1,8
273430,4,60,65,4,1,9,1,16
273432,4,60,65,4,1,6,1,16
273412,4,60,65,4,2,6,1,1024
273409,4,60,65,4,2,9,1,1024
272757,4,60,65,4,2,10,1,1024
272772,4,60,65,4,3,10,1,4
272780,4,60,65,4,4,10,1,2
272808,4,60,65,4,1,10,1,256
273399,4,60,65,4,2,10,1,1024
274184,4,60,65,4,3,10,1,64
272763,4,60,65,4,2,10,1,8
274207,4,60,65,4,3,10,1,64
273329,4,60,65,4,4,10,1,2
273391,4,60,65,4,2,10,1,1024
273427,4,60,65,4,1,10,1,16
272793,4,60,65,4,4,10,1,1
274199,4,60,65,4,3,10,1,64
272749,4,60,65,4,1,10,1,128
272824,4,60,65,4,1,10,1,16
273352,3,55,60,4,3,6,1,64
272609,3,55,60,4,3,8,1,64
272485,3,55,60,4,3,10,1,64
272625,3,55,60,4,3,5,1,64
272647,3,55,60,4,3,1,1,64
272488,3,55,60,4,3,7,1,64
272489,3,55,60,4,3,3,1,64
272497,3,55,60,4,3,9,1,64
274219,3,55,60,4,3,5,1,64
274224,3,55,60,4,3,6,1,64
274218,3,55,60,4,3,1,1,64
274221,3,55,60,4,3,7,1,64
274222,3,55,60,4,3,3,1,64
274220,3,55,60,4,3,10,1,64
274217,3,55,60,4,3,8,1,64
274223,3,55,60,4,3,9,1,64
273364,3,55,60,4,4,9,1,2
272852,3,55,60,4,4,5,1,2
273366,3,55,60,4,4,6,1,2
273363,3,55,60,4,4,10,1,2
272854,3,55,60,4,4,1,1,2
272853,3,55,60,4,4,7,1,2
273365,3,55,60,4,4,8,1,2
272855,3,55,60,4,4,3,1,2
272835,3,55,60,4,2,9,1,1024
273370,3,55,60,4,2,8,1,1024
273369,3,55,60,4,2,6,1,1024
273368,3,55,60,4,2,10,1,1024
272669,3,55,60,4,2,1,1,1024
272656,3,55,60,4,2,7,1,1024
272670,3,55,60,4,2,3,1,1024
273371,3,55,60,4,2,5,1,1024
272456,3,55,60,4,1,6,1,128
272454,3,55,60,4,1,9,1,128
272453,3,55,60,4,1,8,1,128
272455,3,55,60,4,1,10,1,128
272457,3,55,60,4,1,1,1,128
272680,3,55,60,4,1,3,1,128
272458,3,55,60,4,1,7,1,128
272459,3,55,60,4,1,20,1,128
272487,3,55,60,4,3,5,1,64
273372,3,55,60,4,3,6,1,64
272486,3,55,60,4,3,1,1,64
272636,3,55,60,4,3,7,1,64
272648,3,55,60,4,3,3,1,64
272617,3,55,60,4,3,10,1,64
272484,3,55,60,4,3,8,1,64
273353,3,55,60,4,3,9,1,64
272759,4,60,65,4,2,7,1,1024
272758,4,60,65,4,2,3,1,1024
272776,4,60,65,4,3,7,1,4
272777,4,60,65,4,3,3,1,4
272784,4,60,65,4,4,7,1,2
272785,4,60,65,4,4,3,1,2
272803,4,60,65,4,1,7,1,256
272804,4,60,65,4,1,3,1,256
273401,4,60,65,4,2,7,1,1024
273400,4,60,65,4,2,3,1,1024
274189,4,60,65,4,3,7,1,64
274190,4,60,65,4,3,3,1,64
272766,4,60,65,4,2,3,1,8
272765,4,60,65,4,2,7,1,8
274212,4,60,65,4,3,7,1,64
274213,4,60,65,4,3,3,1,64
273333,4,60,65,4,4,7,1,2
273334,4,60,65,4,4,3,1,2
273393,4,60,65,4,2,7,1,1024
273392,4,60,65,4,2,3,1,1024
273423,4,60,65,4,1,3,1,16
273422,4,60,65,4,1,7,1,16
272788,4,60,65,4,4,7,1,1
272789,4,60,65,4,4,3,1,1
274204,4,60,65,4,3,7,1,64
274205,4,60,65,4,3,3,1,64
272751,4,60,65,4,1,7,1,128
272753,4,60,65,4,1,3,1,128
272820,4,60,65,4,1,3,1,16
272819,4,60,65,4,1,7,1,16
274969,3,55,60,4,,2,1
273443,3,55,60,4,1,8,1,16
273449,3,55,60,4,1,6,1,16
273444,3,55,60,4,1,9,1,16
273445,3,55,60,4,1,10,1,16
272677,3,55,60,4,1,1,1,16
273447,3,55,60,4,1,7,1,16
272678,3,55,60,4,1,3,1,16
273448,3,55,60,4,1,20,1,16
272479,3,55,60,4,4,5,1,1
272477,3,55,60,4,4,8,1,1
272579,3,55,60,4,4,9,1,1
273324,3,55,60,4,4,6,1,1
272478,3,55,60,4,4,10,1,1
272480,3,55,60,4,4,1,1,1
272481,3,55,60,4,4,7,1,1
272637,3,55,60,4,4,3,1,1
272716,3,55,60,4,4,8,1,1
272739,3,55,60,4,4,5,1,1
272717,3,55,60,4,4,10,1,1
273325,3,55,60,4,4,6,1,1
272738,3,55,60,4,4,1,1,1
272740,3,55,60,4,4,7,1,1
272741,3,55,60,4,4,3,1,1
272828,3,55,60,4,4,9,1,1
273357,3,55,60,4,3,5,1,64
273362,3,55,60,4,3,6,1,64
273356,3,55,60,4,3,1,1,64
273359,3,55,60,4,3,7,1,64
273360,3,55,60,4,3,3,1,64
273358,3,55,60,4,3,10,1,64
273355,3,55,60,4,3,8,1,64
273361,3,55,60,4,3,9,1,64
272568,3,55,60,4,1,8,1,16
272562,3,55,60,4,1,1,1,16
272567,3,55,60,4,1,9,1,16
272569,3,55,60,4,1,10,1,16
272566,3,55,60,4,1,6,1,16
272565,3,55,60,4,1,3,1,16
272563,3,55,60,4,1,7,1,16
272564,3,55,60,4,1,20,1,16
274229,3,55,60,4,4,9,1,2
274230,3,55,60,4,4,5,1,2
274228,3,55,60,4,4,6,1,2
274227,3,55,60,4,4,10,1,2
274231,3,55,60,4,4,1,1,2
274232,3,55,60,4,4,7,1,2
274226,3,55,60,4,4,8,1,2
274233,3,55,60,4,4,3,1,2
274179,3,55,60,4,3,5,1,64
274225,3,55,60,4,3,6,1,64
274178,3,55,60,4,3,1,1,64
274195,3,55,60,4,3,7,1,64
274197,3,55,60,4,3,3,1,64
274193,3,55,60,4,3,10,1,64
274176,3,55,60,4,3,8,1,64
274215,3,55,60,4,3,9,1,64
274968,3,55,60,4,,2,1
272589,3,55,60,4,1,16,1
272699,3,55,60,4,1,16,1
272578,3,55,60,4,1,16,1
272698,3,55,60,4,1,16,1
272465,3,55,60,4,2,9,1,8
272468,3,55,60,4,2,6,1,8
272473,3,55,60,4,2,5,1,8
272474,3,55,60,4,2,1,1,8
272476,3,55,60,4,2,7,1,8
272475,3,55,60,4,2,3,1,8
272467,3,55,60,4,2,10,1,8
272608,3,55,60,4,2,8,1,8
272701,3,55,60,4,1,8,1,128
272725,3,55,60,4,1,1,1,128
272702,3,55,60,4,1,9,1,128
272703,3,55,60,4,1,10,1,128
272723,3,55,60,4,1,7,1,128
272722,3,55,60,4,1,20,1,128
272700,3,55,60,4,1,6,1,128
272724,3,55,60,4,1,3,1,128
273450,3,55,60,4,1,9,1,16
272619,3,55,60,4,1,10,1,16
272649,3,55,60,4,1,1,1,16
272663,3,55,60,4,1,7,1,16
272650,3,55,60,4,1,3,1,16
275437,3,55,60,4,1,6,1,16
272634,3,55,60,4,1,20,1,16
272611,3,55,60,4,1,8,1,16
272817,3,55,60,4,1,3,1,16
272810,3,55,60,4,1,8,1,16
272813,3,55,60,4,1,6,1,16
272811,3,55,60,4,1,9,1,16
272814,3,55,60,4,1,1,1,16
272812,3,55,60,4,1,10,1,16
272815,3,55,60,4,1,7,1,16
272816,3,55,60,4,1,20,1,16
272530,4,60,65,4,3,5,1,4
272531,4,60,65,4,3,1,1,4
272514,4,60,65,4,2,5,1,1024
272515,4,60,65,4,2,1,1,1024
272559,4,60,65,4,1,1,1,256
272560,4,60,65,4,1,20,1,256
273413,4,60,65,4,2,5,1,1024
273414,4,60,65,4,2,1,1,1024
274252,4,60,65,4,4,5,1,2
274253,4,60,65,4,4,1,1,2
272542,4,60,65,4,3,5,1,64
272543,4,60,65,4,3,1,1,64
272498,4,60,65,4,1,1,1,128
272500,4,60,65,4,1,20,1,128
273340,4,60,65,4,3,5,1,64
273341,4,60,65,4,3,1,1,64
272506,4,60,65,4,4,5,1,1
272507,4,60,65,4,4,1,1,1
273348,4,60,65,4,3,5,1,64
273349,4,60,65,4,3,1,1,64
272575,4,60,65,4,1,1,1,16
272576,4,60,65,4,1,20,1,16
274238,4,60,65,4,4,5,1,2
274239,4,60,65,4,4,1,1,2
272528,4,60,65,4,2,5,1,8
272526,4,60,65,4,2,1,1,8
273434,4,60,65,4,1,1,1,16
273435,4,60,65,4,1,20,1,16
273405,4,60,65,4,2,5,1,1024
273406,4,60,65,4,2,1,1,1024
273381,3,55,60,4,2,9,1,1024
273384,3,55,60,4,2,5,1,1024
273382,3,55,60,4,2,10,1,1024
273386,3,55,60,4,2,1,1,1024
273385,3,55,60,4,2,7,1,1024
273387,3,55,60,4,2,3,1,1024
273383,3,55,60,4,2,8,1,1024
273388,3,55,60,4,2,6,1,1024
221316,1,,55,4,,4,1
226678,4,1,60,15,,,1
23024,1,,1,12,,,1
278078,1,,1,12,,,4
281040,1,,1,15,4,,1,,,,20
239092,1,1,1,12,,,5
19782,3,60,60,15,,,1,1
19787,3,60,60,15,,,1,128
21213,2,40,40,15,3,,,,,,20
11570,1,,1,12,,,1
11569,1,,1,12,,,1
19377,4,60,83,4,,2,1
275718,1,,1,12,,,4,,,,20
273304,1,,1,12,,,4,,,,12
257879,1,,10,4,2,5,1
252670,1,,1,12,,,4,,,,10
14674,2,50,55,4,2,6,2
12105,2,,60,4,3,7,1
5808,1,,1,12,,,4,,,,20
15005,1,4,9,4,2,9
19767,1,,60,7,6,,,,,,20
19687,3,60,65,4,2,9,2
19686,3,60,65,4,2,10,2
19685,3,60,65,4,2,5,2
15003,1,3,8,4,2,6
15004,1,4,9,4,2,8
15006,1,4,9,4,6,14
15007,1,3,8,4,1,16
19724,4,,1,12,,,1,28
19717,4,,1,12,,,1,73
19716,4,,1,12,,,1,134
19719,4,,1,12,,,1,73
22637,3,58,60,15,,,1
19723,4,,1,12,,,1,385
19720,4,,1,12,,,1,1296
19721,4,,1,12,,,1,134
19718,4,,1,12,,,1,1296
19722,4,,1,12,,,1,1090
211534,1,1,1,,8,,1,16
15008,1,5,10,4,2,10
19768,1,,60,7,6,,,,,,20
13825,,52,57,2,3,26
12449,1,,5,2,2,15,1
4924,1,,5,2,4,21,1
211269,1,26,1,12,,,1
276203,3,40,45,2,6,17,1
4925,1,,5,2,15,13,1
4923,1,,5,2,,21,1
277957,1,,1,12,,,4
153,,1,1,4,2,7
6135,,1,1,4,2,7
154,1,,1,4,,4
6134,1,,1,4,,4
5367,,,1,15,,,,,,,5
5778,1,,5,2,10,17,1
286275,,,1,15,,,,,,,20
4092,,,1,15,,,,,,,5
9316,1,,1,12,,,4
23250,1,,1,15,,,4
11194,2,,57,4,3,5,1
5743,2,35,40,4,,11,2
11140,1,,1,13,,,1
18335,3,,1,12,,,,,,,20
253889,3,12,17,4,1,8,1
253949,3,20,25,4,1,1,1
5938,1,,1,12,,,4,,,,20
279385,1,,1,12,,,4,,,,10
19613,4,,65,4,,2,1,1024
268990,1,,1,12,,,4
274414,1,,1,12,,,4
213735,3,,1,12,,,1
253913,3,15,20,4,1,10,1
253961,3,22,27,4,1,5,1
249428,2,,45,7,6,,,,,,20
249427,2,,25,7,6,,,,,,20
253987,3,25,30,4,1,7,1
267414,1,,1,12,,,4,,,,20
278404,1,,1,12,,,4
221359,1,,50,12,,,4,,,,5
260624,1,35,45,,5,,,,,,20
279472,1,,30,12,,,4,,,,5
4588,,,1,15,,,,,,,5
253925,3,17,22,4,1,6,1
249429,2,,60,7,6,,,,,,20
252606,4,56,61,4,3,7,2
265140,1,,1,12,,,4,,,,20
7267,1,,1,12,,,4,,,,20
3839,1,,1,12,,,4
208158,1,,1,15,,,1
18969,1,40,40,12,,,1
12367,1,,1,12,,,4,,,,20
15196,1,,20,4,,19,1
272694,1,,20,4,,19,1
5309,2,,20,2,3,26,1
202256,2,,12,2,3,26,1,8
266888,1,,1,12,,,4,,,,20
281299,2,,49,4,2,5,1
270102,2,,51,4,2,9,1
10022,1,,1,12,,,4
205953,2,1,25,,8,,1,16,,,,,431663
211530,2,1,25,,8,,1,16,,,,,425213
205943,1,1,1,,8,,,,,,,,402852
205947,2,1,10,,8,,1,16,,,,,402852
205932,2,1,10,,8,,1,16,,,,,402849
211490,2,1,25,,8,,1,16,,,,,402859
221980,2,1,50,,8,,1,16,,,,,402864
213142,2,1,40,,8,,1,16,,,,,425314
211531,2,1,25,,8,,1,16,,,,,415997
221981,2,1,50,,8,,1,16,,,,,431669
213140,2,1,40,,8,,1,16,,,,,425309
221979,2,1,50,,8,,1,16,,,,,415991
272402,4,60,60,4,3,6,1,64
19789,3,60,60,15,,,1,16
4702,1,,1,12,,,4,,,,20
281304,2,,31,4,,11,1
3986,,43,48,4,6,14
270105,2,,50,4,4,9,1
19514,3,58,63,4,,11,1
19515,3,38,43,4,,11,1
19516,3,48,53,4,,11,1
19517,3,28,33,4,,11,1
20439,3,18,23,4,,11,1
250505,3,17,22,4,3,8,1
250515,3,12,17,4,3,6,1
250500,3,25,30,4,3,1,1
250495,3,20,25,4,3,7,1
250490,3,15,20,4,3,5,1
250510,3,15,20,4,3,10,1
250530,3,20,25,4,3,1,1
250525,3,25,30,4,3,7,1
250520,3,22,27,4,3,5,1
19554,3,58,63,2,7,13,1
19555,3,48,53,2,7,13,1
19556,3,38,43,2,7,13,1
19557,3,28,33,2,7,13,1
20440,3,18,23,2,7,13,1
209057,1,1,1,,8,,1,384
240845,1,1,1,12,,,4
241169,1,1,1,12,,,4
5096,1,,1,12,,,4,,,,20
238637,1,55,65,,8,,,,,,20
777,,,1,15,,,,,,,10
252459,3,30,35,4,2,6,1
252468,3,47,52,4,2,8,1
252539,3,45,50,4,2,9,1
252547,3,50,55,4,2,10,1
252524,3,35,40,4,2,10,1
252465,3,40,45,4,2,8,1
252534,3,42,47,4,2,3,1
252473,3,50,55,4,2,6,1
20403,2,,60,15,,,1
5605,1,,10,2,15,13,1
212552,2,1,40,,8,,1,16,,,,,431663
264361,1,,1,12,,,4,,,,10
281271,2,,10,4,2,9,1
4743,2,,50,4,,2,1
223330,2,,50,12,,,1
223331,2,,50,12,,,1
3911,1,,1,12,,,4,,,,20
229056,,,1,15,,,,,,,20
20400,2,,1,1,,18,1
275669,2,,59,4,2,10,1
8429,,,1,15,,,,,,,10
19813,2,,1,12,,,,1
19814,2,,1,12,,,,8
19815,2,,1,12,,,,2
19816,2,,1,12,,,,4
19817,2,,1,12,,,,64
19818,2,,1,12,,,,128
19819,2,,1,12,,,,256
19820,2,,1,12,,,,16
19821,2,,1,12,,,,1024
252030,1,5,15,,5,,,,,,20
3900,1,,1,12,,,4,,,,20
19382,4,60,83,4,,11,1
6286,1,,1,12,,,4
205020,1,,10,15,,,1
12236,1,,1,12,,,4,,,,20
13462,1,47,57,,1,,,,,,5
223912,2,25,57,,8,,1,,,,5
275648,2,,59,2,10,17,1
7083,1,,1,12,,,4
272448,1,,1,12,,,4
12906,1,,1,12,,,4
22282,1,,1,4,,20,1
4342,1,,50,7,11,,,,,,20
19712,3,58,61,12,,,,,,,250
8831,1,,42,7,9,,,,,,20
13323,3,40,40,15,5,,3,,,1,,,17455
17308,1,,5,,8
17307,1,,5,,8,,,,,,10
21575,1,,1,15,3,,,,,,20
265840,4,60,60,15,5,,3,,,1,,,1277336
18791,4,60,60,15,5,,3,,,1,,,23246
227366,4,,55,15,,,1
227341,4,,55,15,,,1
227388,4,,55,15,,,1
250217,,1,1,2,,13
277958,1,,1,12,,,4,,,,8
277959,1,,1,12,,,4,,,,10
20024,1,,1,12,,,4,,,,10
2855,1,,1,12,,,4,,,,20
22444,1,,1,15,,,4,,,,10
3262,1,1,3,2,4,21
227937,1,,50,12,,,4,,,,,175
6210,1,,1,13
6208,1,,1,13
6209,1,,1,13
6207,1,,1,13
16035,1,,60,4,4,1
16037,1,,60,4,,7
16036,1,,60,4,,5
16038,1,,60,4,4,3
16030,1,,60,4,4,8
16027,1,,60,4,4,5
16034,1,,60,4,,16
16029,1,,60,4,4,10
16026,1,,60,4,4,1
16028,1,,60,4,4,7
16031,1,,60,4,4,3
16033,1,,60,4,4,9
11473,1,,1,12,,,4
255656,2,1,1,12,,,4
255657,2,1,1,12,,,4
10709,2,,55,4,,23,1
267362,1,,1,12,,,4
3218,1,,1,12,,,4,,,,20
277210,3,,25,4,,11,1,8
249391,2,,25,7,7,,,,,,20
20928,4,,1,12,,,1,29
20932,4,,1,12,,,1,1474
20936,4,,1,12,,,1,401,,,250
20888,3,,1,12,,,1,284
20937,4,,1,12,,,1,401,,,250
20887,4,,1,12,,,1,1102,,,250
21602,4,60,81,4,2,9,1
20883,4,,1,12,,,1,401,,,250
21229,1,,60,15,,,1,,,,50
20884,3,,1,12,,,1,1219
20885,3,,1,12,,,1,153
20890,4,,1,12,,,1,1424
20889,3,,1,12,,,1,1350
20886,4,,1,12,,,1,79
854,1,11,16,2,10,17
13247,2,,60,15,,,1
238960,1,1,1,12,,,4
15847,1,,1,12,,,4
18821,4,60,67,4,,11,1
288927,4,1,10,4,,11,1
257346,2,,13,2,15,13,1
8217,2,40,45,11,2,18
269777,1,1,1,12,,,1
5008,2,31,36,4,,11,2
276888,2,1,24,2,15,21,1
3453,1,,12,4,1,9,1
274740,2,20,25,4,1,16,1
248930,1,,1,12,,,4
11888,2,,50,4,1,10,1
3605,2,,25,11,2,18,1
8410,1,,1,,8,,1
263415,1,,1,12,,,4
251780,1,,1,12,,,4
280797,1,,20,15,2,,,,,,,,10712
280801,1,,20,15,2,,,,,,,,1309752
8497,1,,20,15,2,,,,,,,,10711
719,1,,5,4,1,10,1
208180,1,1,1,,8,,,4,,,20
3300,,,5,15,,,,,,,5
17355,1,,1,12,,,4
15881,1,,1,12,,,4
15878,1,,1,12,,,4
12416,2,47,52,4,3,6,2
12419,2,53,58,4,3,8,2
227369,4,,55,15,,,1
12415,2,49,54,4,3,5,2
12417,2,54,59,4,3,1,2
254047,3,40,45,4,1,6,1
12418,2,52,57,4,3,10,2
254105,3,50,55,4,1,10,1
227344,4,,55,15,,,1
254031,3,35,40,4,1,10,1
227391,4,,55,15,,,1
12420,2,56,61,4,3,7,2
4032,1,45,50,4,,12,,16
254117,3,50,55,4,1,8,1
4545,2,,40,4,1,9,1
254011,3,30,35,4,1,8,1
249453,3,45,50,2,10,17,1
254091,3,47,52,4,1,6,1
21033,1,45,55,,5,,,,,,20
5433,,,1,15,,,,,,,5
19577,4,,65,4,,2,1,1
256038,,60,66,2,13,21,1
280604,3,1,40,2,5,17,1
5631,1,4,14,,1,,,1025,,,5
18947,1,,1,12,,,4,,,,20
7513,3,,40,2,19,26,1,128
260166,2,,52,2,5,17,1
1372,,1,3,4,1,16
1369,,1,5,4,2,6
1367,,1,3,4,2,8
1370,,1,4,4,2,9
1368,,1,4,4,2,10
1366,,1,2,4,2,7
1364,,1,5,4,2,5
18590,1,,1,12,,,4,,,,30
250073,1,25,35,,5,,,,,,20
189426,1,,1,15
272095,4,60,65,4,4,10,1
272096,4,50,55,4,4,10,1
272097,4,60,65,4,1,10,1
272098,4,50,55,4,1,10,1
2496,1,3,8,2,7,21
275716,1,,1,12,,,4
275713,1,,1,12,,,4
275717,1,,1,12,,,4
10407,1,16,21,4,3,3
5591,1,,11,4,1,16,1
5095,1,5,15,,5,,,,,,20
208855,1,1,1,,8,,1,1024
15975,2,26,31,4,,23,2
4906,1,,7,4,2,8,1
256039,,60,66,2,13,22,1
22707,4,,80,4,,11,1
11853,2,,18,4,2,8,1
5388,1,,1,12,,,4
10549,2,,12,4,1,7,1
225943,1,,1,15,,,1
272397,4,60,60,4,3,6,1,4
257275,1,,5,4,1,16,1
21029,1,,1,12,,,4
3685,1,,22,7,8,,,,,,20
12184,1,,30,7,8,,,,,,20
5062,1,,1,12,,,4,,,,20
4513,1,,1,12,,,4,,,,20
4461,1,,30,7,6,,,,,,10
4456,2,28,33,4,2,6,2
4455,2,28,33,4,2,5,2
4119,2,,43,4,2,5,1
5342,1,,18,,5,,,,,,10
250076,1,35,45,,5,,,,,,20
1623,1,,35,1,,18
4526,1,,1,12,,,4
3493,2,,30,2,2,15,1
3566,2,,29,4,2,5,1
270039,2,,29,4,2,3,1
270010,2,,20,4,3,9,1
281267,2,,8,4,3,7,1
5391,1,,1,12,,,4
11466,1,,1,12,,,4
23015,1,,1,15,3,,1,,,,,,28740
17117,1,,1,12,,,4
6478,2,,23,4,1,8,1
274742,2,20,25,4,2,9,1
286315,,,1,15,,,,,,,20
6281,1,,1,12,,,4,,,,20
6147,2,7,12,4,2,6,2
2477,1,,1,12,,,4,,,,20
11509,1,,1,12,,,4,,,,5
3405,1,,1,12,,,4
277257,3,,29,4,6,14,1
281046,1,,1,12,,,4
21520,4,60,76,2,7,13,1
22378,3,,65,2,7,13,1
4608,1,35,45,,5,,,,,,20
6291,1,1,5,7,8,,,,,,20
6308,1,15,25,7,8,,,,,,20
13754,1,35,45,7,8,,,,,,20
21153,1,30,40,7,8,,,,,,20
6317,1,5,15,7,8,,,,,,20
6289,1,5,15,7,8,,,,,,20
8365,1,25,35,7,8,,,,,,20
13759,1,35,45,7,8,,,,,,20
13890,1,,55,12,,,,,,,20
6361,1,5,15,7,8,,,,,,20
13758,1,35,45,7,8,,,,,,20
6362,1,25,35,7,8,,,,,,20
21071,1,10,20,7,8,,,,,,20
6303,1,1,5,7,8,,,,,,20
8959,1,45,55,7,8,,,,,,20
4603,1,35,45,7,8,,,,,,20
13756,1,35,45,7,8,,,,,,20
13760,1,35,45,7,8,,,,,,20
13889,1,45,55,7,8,,,,,,20
13755,1,35,45,,5,,,,,,20
1795,,19,24,4,2,6
1796,,20,25,4,2,8
1797,,16,21,4,2,9
1798,,17,22,4,1,16
1799,,18,23,4,2,10
1800,,19,24,4,2,7
1801,,20,25,4,2,3
1802,,16,21,4,2,5
3030,1,25,30,6,2,24,,,,,200
12990,3,18,23,2,,13,2
5829,,,1,15,,,,,,,5
5793,1,,1,12,,,4
5792,1,,1,12,,,4
17747,1,40,50,,8,,,,,,5
5093,1,16,21,2,15,13,1
5094,1,19,24,4,6,14,1
280103,1,1,1,12,,,4,,,,10
281309,2,,30,4,2,7,1
19699,2,,1,12,,,,,,,250
6726,2,,41,4,1,6,1
6727,2,,41,4,2,10,1
279950,1,,4,,8,,,,202,20,20
6652,1,,1,12,,,4
4941,1,,10,,8,,1,,,,20
268573,1,,1,12,,,4
270096,2,,46,4,4,5,1
13517,1,,50,9,6,,1,,171,275,,,17632
13949,1,,55,9,5,,,,185,275,,,18247
4609,1,,35,9,5,,1,,185,175,,,4094
250175,1,1,1,9,5,,1,,185,275,,,1250144
250182,1,1,1,9,5,,1,,185,175,,,1250151
250178,1,1,1,9,5,,1,,185,275,,,1250147
2889,1,,8,9,5,,,,185,25,,,2795
3734,1,,25,9,5,,1,,185,110,,,3397
3679,1,,15,9,5,,,,185,60,,,3371
250188,1,1,1,9,5,,1,,185,75,,,1250157
6325,1,,5,9,5,,,,185,1,,,7751
274972,1,,50,9,5,,1,,185,200,,,1295805
6330,1,,25,9,5,,,,185,100,,,7755
249888,1,1,1,9,5,,1,,185,180,,,1249966
12232,1,,35,9,5,,1,,185,175,,,15863
250995,1,1,1,9,6,,1,,171,265,,,1251749
5528,1,,20,9,5,,,,185,90,,,6501
250189,1,1,1,9,5,,1,,185,275,,,1250158
250368,1,1,1,9,6,,,,171,145,,,1250781
2698,1,,15,9,5,,,,185,85,,,2545
13940,1,,45,9,5,,,,185,225,,,18239
12226,1,,5,9,5,,,,185,1,,,15935
5488,1,,20,9,5,,,,185,100,,,6418
3681,1,,25,9,5,,,,185,120,,,3373
3678,1,,15,9,5,,,,185,80,,,3370
3682,1,,25,9,5,,,,185,130,,,3376
232437,1,,55,9,5,,,,185,300,,,470359
5487,1,,20,9,5,,,,185,90,,,6417
21025,4,,60,9,5,,,,185,300,,,25659
236754,2,,12,9,6,,1,,171,250,,,1244421
12239,1,,40,9,5,,,,185,200,,,15906
250997,1,1,1,9,6,,1,,171,245,,,1251751
9297,2,,48,9,6,,,,171,240,,,11468
17201,1,,10,9,5,,,,185,35,,,21144
13481,2,,55,9,6,,,,171,275,,,17557
210709,2,,25,9,6,,,,171,90,,,426607
250364,1,1,1,9,6,,1,,171,275,,,1250777
3832,2,,39,9,6,,,,171,195,,,3453
250386,1,1,1,9,6,,1,,171,275,,,1250799
250370,1,1,1,9,6,,,,171,150,,,1250783
17709,1,,38,9,6,,,,171,190,,,21923
6663,2,,18,9,6,,,,171,90,,,8240
9298,2,,49,9,6,,,,171,245,,,11472
21547,2,,50,9,6,,,,171,250,,,26277
250371,1,1,1,9,6,,1,,171,200,,,1250784
250383,1,1,1,9,6,,1,,171,165,,,1250796
250389,1,1,1,9,6,,,,171,135,,,1250802
3396,2,,28,9,6,,,,171,140,,,2333
3830,1,,35,9,6,,,,171,175,,,3450
250388,1,1,1,9,6,,1,,171,95,,,1250801
250381,1,1,1,9,6,,1,,171,65,,,1250794
2553,2,,12,9,6,,,,171,50,,,3230
250380,1,1,1,9,6,,,,171,15,,,1250793
250379,1,1,1,9,6,,1,,171,285,,,1250792
6211,1,,30,9,6,,,,171,150,,,3188
250374,1,1,1,9,6,,1,,171,275,,,1250787
9301,2,,50,9,6,,,,171,250,,,11476
250382,1,1,1,9,6,,,,171,115,,,1250795
250385,1,1,1,9,6,,,,171,150,,,1250798
13478,1,,53,9,6,,,,171,265,,,17554
250387,1,1,1,9,6,,1,,171,300,,,1250800
13491,2,,56,9,6,,,,171,280,,,17571
250373,1,1,1,9,6,,1,,171,280,,,1250786
250365,1,1,1,9,6,,1,,171,250,,,1250778
13479,2,,54,9,6,,,,171,270,,,17555
250384,1,1,1,9,6,,1,,171,275,,,1250797
250372,1,1,1,9,6,,1,,171,285,,,1250785
238646,1,1,1,9,5,,1,,185,250,,,1225759
13941,1,,45,9,5,,,,185,225,,,18241
5485,1,,15,9,5,,,,185,50,,,6415
6055,1,,33,9,6,,1,,171,165,,,7257
250177,1,1,1,9,5,,1,,185,275,,,1250146
13522,2,,60,9,6,,,,171,300,,,17638
13520,2,,60,9,6,,,,171,300,,,17636
274277,4,1,1,9,6,,1,,171,300,,,1293559
274278,4,1,1,9,6,,1,,171,300,,,1293560
274279,4,1,1,9,6,,1,,171,300,,,1293561
274280,4,1,1,9,6,,1,,171,300,,,1293562
13518,2,,60,9,6,,,,171,300,,,17634
13521,2,,60,9,6,,,,171,300,,,17637
13519,2,,60,9,6,,,,171,300,,,17635
5642,1,,30,9,6,,,,171,150,,,6624
250984,1,1,1,9,6,,1,,171,140,,,1251737
14634,2,,40,9,6,,1,,171,200,,,3454
6056,1,,38,9,6,,1,,171,190,,,7258
9302,1,,49,9,6,,1,,171,245,,,11473
6039,1,,35,9,5,,,,185,175,,,7213
250186,1,1,1,9,5,,1,,185,175,,,1250155
9296,2,,48,9,6,,,,171,240,,,11466
17200,1,,5,9,5,,,,185,1,,,21143
10644,1,,42,9,6,,,,171,210,,,11456
3683,1,,25,9,5,,,,185,110,,,3377
2697,1,,15,9,5,,,,185,50,,,2542
238650,1,1,1,9,5,,1,,185,280,,,1225763
5643,1,,35,9,6,,,,171,175,,,6618
13493,2,,57,9,6,,,,171,285,,,17573
13497,2,,58,9,6,,,,171,290,,,17577
250369,1,1,1,9,6,,1,,171,195,,,1250782
20012,1,,55,9,6,,1,,171,275,,,24366
13494,2,,58,9,6,,,,171,290,,,17574
250985,2,1,1,9,6,,1,,171,190,,,1251738
13495,2,,58,9,6,,,,171,290,,,17575
13500,2,,58,9,6,,,,171,290,,,17579
250377,1,1,1,9,6,,1,,171,175,,,1250790
250991,1,1,1,9,6,,1,,171,180,,,1251744
13496,2,,58,9,6,,,,171,290,,,17576
13499,2,,58,9,6,,,,171,290,,,17578
250979,2,1,1,9,6,,1,,171,185,,,1251732
13490,2,,56,9,6,,,,171,280,,,17570
13942,1,,48,9,5,,,,185,240,,,18240
20075,1,,30,9,5,,,,185,150,,,24418
12240,1,,40,9,5,,1,,185,200,,,15910
6053,1,,20,9,6,,1,,171,100,,,7255
3735,1,,25,9,5,,1,,185,125,,,3398
13943,1,,48,9,5,,,,185,240,,,18242
12229,1,,35,9,5,,1,,185,175,,,15856
5657,1,,24,9,,,,,40,120,,,6651
215433,3,,40,9,6,,1,,171,200,,,435969
9295,2,,47,9,6,,,,171,235,,,11464
12231,1,,35,9,5,,1,,185,175,,,15861
5482,1,,5,9,5,,,,185,10,,,6412
5489,1,,25,9,5,,1,,185,110,,,6419
12227,1,,25,9,5,,1,,185,125,,,15853
217399,2,,40,9,6,,1,,171,190,,,439960
250378,1,1,1,9,6,,1,,171,120,,,1250791
250367,1,1,1,9,6,,1,,171,95,,,1250780
250983,1,1,1,9,6,,,,171,90,,,1251736
250376,1,1,1,9,6,,1,,171,75,,,1250789
250989,1,1,1,9,6,,,,171,80,,,1251742
250977,1,1,1,9,6,,,,171,85,,,1251730
4624,1,,43,9,6,,,,171,215,,,4942
3395,2,,50,9,6,,,,171,250,,,3175
20013,1,,57,9,6,,1,,171,285,,,24367
13947,1,,55,9,5,,,,185,275,,,18245
6329,1,,15,9,5,,,,185,50,,,7754
6328,1,,15,9,5,,,,185,50,,,7753
20011,1,,55,9,6,,1,,171,275,,,24365
9293,2,,42,9,6,,,,171,210,,,11453
241651,2,,10,9,6,,1,,171,250,,,1231583
250987,1,1,1,9,6,,1,,171,290,,,1251740
13501,2,,59,9,6,,1,,171,295,,,17580
250993,1,1,1,9,6,,1,,171,280,,,1251747
18257,3,,60,9,6,,,,171,300,,,22732
250981,1,1,1,9,6,,1,,171,285,,,1251734
20014,1,,58,9,6,,1,,171,290,,,24368
250990,1,1,1,9,6,,1,,171,130,,,1251743
13948,1,,55,9,5,,,,185,275,,,18246
13476,2,,51,9,6,,,,171,255,,,17552
215163,4,,45,9,6,,1,,171,225,,,435971
250366,1,1,1,9,6,,,,171,45,,,1250779
4597,2,,10,9,6,,1,,171,50,,,4508
250982,1,1,1,9,6,,,,171,40,,,1251735
250375,1,1,1,9,6,,,,171,25,,,1250788
3393,1,,22,9,6,,,,171,110,,,3172
250988,1,1,1,9,6,,,,171,30,,,1251741
250976,1,1,1,9,6,,,,171,35,,,1251729
17062,1,,30,9,5,,,,185,175,,,20916
16110,1,,45,9,5,,,,185,225,,,15933
249887,1,1,1,9,5,,1,,185,125,,,1249965
3680,1,,25,9,5,,,,185,90,,,3372
12233,1,,35,9,5,,1,,185,175,,,15865
6057,1,,38,9,6,,1,,171,190,,,7259
13945,1,,50,9,5,,,,185,250,,,18243
249879,1,1,1,9,5,,1,,185,25,,,1249957
9303,1,,45,9,6,,,,171,225,,,11459
263513,1,,15,9,5,,,,185,35,,,1270635
274977,1,,1,9,5,,1,,185,185,,,1295834
286153,1,,45,9,5,,1,,185,225,,,1319313
13946,1,,50,9,5,,,,185,250,,,18244
250999,1,1,1,9,6,,1,,171,280,,,1251753
9300,1,,50,9,6,,1,,171,250,,,11477
250998,1,1,1,9,6,,1,,171,280,,,1251752
3394,1,,24,9,6,,,,171,120,,,3174
250363,1,1,1,9,6,,,,171,195,,,1250776
250994,1,1,1,9,6,,1,,171,275,,,1251748
250183,1,1,1,9,5,,1,,185,275,,,1250152
238645,1,1,1,9,5,,1,,185,250,,,1225758
13492,2,,57,9,6,,,,171,285,,,17572
5640,1,,14,9,6,,,,171,60,,,6617
250181,1,1,1,9,5,,1,,185,180,,,1250150
6368,1,,15,9,5,,,,185,50,,,7827
250184,1,1,1,9,5,,1,,185,225,,,1250153
2699,1,,20,9,5,,,,185,100,,,2547
12228,1,,35,9,5,,1,,185,175,,,15855
5484,1,,10,9,5,,,,185,35,,,6414
6369,1,,30,9,5,,,,185,175,,,7828
249881,1,1,1,9,5,,1,,185,125,,,1249959
249880,1,1,1,9,5,,1,,185,100,,,1249958
18267,2,,55,9,5,,1,,185,275,,,22761
249884,1,1,1,9,5,,1,,185,250,,,1249962
21219,1,,35,9,5,,,,185,175,,,25954
6661,2,,18,9,5,,,,185,85,,,8238
250173,1,1,1,9,5,,1,,185,225,,,1250142
250176,1,1,1,9,5,,1,,185,275,,,1250145
251526,2,,18,9,5,,,,185,85,,,1252566
5483,1,,8,9,5,,,,185,20,,,6413
2701,1,,25,9,5,,,,185,100,,,2549
6068,1,,33,9,6,,1,,171,165,,,3449
6054,1,,27,9,6,,1,,171,135,,,7256
263511,1,,15,9,5,,,,185,25,,,1270633
249886,1,1,1,9,5,,1,,185,100,,,1249964
6326,1,,5,9,5,,,,185,1,,,7752
6892,1,,13,9,5,,,,185,40,,,8607
232443,1,,45,9,5,,,,185,300,,,470370
21099,1,,15,9,5,,,,185,80,,,25704
250174,1,1,1,9,5,,1,,185,275,,,1250143
3737,1,,30,9,5,,,,185,175,,,3400
238649,1,1,1,9,5,,1,,185,280,,,1225762
250978,1,1,1,9,6,,1,,171,135,,,1251731
16111,1,,45,9,5,,,,185,225,,,15915
249889,1,1,1,9,5,,1,,185,200,,,1249967
13939,1,,45,9,5,,,,185,225,,,18238
250179,1,1,1,9,5,,1,,185,275,,,1250148
5486,1,,15,9,5,,,,185,50,,,6416
2700,1,,20,9,5,,,,185,110,,,2548
249883,1,1,1,9,5,,1,,185,200,,,1249961
238647,1,1,1,9,5,,1,,185,250,,,1225760
250986,1,1,1,9,6,,,,171,240,,,1251739
13477,1,,52,9,6,,,,171,260,,,17553
250992,1,1,1,9,6,,,,171,230,,,1251745
250980,1,1,1,9,6,,,,171,235,,,1251733
274415,1,1,1,9,5,,1,,185,275,,,1294014
2555,2,,15,9,6,,,,171,60,,,2335
250180,1,1,1,9,5,,1,,185,275,,,1250149
3736,1,,30,9,5,,,,185,150,,,3399
250187,1,1,1,9,5,,1,,185,25,,,1250156
18046,1,,45,9,5,,,,185,225,,,22480
7678,1,,15,9,5,,,,185,60,,,9513
18160,2,,15,9,5,,1,,185,60,,,9513
13482,2,,55,9,6,,1,,171,275,,,17559
12958,1,,55,9,6,,,,171,275,,,17187
13489,2,,55,9,6,,,,171,275,,,17566
13484,2,,55,9,6,,1,,171,275,,,17561
20761,1,,60,9,6,,1,,171,300,,,25146
13483,2,,55,9,6,,1,,171,275,,,17560
9304,1,,45,9,6,,,,171,225,,,11479
284871,1,,55,9,6,,,,171,275,,,1317279
13488,2,,55,9,6,,,,171,275,,,17565
9305,1,,45,9,6,,1,,171,225,,,11480
13486,2,,55,9,6,,,,171,275,,,17563
13485,2,,55,9,6,,1,,171,275,,,17562
13487,2,,55,9,6,,,,171,275,,,17564
249882,1,1,1,9,5,,1,,185,180,,,1249960
3831,1,,36,9,6,,,,171,180,,,3451
250185,1,1,1,9,5,,1,,185,75,,,1250154
16767,1,,45,9,5,,1,,185,225,,,20626
249885,1,1,1,9,5,,1,,185,25,,,1249963
728,1,,15,9,5,,,,185,75,,,2543
249890,1,1,1,9,5,,1,,185,250,,,1249968
9294,2,,45,9,6,,,,171,225,,,11458
205944,2,1,10,,8,,1,16,,,,,402848
270035,2,,27,4,1,5,1
21648,4,60,76,4,1,8,1
3454,1,,14,4,1,8,1
5547,1,,1,12,,,1
7006,1,,1,12,,,4
3658,1,,1,12,,,4,,,,10
40,1,,1,4,1,8
6122,1,,1,4,1,8
39,,1,1,4,1,7
6121,,1,1,4,1,7
38,1,,1,4,,4
6120,1,,1,4,,4
4992,1,,1,12,,,4
2217,,12,17,4,6,14
13824,,45,55,2,2,15
13324,3,40,40,15,5,,3,,,1,,,17456
752,1,,1,12,,,4,,,,20
7997,,,15,4,2,1,1,520
252032,1,5,15,,5,,,,,,20
22277,1,,1,4,,20,1
19054,1,,20,15,,,,,,,,,23530
15414,1,,60,7,6,,,,,,20
15047,3,56,61,4,3,5,2
252603,4,56,61,4,3,7,2
2604,1,,10,7,11,,,,,,20
9318,1,,20,,8,,,,,,5
288338,1,,20,,8,,,,,,5
5740,1,,20,,8,,,,,,5
280795,1,,30,15,2,,,,,,,,1309736
19707,3,58,61,12,,,,,,,250
21305,1,,1,15,3,,3,,,,,,26541
19224,1,25,35,,5,,,,,,20
2657,1,,15,1,,18
829,1,,1,12,,,4,,,,20
3533,1,1,1,4,2,8
3535,1,1,1,4,2,9
3528,1,1,1,4,2,5
5762,1,,5,1,,18
1019,1,,1,12,,,4,,,,20
2572,2,5,10,4,1,20,2
983,1,,9,4,1,6,1
2575,1,,10,4,,4
6239,2,7,12,4,1,5,2
10051,1,,35,1,,18
10018,2,40,45,4,1,10,2
10033,2,43,48,4,1,1,2
10009,2,38,43,4,1,7,2
10029,2,42,47,4,1,3,2
10007,2,38,43,4,1,5,2
8563,3,40,40,15,5,,3,,,1,,,10873
18153,2,,1,12,,,4
11186,1,,1,12,,,,,,,100
9281,1,,1,12,,,4
21321,3,60,60,15,5,,1,,,,,,26054
5043,1,,5,,8
5042,1,,5,,8,,,,,,10
21576,1,,1,15,3,,,,,,20
3419,1,,20,4,,23
17969,2,,1,15
21138,4,,1,12,,,4
915,1,,1,12,,,4,,,,20
13331,3,40,40,15,5,,3,,,1,,,17462
18248,4,40,40,15,5,,1,,,1,,,22722
8624,1,,10,4,,23
9314,1,,20,,8,,,,,,5
288339,1,,20,,8,,,,,,5
6796,1,,35,4,,4
13899,1,,20,4,,20
7284,2,19,24,4,2,10,2
7287,1,,1,7,6,,,,,,20
34085,1,,1,4,5,20,2
12203,1,,30,7,8,,,,,,20
2909,1,,1,12,,,4,,,,20
5763,1,,15,1,,18
4313,2,15,20,4,1,8,2
9317,1,,20,,8,,,,,,5
4605,1,5,15,,5,,,,,,20
272405,4,60,60,4,4,6,1,2
22430,4,60,86,4,4,8,1
22431,4,60,88,4,4,6,1
22426,4,60,88,4,4,10,1
22428,4,60,88,4,4,1,1
22427,4,60,88,4,4,7,1
22429,4,60,86,4,4,3,1
22425,4,60,92,4,4,5,1
22424,4,60,88,4,4,9,1
4748,1,,1,12,,,4
12955,1,,1,12,,,4
1082,1,5,15,,5,,,,,,20
280181,1,,1,12,,,4,,,,20
281317,2,,51,4,4,8,1
270901,1,,25,12,,,4,,,,20
9622,2,,35,4,,11,1
5950,1,,1,12,,,4
268675,1,,60,12,,,4
15409,1,,50,7,6,,,,,,20
17967,3,,60,7,6,,,,,,20
273879,1,,5,2,2,15,1
3816,,31,36,4,6,14
213373,2,,40,7,7,,1,,,,20
274750,2,40,45,4,4,9,1
9718,3,33,38,2,7,13,2
275645,2,,59,2,6,17,1
23172,1,,55,,5,,1,,,,20
159,1,1,5,,5,,,,,,20
278017,2,1,35,4,,11,1
269682,3,40,40,15,5,,3,,,1,,,1286025
7555,2,40,45,4,,23,2
21609,4,60,81,4,2,6,1
249900,1,,1,15,,,1
3026,1,16,21,2,2,15
3817,,28,33,4,6,14
1754,,21,26,4,3,6
1755,,22,27,4,3,8
1756,,23,28,4,3,9
1757,,24,29,4,1,16
1758,,25,30,4,3,10
1759,,21,26,4,3,7
1760,,22,27,4,3,3
1761,,23,28,4,3,5
2471,1,45,50,4,2,6
2473,1,45,50,4,2,8
2474,1,45,50,4,2,9
3893,1,45,50,4,2,1
2475,1,45,50,4,2,10
2472,1,45,50,4,2,7
2470,1,45,50,4,2,5
2580,2,7,12,4,1,16,2
13918,1,,55,15,,,,,,,,250
4638,2,,45,15,,,,,,,,225
2442,1,22,27,4,6,14
17192,1,19,24,4,6,14
4315,2,19,24,4,1,3,2
8630,1,40,40,15,,,3,,,1,,,10790
18242,4,40,40,15,5,,1,,,1,,,22723
12302,4,60,60,15,5,,3,,,1,,,16056
12327,3,40,40,15,5,,3,,,1,,,16060
8633,1,40,40,15,,,3,,,1,,,10788
8627,1,40,40,15,,,3,,,1
12303,4,60,60,15,5,,3,,,1,,,16055
262766,4,60,1,15,5,,1,,,,,,1301636
12325,3,40,40,15,5,,3,,,1,,,16058
277718,4,60,1,15,5,,1,,,,,,1302661
8632,3,40,40,15,5,,3,,,1,,,10789
8628,1,40,40,15,,,3,,,1,,,10792
274706,3,40,40,15,5,,3,,,1,,,1294897
8631,3,40,40,15,5,,3,,,1,,,8394
8629,3,40,40,15,5,,3,,,1,,,10793
18768,4,60,60,15,5,,3,,,1,,,23220
18766,4,60,60,15,5,,3,,,1,,,23221
18767,4,60,60,15,5,,3,,,1,,,23219
234465,4,60,60,15,,,1,,,,,,1214283
18902,4,60,60,15,5,,3,,,1,,,23338
12326,3,40,40,15,5,,3,,,1,,,16059
13086,4,60,60,15,5,,1,,,,,,17229
271618,1,,1,4,,23,1
19395,4,60,75,4,,12,1
272060,3,48,53,4,,12,1
272062,3,33,38,4,,12,1
5627,2,,20,2,15,13,1
15209,1,,1,12,,,4
11078,1,,1,13,,,,,,,20
3002,1,25,30,4,,12,,16
11936,2,,20,4,1,6,1
2923,1,20,25,4,,12,,16
2919,1,25,30,4,,12,,16
280679,1,,1,12,,,4
3004,1,10,15,4,,12,,16
3003,1,5,10,4,,12,,16
280502,1,,1,12,,,4
3791,1,35,40,4,,12,,16
280680,1,,1,12,,,4
3005,1,15,20,4,,12,,16
3789,1,30,35,4,,12,,16
227375,4,,55,15,,,1
227350,4,,55,15,,,1
227397,4,,55,15,,,1
210968,1,,1,13,,,1,8
18539,1,,1,12,,,4
22201,1,,1,12,,,4
286415,4,,1,12,,,4,2
270103,2,,51,4,3,9,1
7811,1,,1,12,,,4
13562,1,,1,,8,,4
3155,1,,1,12,,,4
5693,1,,1,12,,,1
5692,1,,1,12,,,1
254552,1,,1,12,,,4,,,,20
268505,1,1,1,12,,,1
19953,4,60,65,4,,12,1,4
19954,4,60,65,4,,12,1,8
19940,2,,1,12,,,1
5027,1,,1,12,,,4
278018,2,1,35,4,,11,1
3468,1,,1,12,,,4
279949,1,,28,,8,,,,202,140,20
281290,2,,26,4,,2,1
276242,1,1,1,15,4,,1
281060,3,,1,15,4,26,1
2956,1,,1,12,,,4
281256,2,,20,4,1,9,1
266434,1,,1,12,,,4
11112,1,,1,12,,,4
277260,3,40,45,4,,23,1
23547,4,60,60,12,,,1
3561,2,,26,4,1,16,1
9591,1,,1,12,,,4,,,,20
221488,2,1,50,,8,,1,16,,,,,431650
13155,1,,1,,8,,4,,,,20
16581,1,,1,12,,,4,,,,20
15988,2,58,63,4,,23,2
3083,1,,1,12,,,4,,,,20
282018,1,1,1,,5,,1,,,,20
9030,1,32,42,,1,,,,,,5
281723,2,1,1,2,4,13,1
281730,2,1,1,4,,23,1
281732,2,1,1,2,2,15,1
282016,1,,15,1,,18,1
281731,2,1,1,4,6,14,1
281720,2,1,1,2,,13,1
281721,2,1,1,2,1,17,1
281717,2,1,1,4,1,16,1
281690,2,1,1,4,1,6,1
281688,2,1,1,4,1,9,1
281689,2,1,1,4,1,10,1
281685,2,1,1,4,1,1,1
281691,2,1,1,4,1,7,1
281692,2,1,1,4,1,8,1
281686,2,1,1,4,1,3,1
281687,2,1,1,4,1,5,1
281722,2,1,1,2,15,13,1
281727,2,1,1,2,10,17,1
282011,1,1,60,,1,,1,,,,20
282017,1,,25,1,,18,1
281700,2,1,1,4,2,8,1
281699,2,1,1,4,2,7,1
281697,2,1,1,4,2,10,1
281693,2,1,1,4,2,1,1
281694,2,1,1,4,2,3,1
281698,2,1,1,4,2,6,1
281695,2,1,1,4,2,5,1
281696,2,1,1,4,2,9,1
281729,2,1,1,2,8,17,1
281706,2,1,1,4,3,6,1
281708,2,1,1,4,3,8,1
281703,2,1,1,4,3,5,1
281705,2,1,1,4,3,10,1
281701,2,1,1,4,3,1,1
281707,2,1,1,4,3,7,1
281702,2,1,1,4,3,3,1
281704,2,1,1,4,3,9,1
282013,1,1,60,,1,,1,,,,20
281719,2,1,1,4,,2,1
281714,2,1,1,4,4,6,1
281716,2,1,1,4,4,8,1
281711,2,1,1,4,4,5,1
281713,2,1,1,4,4,10,1
281709,2,1,1,4,4,1,1
281715,2,1,1,4,4,7,1
281710,2,1,1,4,4,3,1
281712,2,1,1,4,4,9,1
281718,2,1,1,4,,11,1
281728,2,1,1,2,7,13,1
282015,1,,5,1,,18,1
281724,2,1,1,2,5,17,1
281725,2,1,1,2,6,17,1
20401,1,,1,12,,,4
281733,2,1,1,2,19,26,1
1970,1,,24,,8,,1,,,,10
2798,1,,1,12,,,4,,,,20
1687,,,1,15,,,,,,,5
254696,,60,75,2,10,17,1,16
8070,1,,1,12,,,4
16785,1,,1,12,,,4
2894,1,1,1,,5,,,,,,10
18713,4,60,75,2,2,15,1,4
20488,4,60,75,2,2,15,1,4
286327,,,1,15,,,,,,,20
3750,2,,30,4,2,5,1
11313,1,,1,12,,,4
278118,1,25,35,,5,,,,,,20
4335,1,,37,4,,4
15403,2,,18,4,2,9,1
12437,1,,1,12,,,4
1304,2,,20,4,1,10,1
21736,3,60,60,15,,,1
23720,1,20,20,15,,,1,,,,,,30174
9153,1,1,1,12,,,4
221256,1,1,1,15,,,1
221258,1,1,1,15,,,1
22046,1,,1,12,,,4
15904,1,30,35,2,13,21
15905,1,10,15,2,13,21
15903,1,20,25,2,13,21
12811,2,,60,7,11,,,,,,20
279268,4,60,65,4,1,8,2
8724,1,1,1,12,,,4
272409,3,60,65,4,,11,1
19397,4,60,75,4,,11,1
6790,2,,32,4,,11,1
21601,4,60,81,4,,11,1
18543,4,60,66,4,,11,1
21396,4,60,65,4,,11,1,2
23061,4,60,92,4,,11,1,16
2043,2,,35,4,,11,1
10739,2,,53,4,,11,1
21477,3,60,74,4,,11,1
21411,4,60,65,4,,11,1,16
1319,2,,25,4,,11,1
18400,2,,57,4,,11,1
275740,3,,61,4,,11,1
15855,3,,60,4,,11,1
1116,2,,31,4,,11,1
23066,4,60,92,4,,11,1,2
270053,2,,35,4,,11,1
3235,2,,20,4,,11,1
19147,4,60,66,4,,11,1
288931,4,1,10,4,,11,1
23037,4,60,85,4,,11,1
19038,2,,48,4,,11,1
21707,4,60,73,4,,11,1
12102,2,,54,4,,11,1
23067,4,60,92,4,,11,1,4
13812,2,,58,4,,11,1
21483,3,60,73,4,,11,1
21681,4,60,78,4,,11,1
23059,4,60,92,4,,11,1,1
23064,4,60,92,4,,11,1,1024
23065,4,60,92,4,,11,1,64
23237,4,60,83,4,,11,1
21709,4,60,88,4,,11,1
273642,1,,1,12,,,4
273798,1,,1,12,,,4
21399,4,60,65,4,,11,1,64
21596,4,60,88,4,,11,1
21620,4,60,78,4,,11,1
21677,4,60,78,4,,11,1
1462,2,20,25,4,,11,2
20624,4,60,72,4,,11,1
21417,4,60,65,4,,11,1,256
5445,1,,1,12,,,4
2441,1,17,22,4,6,14
17188,1,14,19,4,6,14
15587,2,,35,4,2,6,1
253591,1,,1,12,,,4,,,,10
5057,1,1,5,,5,,,,,,20
265476,1,9,1,12,,,1
4101,,,1,15,,,,,,,10
6713,1,,5,4,1,7,1
4982,,,38,4,2,6,1
4460,,,1,15,,,,,,,10
286326,1,1,1,12,,,4
21836,4,60,71,4,,11,1
14126,1,18,23,4,1,3
12924,1,,1,,8,,1,,,,5
191292,3,1,1,,8,,1,,,,20
6634,1,,1,12,,,4,,,,20
15972,2,19,24,4,,23,2
7274,1,,1,12,,,4
274922,1,,38,,8,,1,,,,5
265806,1,,1,12,,,4,,,,12
5312,2,,21,4,3,10,1
281265,2,,20,4,,2,1
11852,1,,5,4,3,7,1
12210,1,15,25,,5,,,,,,20
2681,1,1,10,,5,,,,,,20
5474,1,1,10,,5,,,,,,20
8952,1,45,55,,5,,,,,,20
287963,1,1,55,,5,,1,,,,20
266884,1,1,1,12,,,4
2614,1,12,17,4,1,20
4120,2,,40,4,1,20,1
22512,4,60,92,4,1,20,1
7054,3,33,38,4,1,20,1
3555,2,,25,4,1,20,1
14152,4,57,62,4,1,20,1,640
3161,2,,15,4,1,20,1
14153,4,57,62,4,1,20,1,768
14136,3,52,57,4,1,20,2
5812,2,,25,4,1,20,1
5770,2,25,30,4,1,20,2
279266,4,60,65,4,1,20,2
21663,4,60,77,4,1,20,1
9309,1,,1,12,,,4,,,,20
6257,1,,1,12,,,4,,,,20
5741,,,1,15,,,,,,,20
6206,1,12,17,2,1,17
7848,1,,1,12,,,4,,,,20
279948,1,,28,,8,,,,186,140,20
2026,1,16,21,2,5,17
1382,1,,5,2,4,21,1
1826,,22,27,2,5,17
4983,2,,42,2,5,17,1
20377,1,,1,12,,,4,,,,20
5798,1,,1,12,,,4,,,,20
275715,2,,57,4,1,10,1
21186,4,,62,4,1,9,1
2065,1,4,9,2,7,21
4594,1,25,35,,5,,,,,,20
6930,1,,1,12,,,4,,,,20
280686,1,,1,12,,,4
3710,1,,1,12,,,4
191272,3,1,1,,8,,1
4469,1,,1,12,,,4
5247,2,,40,2,19,26,1
2282,1,5,10,2,7,21
274981,1,1,1,12,,,4
274975,1,,1,12,,,4,,,,8
24282,,,1,15,,,,,,,5,5000
18819,1,,1,12,,,4
10478,1,1,1,12,,,4
735,1,,1,12,,,4
22174,1,,1,15,3,,,,,,20
2534,1,39,44,2,15,13
263314,2,,10,2,4,13,1
14546,1,,1,12,,,4
5056,1,,1,12,,,4,,,,20
249867,1,15,25,,5,,,,,,20
234817,1,,60,12,,,1
10503,2,,46,4,1,1,2,,202,230
5274,2,,27,4,1,3,1
249424,2,,45,7,9,,,,,,20
1598,1,,1,12,,,4,,,,20
3236,1,,1,12,,,4,,,,20
210253,2,1,15,,8,,1
268341,1,,1,12,,,4
274963,2,,42,2,6,17,1
268664,1,,1,12,,,4,,,,8
15875,1,,1,12,,,4
20605,1,,1,12,,,4
11406,,,1,15,,,,,,,5
20026,1,,1,12,,,4,,,,5
20613,1,,1,15,,,4,,,,20
2512,1,1,5,6,2,24,,,,,200
4357,1,,5,7,1,,,,,,20
4362,2,5,10,2,3,26,2
2483,1,1,3,2,1,17
6350,2,13,18,4,3,8,2
2867,2,18,23,4,3,9,2
2866,2,18,23,4,3,5,2
2865,2,16,21,4,3,7,2
3480,2,17,22,4,3,3,2
4360,1,,14,,,,,,202,30,10
277672,2,4,10,4,3,8,2
10421,2,2,10,4,3,5,2
3401,,,1,15,,,,,,,5
4358,1,,10,,,,,,202,1,20
3470,1,,10,7,7,,,,,,20
1839,1,5,10,4,2,6
796,1,5,10,4,2,8
1840,1,5,10,4,2,9
797,1,5,10,4,2,10
798,1,5,10,4,2,7
799,1,5,10,4,2,5
275720,1,,1,12,,,4,,,,5
6656,1,,1,12,,,4
2862,1,1,5,,8,,,,,,20
287978,1,1,5,,8,,1,,,,20
2835,1,,5,7,7,,,,,,20
555,,,10,15,,,,,,,10
3239,1,1,5,,8,,,,,,20
247877,1,,10,12,,,4,,,,10
1515,,7,12,2,10,17
4970,1,,9,4,2,7,1
12533,1,,1,,8,,1
2377,1,5,10,4,6,14
17185,1,3,8,4,6,14
274379,2,60,1,15,4,,1
275636,1,,1,12,,,4
281297,2,,25,2,15,21,1
13898,1,,50,4,,20
2546,2,8,13,4,3,6,2
9649,2,,55,4,1,20,1
21598,4,60,81,4,4,6,1
9914,2,43,48,4,,23,2
21597,4,60,81,4,,23,1
16999,3,54,59,4,,11,2
249866,1,5,15,,5,,,,,,20
10563,1,1,1,12,,,4
10564,1,1,1,12,,,4
10565,1,1,1,12,,,4
10566,1,1,1,12,,,4
277246,3,,36,2,7,13,1,8
254870,1,1,1,12,,,4,,,,3
270435,1,,1,12,,,4
270436,1,,1,12,,,1
4776,,,1,15,,,,,,,10
7120,2,,20,4,6,14,1,1
15564,1,40,50,,6,,,,,,10
2240,1,,15,4,1,16,1
8171,1,,50,7,6,,,,,,20
8170,1,,50,7,6,,,,,,20
7280,2,6,11,4,2,7,2
3458,2,,18,4,3,10,1
3273,1,,5,4,3,5,1
129,1,,1,4,1,8
147,,1,1,4,1,7
148,1,,1,4,,4
16739,2,,48,4,2,3,1
3259,1,,1,15,,,,,,,5
2890,1,,1,15,,,,,,,5
4756,1,,1,15,,,,,,,5
3175,,,1,15,,,,,,,10
255154,,,1,15,,,,,,,20
6715,1,,33,,14
18636,1,,53,,14
2934,1,,5,7,6,,,,,,20
4865,,,1,15,,,,,,,5
15696,1,,1,12
2887,1,,1,15,,,,,,,5
13850,1,,1,12,,,4
208860,1,,10,5,,,1
274741,2,20,25,4,1,7,1
17048,1,,1,,8,,1,,,,10
21151,1,,1,,5,,,,,,10
21114,1,,1,,5,,,,,,10
287972,1,1,1,,5,,1,,,,10
20709,1,,1,,5,,,,,,10
205685,2,1,1,,8,,1,2,,,,,425619
221482,2,1,50,,8,,1,256,,,,,431747
221512,2,1,50,,8,,1,8,,,,,432297
212560,2,1,40,,8,,1,64,,,,,425883
226413,2,,50,,8,,1,1156,,,,,453695
226407,2,,50,,8,,1,71,,,,,453688
232459,2,1,50,,8,,1,256,,,,,431745
208701,2,1,10,,8,,1,4,,,,,410110
211387,2,1,25,,8,,1,2,,,,,409999
213117,2,1,40,,8,,1,1024,,,,,424760
208771,2,1,10,,8,,1,8,,,,,400099
204441,2,1,1,,8,,1,1,,,,,403474
213103,2,1,40,,8,,1,1,,,,,416004
221517,2,1,50,,8,,1,1024,,,,,431447
221483,2,1,50,,8,,1,64,,,,,416066
212561,2,1,40,,8,,1,256,,,,,426452
221461,2,1,50,,8,,1,8,,,,,432299
206032,2,1,1,,8,,1,4,,,,,425758
208750,2,1,10,,8,,1,256,,,,,403932
205228,2,1,1,,8,,1,256,,,,,403925
213124,2,1,40,,8,,1,4,,,,,416086
211205,2,1,1,,8,,1,4,,,,,410115
210596,2,1,25,,8,,1,4,,,,,425759
225740,2,1,60,,8,,1,64,,,,,416062
210573,2,1,25,,8,,1,1,,,,,425446
226409,2,,50,,8,,1,1501,,,,,453690
203994,2,1,25,,8,,1,8,,,,,400080
225686,2,1,60,,8,,1,256,,,,,440922
213096,2,1,40,,8,,1,64,,,,,425882
226694,2,,50,,8,,1,1355,,,,,459313
220913,2,1,50,,8,,1,1,,,,,427084
232461,2,1,50,,8,,1,16,,,,,431673
221515,2,1,50,,8,,1,4,,,,,431611
204703,2,1,1,,8,,1,1,,,,,403475
232460,2,1,50,,8,,1,128,,,,,429309
205897,2,1,1,,8,,1,2,,,,,410015
235600,2,1,1,,8,,1,2,,,,,410014
210823,2,1,25,,8,,1,64,,,,,410096
21567,3,40,45,4,,12,1
21568,3,20,25,4,,12,1
210746,2,1,25,,8,,1,64,,,,,410101
212548,2,1,40,,8,,1,1024,,,,,410029
220360,2,1,50,,8,,1,1024,,,,,431468
208741,2,1,10,,8,,1,1,,,,,403489
11198,1,,1,12,,,4
211392,2,1,25,,8,,1,256,,,,,416008
206169,2,1,1,,8,,1,4,,,,,410123
211301,2,,40,,8,,1,4,,,,,410114
213123,2,1,40,,8,,1,4,,,,,410114
235601,2,1,1,,8,,1,2,,,,,429251
226419,2,,50,,8,,1,1024,,,,,453703
213094,2,1,40,,8,,1,64,,,,,410093
226414,2,,50,,8,,1,452,,,,,453696
221514,2,1,50,,8,,1,4,,,,,416085
211476,2,1,25,,8,,1,256,,,,,403937
226411,2,,50,,8,,1,1101,,,,,453691
210569,2,1,25,,8,,1,1,,,,,403480
205979,2,1,1,,8,,1,4,,,,,425762
221433,2,1,50,,8,,1,8,,,,,432291
221445,2,1,50,,8,,1,4,,,,,431601
213109,2,1,40,,8,,1,1,,,,,409163
213100,2,1,40,,8,,1,256,,,,,416014
191459,4,1,1,,8,,1
221428,2,1,50,,8,,1,8,,,,,432301
204716,2,1,1,,8,,1,1,,,,,425447
226415,2,,50,,8,,1,196,,,,,453697
204809,2,1,1,,8,,1,1,,,,,403476
204912,2,1,1,,8,,1,256,,,,,425477
219147,2,1,50,,8,,1,2,,,,,429242
235602,2,1,1,,8,,1,2,,,,,410013
205230,2,1,1,,8,,1,256,,,,,403919
212562,2,1,40,,8,,1,1,,,,,403467
211391,2,1,25,,8,,1,64,,,,,416057
231829,2,,50,,8,,1,1234,,,,,468761
226418,2,,50,,8,,1,18,,,,,453702
213141,2,1,40,,8,,1,16,,,,,425310
220618,2,1,50,,8,,1,256,,,,,431758
232458,2,1,50,,8,,1,2,,,,,429247
211477,2,1,25,,8,,1,256,,,,,416015
225687,2,1,60,,8,,1,256,,,,,440926
213130,2,1,40,,8,,1,2,,,,,426180
206264,2,1,1,,8,,1,2,,,,,410011
213119,2,1,40,,8,,1,1024,,,,,410027
213111,2,1,40,,8,,1,1,,,,,403472
213125,2,1,40,,8,,1,4,,,,,416089
213098,2,1,40,,8,,1,256,,,,,426443
209852,2,1,25,,8,,1,4,,,,,410111
227921,2,1,60,,8,,1,8,,,,,436609
208687,2,1,10,,8,,1,1024,,,,,416049
206970,2,1,1,,8,,1,1024,,,,,410033
213129,2,1,40,,8,,1,2,,,,,426178
210818,2,1,25,,8,,1,4,,,,,410122
226408,2,,50,,8,,1,1115,,,,,453689
210653,2,1,25,,8,,1,8,,,,,424990
225688,2,1,60,,8,,1,256,,,,,440924
206155,2,1,1,,8,,1,4,,,,,410113
231828,2,,50,,8,,1,1494,,,,,468763
208767,2,,1,,8,,,16,,,,,402848
220610,2,1,50,,8,,1,64,,,,,416055
19340,4,60,76,4,,12,1,1536
210980,2,1,25,,8,,1,256,,,,,403938
203990,2,1,1,,8,,1,8,,,,,400094
210229,2,,1,,8,,1,8,,,,,400094
206963,2,1,1,,8,,1,1024,,,,,416050
226416,2,,50,,8,,1,1100,,,,,453698
3408,1,,1,12,,,4
213074,2,1,40,,8,,1,1024,,,,,410059
3745,1,,1,12,,,,,,,20
220616,2,1,50,,8,,1,64,,,,,432241
220617,2,1,50,,8,,1,256,,,,,431743
21565,3,40,45,4,,12,1
21566,3,20,25,4,,12,1
213128,2,1,40,,8,,1,2,,,,,426175
226412,2,,50,,8,,1,1495,,,,,453694
17032,1,,40,15,1,,,,,,10
221513,2,1,50,,8,,1,8,,,,,432293
213093,2,1,40,,8,,1,64,,,,,416054
204174,2,1,1,,8,,1,8,,,,,400081
221516,2,1,50,,8,,1,1024,,,,,431461
210811,2,1,25,,8,,1,64,,,,,425343
232462,2,1,50,,8,,1,2,,,,,429255
203991,2,1,1,,8,,1,8,,,,,400095
208778,2,1,10,,8,,1,1,,,,,425443
210015,2,1,25,,8,,1,1,,,,,425444
226410,2,,50,,8,,1,13,,,,,453692
205683,2,1,1,,8,,1,2,,,,,425621
18149,2,,60,12,,,1
18150,2,,60,12,,,1
235603,2,1,1,,8,,1,2,,,,,440792
221490,2,1,50,,8,,1,64,,,,,410105
220613,2,1,50,,8,,1,64,,,,,432236
213104,2,1,40,,8,,1,1,,,,,416005
208772,2,1,10,,8,,1,8,,,,,424984
213131,2,1,40,,8,,1,2,,,,,416028
210820,2,1,25,,8,,1,2,,,,,410010
211385,2,1,25,,8,,1,4,,,,,425760
226417,2,,50,,8,,1,272,,,,,453700
208744,2,1,10,,8,,1,256,,,,,403936
213101,2,1,40,,8,,1,256,,,,,426467
210979,2,1,40,,8,,1,8,,,,,400101
204795,2,1,1,,8,,1,8,,,,,400105
226587,2,1,60,,8,,1,4,,,,,440560
235604,2,1,1,,8,,1,2,,,,,440788
210252,2,1,25,,8,,1,8,,,,,424988
235605,2,1,1,,8,,1,2,,,,,440790
211393,2,1,25,,8,,1,1,,,,,416003
206992,2,1,25,,8,,1,1024,,,,,416046
203993,2,1,1,,8,,1,8,,,,,424992
205022,2,1,1,,8,,1,256,,,,,403920
220614,2,1,50,,8,,1,64,,,,,432238
213122,2,1,40,,8,,1,4,,,,,410109
213136,2,1,40,,8,,1,8,,,,,425103
210817,2,1,25,,8,,1,1024,,,,,416042
226406,2,,50,,8,,1,399,,,,,453635
213090,2,1,40,,8,,1,256,,,,,426445
205215,2,1,1,,8,,1,256,,,,,416009
211390,2,1,25,,8,,1,8,,,,,400082
17031,1,,20,15,1,,,,,,10
191267,2,1,1,,8,,1,,,,20
191288,4,1,1,,8,,1,,,,20
213137,2,1,40,,8,,1,8,,,,,415926
213139,2,1,40,,8,,1,8,,,,,400096
211488,2,1,25,,8,,1,2,,,,,410008
221267,2,1,50,,8,,1,1,,,,,427076
225914,2,1,60,,8,,1,64,,,,,440630
206168,2,1,1,,8,,1,4,,,,,410121
213110,2,1,40,,8,,1,1,,,,,426491
217736,2,1,50,,8,,1,8,,,,,432295
227456,2,1,60,,8,,1,8,,,,,415918
213120,2,1,40,,8,,1,1024,,,,,410060
227749,2,1,60,,8,,1,1024,,,,,439770
221499,2,1,50,,8,,1,256,,,,,431756
226680,3,1,60,,8,,1,1,,,,,440492
220164,2,1,50,,8,,1,1,,,,,416002
19120,2,,51,4,,12,1
213132,2,1,40,,8,,1,2,,,,,416035
226252,2,1,60,,8,,1,4,,,,,440563
223288,2,1,50,,8,,1,2,,,,,429261
220791,2,1,50,,8,,1,4,,,,,416083
213118,2,1,40,,8,,1,1024,,,,,424765
221510,2,1,50,,8,,1,1,,,,,427082
208764,2,,1,,8,,,16,,,,,431663
221020,2,1,50,,8,,1,1024,,,,,416051
210824,2,1,25,,8,,1,256,,,,,425476
212559,2,1,40,,8,,1,8,,,,,425102
221511,2,1,50,,8,,1,1,,,,,427080
220687,2,1,50,,8,,1,4,,,,,416093
220217,2,1,50,,8,,1,4,,,,,416090
225955,2,1,60,,8,,1,4,,,,,440557
213126,2,1,40,,8,,1,4,,,,,410116
208777,2,1,1,,8,,1,4,,,,,416091
213138,2,1,40,,8,,1,8,,,,,400093
210500,2,1,20,,8,,1,1024,,,,,424718
213086,2,1,40,,8,,1,64,,,,,410100
206989,2,1,1,,8,,1,1024,,,,,416044
227922,2,1,60,,8,,1,8,,,,,415922
212549,2,1,40,,8,,1,4,,,,,410118
220682,2,1,50,,8,,1,1,,,,,427081
210825,2,1,25,,8,,1,1,,,,,425445
221473,2,1,50,,8,,1,1,,,,,427078
220754,2,1,50,,8,,1,1024,,,,,431451
227746,2,1,60,,8,,1,1024,,,,,439767
220612,2,1,50,,8,,1,64,,,,,432234
203992,2,,1,,8,,,8
216606,2,1,40,,8,,1,64,,,,,436368
221489,2,1,50,,8,,1,256,,,,,426470
210322,2,1,25,,8,,1,8,,,,,400102
204806,2,1,1,,8,,1,1,,,,,403470
212551,2,1,40,,8,,1,2,,,,,416031
213102,2,1,40,,8,,1,256,,,,,416017
210137,2,1,25,,8,,1,1024,,,,,410028
220165,2,1,50,,8,,1,2,,,,,429249
14341,1,,50,7,5,,,,,,20
281320,3,,32,4,,11,1
9552,1,,1,12,,,4
9568,1,,1,12,,,4
3353,1,,1,12,,,4
9562,1,,1,12,,,4
14047,1,,50,7,5,,,,,,20
14046,1,,52,1,,18
14529,1,,52,,7,,,,2942,200,20
13856,2,46,51,4,1,6,2
13864,2,51,56,4,1,8,2
13860,2,48,53,4,1,16,2
254123,2,52,57,4,1,9,2
13863,2,50,55,4,1,10,2
13866,2,54,59,4,1,1,2
13865,2,52,57,4,1,7,2
254079,1,,52,1,11,18,2
13858,2,47,52,4,1,20,2
13867,2,56,61,4,1,3,2
13857,2,47,52,4,1,5,2
16207,1,,58,7,12,,1
2857,2,13,18,4,3,6,2
2854,2,14,19,4,3,9,2
2864,2,13,18,4,3,5,2
3472,2,7,12,4,3,10,2
3473,2,8,13,4,3,7,2
6218,1,1,5,7,12,,1
270038,2,,30,4,3,10,1
11130,1,,30,7,12,,1
7946,2,44,49,2,4,13,2
10621,1,15,15,,8,,1
6339,1,1,20,7,12,,1
20539,3,58,63,4,1,6,2
20537,3,58,63,4,1,8,2
20538,3,58,63,4,1,7,2
11145,1,,40,7,12,,1
6284,1,,1,12,,,4
209850,1,,25,5,,,1
10746,2,,50,4,4,9,1
21521,4,60,76,2,7,21,1
12613,2,57,62,4,4,5,2
3822,2,,32,2,8,17,1
15090,2,57,62,4,2,5,2
15093,2,51,56,4,2,6,2
15092,2,50,55,4,2,9,2
15091,2,49,54,4,2,10,2
15094,2,53,58,4,2,1,2
15095,2,55,60,4,2,7,2
15096,2,57,62,4,2,3,2
12611,2,55,60,4,4,8,2
12612,2,56,61,4,4,1,2
12614,2,57,62,4,4,7,2
12610,2,55,60,4,4,3,2
15945,2,13,18,4,,23,2
21226,,,60,15,,,,,,,10
18255,1,45,55,,5,,,,,,20
18254,1,35,45,,5,,,,,,20
9662,2,,43,4,4,8,1
3593,1,32,37,4,1,6
2432,1,32,37,4,1,8
3594,1,32,37,4,1,9
2434,1,32,37,4,1,10
3889,1,32,37,4,1,1
2431,1,32,37,4,1,7
2429,1,32,37,4,1,5
2774,,2,7,2,3,26
216523,1,,1,13,,,1,128
2387,1,1,5,4,3,6
2389,1,1,5,4,3,8
2390,1,1,5,4,3,9
2391,1,1,5,4,3,10
2388,1,1,5,4,3,7
2386,1,1,5,4,3,5
2497,1,4,9,2,8,17
260927,,,1,15,,,,,,,5
6457,,,1,15,,,,,,,5
3704,1,,1,13,,,4
2172,1,,5,4,3,6,1
274586,1,,55,12,,,4,,,,20
9704,2,,43,4,2,10,1
11849,1,,5,4,3,9,1
227932,1,,1,15,,,1
280402,1,1,2,2,15,13
257215,1,6,1,12,,,4
1416,,4,9,2,,21
275729,2,,57,2,8,17,1
7872,1,15,15,7,11,,1
1514,,9,14,2,5,17
268810,1,,1,12,,,4,,,,20
215822,1,,25,5,,,1
4978,2,,36,2,4,21,1
4616,1,,1,2,14,13,4
17362,1,,1,12,,,4
17363,1,,1,12,,,4
4830,2,23,28,4,2,7,2
4580,,,1,15,,,,,,,10
251320,1,,60,12,,,4
247886,1,,1,12,,,4
738,1,,1,12,,,4,,,,20
739,1,,1,12,,,4,,,,20
280426,1,,1,12,,,4
11938,1,,1,15
279389,1,,1,12,,,4,,,,20
22283,1,,1,15,3
3717,1,,1,12,,,4
740,1,,1,12,,,4,,,,20
20601,1,,1,15,,,1
211799,1,,1,15,,,1,2
4918,1,,1,12,,,4,,,,20
6669,2,,25,4,,11,1
260183,3,,55,4,2,9,1
6282,2,,32,4,1,7,1
17029,1,,60,15,1,,,,,,20
19883,1,,1,12,,,4
12733,1,,1,12,,,4
13313,1,,1,12,,,4
9241,1,,1,12,,,1
16998,3,,62,4,6,14,1
2920,1,5,10,4,,12,,16
269998,1,,60,12,,,4
221326,1,1,1,15,,,1
281301,2,,49,4,4,9,1
274915,2,,38,4,,11,1
23023,4,60,83,4,,2,1
260799,1,1,35,7,1,,,,,,20
260805,1,1,48,,,,,,,,10
260797,1,1,34,,,,,,,,10
260804,1,1,43,7,1,,,,,,20
260814,1,1,50,,,,,,,,20
260793,1,1,19,,,,,,,,10
260810,1,1,50,4,1,16,2
260792,1,1,25,,,,,,,,20
260820,2,55,60,4,,12,3
260798,1,1,35,,,,,,,,20
260828,2,55,60,4,1,6,2
260784,1,1,5,7,1,,,,,,20
260830,2,55,60
260813,1,1,55,7,1,,,,,,20
279272,3,60,65,,14,,,,,,5
227930,1,1,1,15,,,1
210323,1,,1,15,,,1,8
15934,2,27,32,4,,23,2
249870,1,45,55,,5,,,,,,20
22383,4,59,64,2,7,21,2
17769,2,,47,4,3,3,1
20070,4,55,60,2,15,21,1
21217,1,30,55,,5,,,,,,20
281324,2,,17,4,1,5,1
286318,,,1,15,,,,,,,20
4652,2,,45,4,6,14,1
1479,1,,12,4,1,10,1
4289,1,,10,7,6,,,,,,20
15846,1,,50,,14,,,,165,250
268344,1,,1,12,,,4,,,,20
5794,1,,1,12,,,4,,,,20
246265,2,,14,4,6,14,1
276898,3,1,38,4,,23,1
1164,1,,1,9
9257,1,,1,12,,,1
5054,1,,1,12,,,4
11149,1,,1,12,,,4
11147,1,,1,12,,,4
11148,1,,1,,8,,4,,,,20
11854,2,,19,2,8,17,1
4502,1,,1,12,,,4
3237,1,,1,12,,,4
5866,1,,1,12,,,4
8087,1,1,1,15,,,4
10414,1,,1,12,,,4
16333,1,,1,12,,,4
22689,3,,66,4,2,1,1
11857,2,,46,2,10,17,1
268345,1,,1,12,,,4,,,,20
20376,1,,1,12,,,4,,,,20
22516,4,60,86,4,1,8,1
15398,1,,14,4,1,8,1
19704,2,,1,12,,,,,,,250
249432,2,,45,7,1,,,,,,20
4928,1,,8,4,2,9,1
16986,2,,25,4,3,10,1
20476,3,57,62,4,3,9,2
20478,3,57,62,4,3,5,2
20477,3,57,62,4,3,10,2
20714,3,,63,4,2,8,1
274752,2,40,45,4,1,16,1
20646,2,,59,2,2,15,1
20424,1,,55,7,8,,,,,,20
20716,3,,63,4,1,10,1
20423,1,1,1,7,11
6792,2,,40,4,3,3,1
220345,1,,50,5,,,1
15947,2,23,28,4,,23,2
16784,1,,1,12,,,4,,,,20
3407,1,,1,12,,,4
16968,1,,1,12,,,4
4514,1,,1,12,,,4
17004,2,,61,2,10,17,1
2162,1,,1,12,,,4
239609,1,1,1,12,,,4
5537,1,,1,12,,,4
4905,1,,1,12,,,4
3638,1,,1,12,,,4
263402,2,,11,4,1,6,1
285276,2,28,33,2,16,25,1,,2941,165
22295,1,,1,15,3
22252,2,,65,1,2,18,2
285275,2,13,18,2,16,25,1,,2941,85
268035,1,1,1,12,,,4
285278,2,52,57,2,16,25,1,,2941,285
285277,2,41,46,2,16,25,1,,2941,230
268036,1,1,1,12,,,4
280766,2,1,33,4,,12,1
228327,1,,50,15,,,1
8155,1,,1,12,,,4
18603,1,,1,12,,,4,,,,15
5481,1,,1,12,,,4,,,,20
15962,2,28,33,4,,23,2
235470,1,1,1,12,,,4,,,,5
206966,1,1,1,13,,,1
221019,1,1,1,15,,,1,,,,20
221199,1,1,1,,8,,1
235509,1,1,1,12,,,4
1326,1,,15,,5,,,,,,20
11410,,,1,15,,,,,,,10
16969,1,,1,12,,,4
270340,1,,1,12,,,4
22529,1,,1,12,,,,,,,250
22635,3,55,60,15,,,1
12616,2,58,63,4,3,8,2
12617,2,58,63,4,3,3,2
12615,2,57,62,4,3,5,2
269715,1,,1,12,,,4,,,,20
4893,1,,1,12,,,4,,,,20
6657,1,1,10,,5,,,,,,20
260627,1,45,55,,5,,,,,,20
250065,1,35,45,,5,,,,,,20
250068,1,45,55,,5,,,,,,20
251525,1,1,10,,8,,,,,,20
266897,1,,1,12,,,4,,,,10
14617,1,,1,4,,4,1
6168,1,,1,12,,,4,,,,20
276099,1,,60,12,,,4,,,,20
276333,2,,57,4,,11,1
19229,1,,1,15,,,1
19245,1,,1,15,,,1
19246,1,,1,15,,,1
19247,1,,1,15,,,1
19248,1,,1,15,,,1
19249,1,,1,15,,,1
19250,1,,1,15,,,1
19251,1,,1,15,,,1
19253,1,,1,15,,,1
19252,1,,1,15,,,1
19237,1,,1,15,,,1
19256,1,,1,15,,,1
19266,1,,1,15,,,1
19254,1,,1,15,,,1
19255,1,,1,15,,,1
19423,1,10,10,15,,,1
19424,1,10,10,15,,,1
19443,1,10,10,15,,,1
19451,1,,1,15,,,1
19452,1,10,10,15,,,1
19453,1,,1,15,,,1
19454,1,,1,15,,,1
19238,1,,1,15,,,1
19239,1,,1,15,,,1
19240,1,,1,15,,,1
19241,1,,1,15,,,1
19242,1,,1,15,,,1
19243,1,,1,15,,,1
19244,1,,1,15,,,1
5271,1,,1,12,,,4,,,,20
3636,1,,1,12,,,4
15410,3,,60,7,6,,,,,,20
270270,2,,38,4,6,14,1
275617,3,53,58,4,3,6,2
275616,3,53,58,4,3,10,2
275618,3,53,58,4,3,8,2
1853,1,17,22,4,3,6
287,1,17,22,4,3,8
1852,1,17,22,4,3,9
718,1,17,22,4,3,10
286,1,17,22,4,3,7
285,1,17,22,4,3,5
5377,,,1,15,,,,,,,5
21156,1,,1,15,,,1
21625,4,60,78,4,,12,1
21761,1,,1,13,,,,,,,20
6659,2,,20,4,1,7,1
268418,2,,46,7,9,,,,,,20
3266,1,,1,12,,,4,,,,20
278030,2,,35,15,4,,1
12973,1,,1,13
264693,1,,1,12,,,4
2885,1,,1,12,,,4
241089,2,5,10,2,15,13,2
267289,1,,1,12,,,4,,,,20
241090,2,23,28,2,1,17,2
3260,1,1,4,4,1,20
210955,1,,1,15,,,1
2875,1,,1,12,,,4,,,,20
281630,1,,1,12,,,4
208085,1,1,1,15
241087,,1,1,2,10,17
241088,,1,1,2,10,17
241086,1,1,5,4,6,14
239302,1,1,1,12,,,4,,,,20
11127,1,,1,12,,,4,,,,20
271800,3,35,42,2,6,17,1
3265,1,,1,12,,,4,,,,20
11851,1,,5,4,2,5,1
271808,2,1,43,4,,11,1
17027,1,,36,15,1,,,,,,20
269741,2,,58,4,,12,1
20447,1,,1,12,,,,,,,20
20449,1,,1,12,,,,,,,20
20448,1,,1,12,,,,,,,20
20450,1,,1,12,,,,,,,20
17191,3,,1,12,,,1
21839,4,60,84,2,4,21,1
12369,1,,1,12,,,4
15750,1,,1,12,,,4
13310,1,,36,9,3,,1,,202,180,,,3979
16055,2,,60,9,3,,,,202,300,,,19831
16054,2,,60,9,3,,,,202,300,,,19830
280326,2,1,1,9,3,,1,,202,200,,,1308184
18290,3,,60,9,3,,1,,202,300,,,22793
20000,1,,65,9,3,,1,,202,300,,,24356
20001,1,,65,9,3,,1,,202,300,,,24357
18649,1,,30,9,3,,,,202,150,,,23067
21730,2,,45,9,3,,1,,202,225,,,26423
10601,2,,35,9,3,,,,202,175,,,12587
10603,2,,44,9,3,,,,202,220,,,12607
269901,2,,1,9,3,,1,,202,190,,,1286792
280323,2,1,1,9,3,,1,,202,175,,,1308180
21737,2,,55,9,3,,1,,202,275,,,26443
264217,1,,45,9,3,,1,,202,225,,,1266920
18292,3,,65,9,3,,1,,202,300,,,22795
4415,3,,37,9,3,,,,202,185,,,3966
236872,2,,1,9,3,,1,,202,250,,,1221012
16049,2,,57,9,3,,,,202,285,,,19799
16048,2,,55,9,3,,,,202,275,,,19796
10602,1,,42,9,3,,1,,202,210,,,12597
10607,1,,46,9,3,,1,,202,230,,,12617
16050,1,,57,9,3,,1,,202,285,,,19815
280328,2,1,1,9,3,,1,,202,200,,,1308186
264233,1,,60,9,3,,1,,202,300,,,1266936
4413,2,,32,9,3,,,,202,160,,,3959
264216,1,,40,9,3,,1,,202,225,,,1266919
251748,2,1,1,9,3,,,,202,250,,,1253005
264231,1,,60,9,3,,,,202,300,,,1266934
264212,1,,38,9,3,,,,202,190,,,1266915
264205,1,,26,9,3,,,,202,130,,,1266908
264227,1,,60,9,3,,,,202,300,,,1266930
6716,2,,20,9,3,,,,202,100,,,8339
18650,1,,40,9,3,,1,,202,200,,,23069
264229,1,,60,9,3,,,,202,300,,,1266932
264211,1,,38,9,3,,,,202,190,,,1266914
264213,1,,40,9,3,,,,202,200,,,1266916
264239,1,,60,9,3,,,,202,300,,,1266942
264228,1,,60,9,3,,,,202,300,,,1266931
215432,4,,40,9,4,,1,,202,225,,,435966
264225,1,,57,9,3,,,,202,285,,,1266928
264226,1,,57,9,3,,,,202,285,,,1266929
264218,1,,48,9,3,,,,202,240,,,1266921
264204,1,,20,9,3,,,,202,100,,,1266907
18235,1,,60,9,3,,,,202,300,,,22704
21738,2,,45,9,3,,1,,202,225,,,26442
4411,2,,25,9,3,,,,202,125,,,3944
6672,2,,37,9,3,,,,202,185,,,8243
16056,2,,61,9,3,,,,202,300,,,19833
280325,2,1,1,9,3,,1,,202,200,,,1308183
18291,3,,65,9,3,,1,,202,300,,,22797
251749,2,1,1,9,3,,,,202,250,,,1253006
280322,2,1,1,9,3,,1,,202,175,,,1308179
18654,2,,53,9,3,,,,202,265,,,23096
264221,1,,50,9,3,,1,,202,250,,,1266924
7742,1,,40,9,3,,1,,202,200,,,3971
264234,1,,60,9,3,,1,,202,300,,,1266937
7560,1,,25,9,3,,1,,202,125,,,9269
264236,1,,60,9,3,,1,,202,300,,,1266939
7561,1,,33,9,3,,1,,202,165,,,9273
18653,2,,53,9,3,,,,202,265,,,23078
4416,2,,39,9,3,,,,202,195,,,3968
221336,2,,38,9,3,,1,,202,205,,,12717
7192,2,,26,9,3,,,,202,130,,,8895
18648,1,,30,9,3,,1,,202,150,,,23068
21731,2,,45,9,3,,1,,202,225,,,26424
18652,1,,52,9,3,,,,202,260,,,23077
277470,1,,15,9,3,,1,,202,65,,,1302161
215431,4,,40,9,4,,1,,202,225,,,435964
269903,2,,1,9,3,,1,,202,140,,,1286796
279322,4,,1,9,3,,1,,202,300,,,1306547
18657,2,,58,9,3,,,,202,290,,,23081
215156,4,,45,9,3,,1,,202,225,,,435960
13308,1,,31,9,3,,1,,202,155,,,3957
21727,2,,35,9,3,,1,,202,175,,,26420
21733,2,,55,9,3,,1,,202,275,,,26426
21728,2,,35,9,3,,1,,202,175,,,26421
21734,2,,55,9,3,,1,,202,275,,,26427
286079,2,,35,9,3,,1,,202,175,,,1319157
286085,2,,35,9,3,,1,,202,275,,,1319163
21729,2,,35,9,3,,1,,202,175,,,26422
21735,2,,55,9,3,,1,,202,275,,,26428
4417,2,,40,9,3,,,,202,200,,,3972
286080,2,,35,9,3,,1,,202,175,,,1319158
286086,2,,35,9,3,,1,,202,275,,,1319164
286081,2,,35,9,3,,1,,202,175,,,1319159
286087,2,,35,9,3,,1,,202,275,,,1319165
16044,2,,53,9,3,,,,202,265,,,19793
11827,2,,40,9,3,,1,,202,205,,,15633
264222,1,,55,9,3,,1,,202,275,,,1266925
13309,1,,24,9,3,,1,,202,120,,,3939
18655,2,,55,9,3,,,,202,275,,,23079
16053,2,,58,9,3,,,,202,290,,,19825
16046,1,,55,9,3,,1,,202,275,,,19814
13311,1,,40,9,3,,,,202,200,,,3969
4408,2,,15,9,3,,,,202,75,,,3928
14639,1,,28,9,3,,,,202,140,,,3952
10604,2,,44,9,3,,,,202,220,,,12614
10609,1,,50,9,3,,,,202,250,,,12624
4412,2,,29,9,3,,,,202,145,,,3954
264206,1,,29,9,3,,,,202,145,,,1266909
10606,2,,45,9,3,,,,202,225,,,12616
11828,2,,41,9,3,,1,,202,205,,,15628
215429,3,,40,9,4,,1,,202,200,,,435956
239222,3,1,1,9,3,,1,,202,250,,,1228088
4414,2,,33,9,3,,,,202,165,,,3960
18656,1,,55,9,3,,,,202,275,,,23080
286082,2,,25,9,3,,1,,202,225,,,1319160
18647,1,,30,9,3,,,,202,150,,,23066
21732,2,,45,9,3,,1,,202,225,,,26425
264209,1,,35,9,3,,,,202,175,,,1266912
264215,1,,43,9,3,,,,202,215,,,1266918
264207,1,,29,9,3,,,,202,145,,,1266910
264214,1,,43,9,3,,,,202,215,,,1266917
264224,1,,50,9,3,,,,202,275,,,1266927
264203,1,,11,9,3,,,,202,55,,,1266906
264220,1,,50,9,3,,1,,202,250,,,1266923
264202,1,,5,9,3,,,,202,25,,,1266905
264230,1,,60,9,3,,,,202,300,,,1266933
264208,1,,30,9,3,,,,202,150,,,1266911
264238,1,,60,9,3,,,,202,300,,,1266941
264201,1,,5,9,3,,,,202,25,,,1266893
264240,1,,60,9,3,,,,202,300,,,1266943
264223,1,,55,9,3,,,,202,275,,,1266926
279321,4,,1,9,3,,1,,202,300,,,1306546
285286,2,1,1,9,3,,1,,202,165,,,1317959
285285,2,1,1,9,3,,1,,202,85,,,1317958
285288,2,1,1,9,3,,1,,202,285,,,1317961
285287,2,1,1,9,3,,1,,202,230,,,1317960
238789,3,1,1,9,3,,1,,202,300,,,1226213
280324,2,1,1,9,3,,1,,202,175,,,1308182
4410,2,,24,9,3,,,,202,120,,,3940
264210,1,,35,9,3,,,,202,175,,,1266913
210178,2,,25,9,3,,,,202,135,,,424641
251747,2,1,1,9,3,,,,202,250,,,1253004
21724,2,,25,9,3,,1,,202,125,,,26416
21725,2,,25,9,3,,1,,202,125,,,26417
286076,2,,25,9,3,,1,,202,125,,,1319154
21726,2,,25,9,3,,1,,202,125,,,26418
4409,2,,20,9,3,,,,202,100,,,3933
286077,2,,25,9,3,,1,,202,125,,,1319155
286078,2,,25,9,3,,1,,202,125,,,1319156
19027,1,,50,9,3,,1,,202,250,,,23507
10608,3,,48,9,3,,,,202,240,,,12620
17720,2,,38,9,3,,,,202,190,,,21940
212230,3,,41,9,3,,1,,202,205,,,431362
10605,3,,45,9,3,,,,202,225,,,12615
16045,2,,54,9,3,,,,202,270,,,19794
264237,1,,60,9,3,,1,,202,300,,,1266940
22729,1,,55,9,3,,1,,202,275,,,28327
280327,2,1,1,9,3,,1,,202,200,,,1308185
274389,4,1,1,9,3,,1,,202,300,,,1293849
274390,4,1,1,9,3,,1,,202,300,,,1293850
16041,1,,52,9,3,,,,202,260,,,19790
16043,2,,52,9,3,,,,202,260,,,19792
16051,2,,57,9,3,,,,202,285,,,19800
16047,1,,55,9,3,,1,,202,275,,,19795
16042,1,,52,9,3,,,,202,260,,,19791
264219,1,,48,9,3,,,,202,240,,,1266922
18651,1,,52,9,3,,1,,202,260,,,23071
18658,2,,60,9,3,,,,202,300,,,23082
264235,1,,60,9,3,,1,,202,300,,,1266938
264232,1,,60,9,3,,1,,202,300,,,1266935
284870,1,,52,9,3,,,,202,260,,,1317270
16052,2,,58,9,3,,,,202,290,,,19819
280321,2,1,1,9,3,,1,,202,175,,,1308178
215153,4,,40,9,4,,1,,202,225,,,435958
286083,2,,25,9,3,,1,,202,225,,,1319161
18661,2,,52,9,3,,,,202,260,,,23129
286084,2,,25,9,3,,1,,202,225,,,1319162
277203,2,,23,4,,2,1
2027,1,14,19,2,7,13
8243,1,1,1,,5
9703,2,,43,4,1,16,1
21937,1,,1,12,,,4,,,,20
277200,1,,5,1,,18,1
7190,,,26,15
6838,1,,1,12,,,4,,,,20
4117,2,,44,4,1,6,1
23169,3,30,35,4,,2,1
14652,2,40,45,4,2,6,2
6248,1,,1,12,,,4,,,,20
8154,1,,45,7,6,,,,,,20
5466,1,,8,7,8,,,,,,20
5473,1,1,10,,5,,,,,,20
4862,1,,1,12,,,4,,,,20
8393,1,1,1,12,,,,,,,20
12807,1,,1,12,,,4
13176,1,,1,12,,,4
227041,1,,1,12,,,4,,,,5
228140,1,,60,5,,,1
257283,1,,5,2,15,13,1
19542,3,58,63,2,15,13,1
19543,3,48,53,2,15,13,1
19544,3,38,43,2,15,13,1
19545,3,28,33,2,15,13,1
20441,3,18,23,2,15,13,1
5618,1,,11,4,1,16,1
260180,2,,52,2,15,13,1
19534,3,58,63,4,,2,1
19535,3,48,53,4,,2,1
19536,3,38,43,4,,2,1
19537,3,28,33,4,,2,1
20442,3,18,23,4,,2,1
15197,1,,20,4,,19,1
272449,1,,20,4,,19,1
6588,1,18,23,4,2,3
268581,1,,1,12,,,4,,,,20
276105,2,,43,4,2,1,1
4630,1,,1,12,,,4,,,,20
274949,1,,1,12,,,4,,,,3
5949,1,,1,12,,,4
227549,1,1,1,15,,,1,8
235867,1,,1,15,,,1
231903,1,60,79,12,,,1,2
269810,1,,60,12,,,4,,,,20
2128,1,1,4,2,8,17
5375,,,1,15,,,,,,,5
6494,1,,1,12
251918,1,,1,12,,,4,,,,20
16987,2,,27,4,2,6,1
260236,1,1,1,,8,,4
249905,,1,1,15,,,1
251941,1,,1,12,,,4
282421,1,,1,12
8593,1,,1,12,,,4
3012,1,10,20,,4,,,,,,5
1477,1,25,35,,4,,,,,,5
4425,1,40,50,,4,,,,,,5
10309,1,55,65,,4,,,,,,5
211954,2,20,25,,8,,1,128,,,5
213549,1,12,15,,8,,,128,,,5
211957,2,20,25,,8,,1,128,,,5
211955,2,20,25,,8,,1,128,,,5
211956,2,20,25,,8,,1,128,,,5
211953,2,20,25,,8,,1,128,,,5
277493,1,25,40,,4,,,128,,,5
17731,1,,1,12,,,4
215257,1,,15,,4,,,128,,,5
277484,1,16,25,,8,,1,128,,,5
213551,1,12,15,,8,,,128,,,5
217495,1,16,25,,4,,,128,,,5
277483,1,16,25,,4,,,128,,,5
223171,2,1,45,,8,,1,128,,,5
277499,1,46,55,,4,,,128,,,5
277494,2,25,40,,4,,,128,,,5
277487,2,16,25,,4,,,128,,,5
277496,2,25,40,,4,,,128,,,5
275067,2,5,15,,4,,,128,,,5
277497,2,25,40,,4,,,128,,,5
277485,2,16,25,,4,,,128,,,5
277500,2,46,55,,4,,,128,,,5
277501,2,46,55,,4,,,128,,,5
277488,2,16,25,,4,,,128,,,5
274947,2,5,15,,4,,,128,,,5
277498,2,25,40,,4,,,128,,,5
277502,2,46,55,,4,,,128,,,5
277495,2,25,40,,4,,,128,,,5
277489,2,16,25,,4,,,128,,,5
277503,2,46,55,,4,,,128,,,5
277486,2,16,25,,4,,,128,,,5
955,1,5,15,,4,,,,,,5
2290,1,20,30,,4,,,,,,5
4419,1,35,45,,4,,,,,,5
10308,1,50,60,,4,,,,,,5
277492,1,25,40,,4,,,128,,,5
231298,2,1,10,,8,,1,,,,5
213548,1,,40,,4,,,128,,,5
5731,1,,1,12,,,4
213564,1,,15,,4,,,128,,,5
4472,1,,50,12,,,4
228227,4,1,60,,8,,,,,,20
213550,1,16,25,,8,,1,128,,,5
3013,1,1,10,,4,,,,,,5
1478,1,15,25,,4,,,,,,5
4421,1,30,40,,4,,,,,,5
10305,1,45,55,,4,,,,,,5
275069,1,5,15,,4,,,128,,,5
277491,1,25,40,,8,,1,128,,,5
211800,1,12,15,,8,,,128,,,5
220792,2,1,15,,8,,,,,,5
1181,1,1,10,,4,,,,,,5
1712,1,15,25,,4,,,,,,5
4424,1,30,40,,4,,,,,,5
10306,1,45,55,,4,,,,,,5
1180,1,5,15,,4,,,,,,5
1711,1,20,30,,4,,,,,,5
4422,1,35,45,,4,,,,,,5
10307,1,50,60,,4,,,,,,5
954,1,10,20,,4,,,,,,5
2289,1,25,35,,4,,,,,,5
4426,1,40,50,,4,,,,,,5
10310,1,55,65,,4,,,,,,5
217496,3,,40,,8,,1,128,,,5
277490,3,,25,,8,,1,128,,,5
277504,3,,55,,8,,1,128,,,5
211786,1,1,10,,4,,,128,3012,1
20518,1,,1,12,,,,,,,20
20526,1,,1,12,,,,,,,20
20527,1,,1,12,,,,,,,20
20528,1,,1,12,,,,,,,20
20540,1,,1,12,,,,,,,20
20542,1,,1,12,,,,,,,20
20543,1,,1,12,,,,,,,20
20544,1,,1,12,,,,,,,20
20531,1,,1,12,,,,,,,20
20532,1,,1,12,,,,,,,20
20533,1,,1,12,,,,,,,20
20535,1,,1,12,,,,,,,20
229897,1,,1,15,,,1,,,,20
211785,1,1,10,,4,,,128,3012,1
281015,1,1,50,,4,,,128,3012,175
230903,4,1,71,12,,,1,128
230947,4,1,71,12,,,1,128
281016,1,1,50,,4,,,128,3012,175
281017,1,1,50,,4,,,128,3012,175
211780,1,1,10,,4,,,128,3012,1
211787,1,1,10,,4,,,128,3012,1
211854,1,1,20,,4,,,128,3012,15
213545,1,1,30,,4,,,128,3012,50
281018,1,1,50,,4,,,128,3012,175
230946,4,1,71,12,,,1,128
231304,4,1,71,12,,,1,128
213546,1,1,30,,4,,,128,3012,50
211855,1,1,20,,4,,,128,3012,15
213547,1,1,30,,4,,,128,3012,50
213544,1,1,30,,4,,,128,3012,50
213543,1,1,30,,4,,,128,3012,50
211853,1,1,20,,4,,,128,3012,15
211784,1,1,20,,4,,,128,3012,15
19343,4,60,76,4,,12,1,2
210963,1,,1,13,,,1,8
17224,2,,1,12,,,1
17364,2,,1,12,,,1
263311,2,,11,4,3,9,1
2502,1,2,7,2,15,13
277332,1,,15,1,,18,1
20767,1,,40,15
21401,4,60,70,2,,13,1,4
12242,1,,1,12,,,4
5310,2,,20,4,1,7,1
274746,2,30,35,4,,11,1
268633,1,,1,12,,,4
12289,1,,1,12,,,4
270091,2,,44,4,2,9,1
4549,2,,46,4,,11,1
5862,1,,1,12,,,4
206157,1,,1,12,,,4,,,,5
4494,1,,1,12,,,4
274020,4,1,1,15,4,,1
17125,1,,1,12,,,4
23025,4,60,85,4,,11,1
271917,3,58,63,4,,2,1
271918,3,48,53,4,,2,1
271919,3,38,43,4,,2,1
271920,3,28,33,4,,2,1
246722,1,1,1,12,,,4
246725,1,1,1,12,,,4
246721,1,1,1,12,,,4
2933,3,,31,4,,11,1
248765,1,1,1,15,,,1,,,,5
248770,2,1,1,15,,,1,,,,5
248775,3,1,1,15,,,1,,,,5
262887,3,10,1,,8,,,,,,20
248768,1,1,1,15,,,1,,,,5
248773,2,1,1,15,,,1,,,,5
248778,3,1,1,15,,,1,,,,5
262890,3,10,1,,8,,,,,,20
19775,1,,1,15,,,4
21985,1,,1,12,,,4
279386,1,,25,12,,,4,,,,20
22568,1,,1,15,,,1
248206,3,10,1,,8,,,,,,20
6357,1,,35,15,4
8687,1,,1,12,,,4
248769,1,1,1,15,,,1,,,,5
248774,2,1,1,15,,,1,,,,5
248779,3,1,1,15,,,1,,,,5
5735,1,,1,12,,,4
248767,1,1,1,15,,,1,,,,5
248772,2,1,1,15,,,1,,,,5
248777,3,1,1,15,,,1,,,,5
262889,3,10,1,,8,,,,,,20
8527,1,,1,12,,,4
4482,1,,1,12,,,4
248766,1,1,1,15,,,1,,,,5
248771,2,1,1,15,,,1,,,,5
248776,3,1,1,15,,,1,,,,5
262888,3,10,1,,8,,,,,,20
282065,1,,1,12,,,4
10643,1,,1,12,,,4
4533,1,,1,12,,,4
5381,1,,1,12,,,4
5380,1,,1,12,,,4
4622,1,,1,12,,,4
5946,1,,1,12,,,4
5960,1,,1,12,,,4
18540,1,,1,12,,,4
23008,1,,1,12,,,1
23010,1,,1,12,,,1
23011,1,,1,12,,,1
23012,1,,1,12,,,1
23013,1,,1,12,,,1
23016,1,,1,12,,,1
22382,1,,1,12,,,4
249390,1,1,1,12,,,4
19125,2,,49,4,3,6,1
19128,2,,50,4,3,5,1
4871,1,,1,12,,,4,,,,20
6848,1,,1,12,,,4,,,,20
12260,2,34,39,2,15,13,2
275893,1,,1,15,,,,,,,20
5841,1,,1,12,,,4,,,,20
5840,1,,1,12,,,4,,,,20
6649,1,,10,12,,,4
273295,1,35,45,7,8,,,,,,20
4933,1,,9,4,1,16,1
1017,1,15,25,,5,,,,,,20
15796,2,,59,4,3,9,1
5569,,,20,15,,,,,,,5
4509,2,,40,4,2,10,1
217345,1,60,60,,8,,,8,,,20
10661,1,,1,12,,,4
12897,1,,1,12,,,4
231844,1,1,1,,8,,1
12762,1,,1,12
12765,1,,1,12,,,4
12766,1,,1,12,,,4
12768,1,,1,12,,,4
18922,1,,1,12,,,4
11115,1,,1,13
209846,1,,25,5,,,1
6462,1,,1,12,,,4
9327,2,,1,12,,,,,202,1
10655,1,,5,4,1,7,1
279947,1,,60,,8,,,,182,300,20
17760,1,,1,12,,,4
248975,1,,60,12,,,4
11103,1,,1,12,,,4
9655,2,,50,4,,11,1
5133,,,1,15,,,,,,,5
276235,1,,60,12,,,4,,,,8
7608,2,16,21,4,,23,2
4698,1,16,21,4,1,3
5049,1,,5,,8,,,,39,150
227451,1,1,1,15,,,1
3448,1,,15,,5,,,,,,20
15200,3,30,35,4,,2,1
16335,3,58,63,4,,2,1
18428,3,45,50,4,,2,1
2628,1,,1,12,,,4
19152,1,,1,,8,,1
19150,1,,1,,8,,1
4026,,38,43,2,3,26
19151,1,,1,,8,,1
250557,3,30,35,4,3,6,1
19546,3,58,63,2,15,13,1
19547,3,48,53,2,15,13,1
19548,3,38,43,2,15,13,1
19549,3,28,33,2,15,13,1
20443,3,18,23,2,15,13,1
250547,3,40,45,4,4,8,1
22140,1,,1,15,3,,,,,,20
22748,4,60,65,4,3,7,1
250567,3,35,40,4,3,10,1
250552,3,50,55,4,4,10,1
9664,2,,45,4,4,1,1
22753,4,60,65,4,4,7,1
22749,4,60,65,4,2,7,1
272434,3,60,65,4,7,28,1
22750,4,60,65,4,2,7,1
19538,3,58,63,4,,2,1
19539,3,48,53,4,,2,1
19540,3,38,43,4,,2,1
19541,3,28,33,4,,2,1
20444,3,18,23,4,,2,1
250577,3,42,47,4,4,3,1
260181,2,,52,4,4,5,1
22672,4,60,65,4,4,7,1
250562,3,47,52,4,4,8,1
273771,1,,55,12,,,4
22752,4,60,65,4,1,7,1
250572,3,50,55,4,4,6,1
250582,3,45,50,4,4,9,1
3743,2,,28,4,6,14,1
5614,2,,31,2,8,17,1
5067,1,,1,12,,,4
12781,3,52,57,2,4,13,2
272439,3,60,65,4,,12,1
16315,3,25,30,4,1,16,1
16336,3,40,45,4,1,16,1
16337,3,55,60,4,1,16,1
18448,3,58,63,4,3,9,1,4
18449,3,45,50,4,3,9,1,4
18454,3,58,63,4,2,9,1,1024
18455,3,45,50,4,2,9,1,1024
18452,3,58,63,4,2,9,1,8
18453,3,45,50,4,2,9,1,8
18445,3,58,63,4,4,9,1,3
18447,3,45,50,4,4,9,1,3
18456,3,58,63,4,1,9,1,400
18457,3,45,50,4,1,9,1,400
16342,3,58,63,4,1,16,1
18440,3,30,35,4,1,16,1
18441,3,45,50,4,1,16,1
16341,3,45,50,4,1,16,1
18427,3,30,35,4,1,16,1
18461,3,58,63,4,1,16,1
272451,3,45,50,4,1,16,1
12258,2,39,44,4,3,6,2
5339,1,,1,12,,,4,,,,20
3581,2,,18,2,15,13,1
18223,,,1,15,,,,,,,20
4548,2,,41,2,5,17,1,,202,100
7737,1,1,1,12,,,4
2694,2,,17,4,3,7,1
19235,3,,1,12
221296,3,,1,15
19274,3,,1,12
221305,3,,1,15
221287,3,,1,15
19283,3,,1,12
19264,3,,1,12
221278,3,,1,15
11392,,,1,15,,,,,,,5
207975,1,,1,15,,,1
207062,1,,1,15,,,1
204478,1,,1,15,,,1
206995,1,,1,15,,,1
10759,1,,1,12,,,4
204476,1,,1,15,,,1
235256,1,,1,12,,,1,,,,250
204477,1,,1,15,,,1
18142,1,1,60,12,,,1,,,,100
208610,1,,1,15,,,1
7099,,,1,15,,,,,,,5
206994,1,,1,15,,,1
208612,1,,1,15,,,1
5114,,,1,15,,,,,,,5
208611,1,,1,15,,,1
208159,1,,1,15,,,1
5457,1,,5,,8,,1,,,,10
208160,1,,1,15,,,1
3017,1,,1,12,,,4
5939,1,,8,4,2,10,1
279945,1,,60,,8,,,,165,300,20
11058,1,,1,12,,,4
11869,2,,53,4,,11,1
24232,,,1,15,,,,,,,20
277220,2,,45,4,2,3,1
4103,1,,1,13,,,4
19064,1,,1,12,,,4
5592,1,,11,4,3,6,1
210045,1,1,1,12,,,4,,,,20
253895,3,12,17,4,1,8,1
231837,2,1,1,12,,,4
253955,3,20,25,4,1,1,1
3856,2,35,40,2,1,17,2
270034,2,,27,4,3,10,1
253919,3,15,20,4,1,10,1
4373,2,,24,4,1,1,2,,202,120
253967,3,22,27,4,1,5,1
22638,3,55,60,15,,,1
4323,2,29,34,4,1,1,2
5040,1,27,32,2,15,13,4
253993,3,25,30,4,1,7,1
13207,1,,1,12,,,4
18173,2,,60,12,,,1
3824,1,24,34,,8,,,,,,5
6080,1,,1,12,,,4,,,,20
6048,1,17,27,,1,,,,,,5
253931,3,17,22,4,1,6,1
10285,1,,40,7,5,,,,,,20
945,1,1,1,2,7,21
7428,1,,30,7,6,,,,,,10
10031,2,43,48,4,1,8,2
10023,2,40,45,4,1,10,2
10025,2,44,49,4,1,1,2
10002,2,37,42,4,1,7,2
10004,2,38,43,4,1,20,2
10028,2,42,47,4,1,3,2
11000,1,,1,13,,,4
11885,1,,60,12
263307,2,,11,4,1,7,1
280347,1,,10,15,2,,1,,,,,,1308283
1210,2,,20,7,11,,,,,,20
14648,1,1,1,12,,,4
20524,3,,52,4,2,7,1
1075,1,,1,12,,,4,,,,20
3838,1,,1,12,,,4,,,,20
219404,1,,25,12,,,1
17756,1,,1,12,,,4,,,,20
18238,3,35,40,4,2,10,2
15822,2,,55,4,2,3,1
263418,1,,1,12,,,4
263491,1,,1,12,,,4
21522,4,60,76,2,15,13,1
6441,1,,1,12,,,4
227658,2,1,60,12,,,4,256
221491,2,,40,,8,,1
10462,2,,47,4,1,6,1
10461,2,,45,4,1,9,1
18802,1,,1,12,,,1,,,,5
9324,1,,1,12,,,4
16304,2,20,20,12,,,1
260800,1,1,35,,,,,,,,5
3922,1,,1,12,,,4
275390,2,,59,4,1,9,1
8363,1,,1,12,,,4
239011,5,,60,7,,,1,,,,20
227938,1,,50,12,,,4
227939,1,,50,12,,,4
17142,5,60,70,2,15,13,1
21891,4,60,75,4,,12,1
18762,3,,54,4,,23,1
10659,2,,57,4,,12,1
7813,1,1,1,12,,,4
12432,1,,1,12,,,,,,,20
12622,1,,1,12,,,4,,,,10
2515,1,10,15,6,2,24,,,,,200
1011,1,,8,2,,21,1
3301,,,1,15,,,,,,,10
5635,1,,15,7,11,,,,,,5
2225,1,,11,2,15,13,1
4017,,41,46,2,7,21
3135,1,11,16,2,16,25
263183,,,1,15,,,,,,,10
9468,1,,1,12,,,4
2138,,2,7,2,15,13
21622,4,60,78,2,7,21,1
279944,1,,4,,8,,,,164,20,20
16305,2,20,20,12,,,1
219414,1,,25,15,,,1
7666,2,37,37,12,,,1
7716,1,,1,12,,,1
7672,1,,1,12,,,4
7669,1,,1,12,,,4
7670,1,,1,12,,,4
7671,1,,1,12,,,4
215443,1,,40,12,,,1
285873,1,,1,12,,,4
191458,,60,60,4,,12,1
12957,1,,1,12,,,4
211482,1,,1,13,,,1
1353,1,,1,12,,,4
213105,2,,40,2,4,13,1
12904,2,61,61,4,1,1,2
9189,1,,1,12,,,4
22299,1,,1,15,3
4468,1,,1,12,,,4
279934,1,,1,12,,,4,,,,20
5128,,,1,15,,,,,,,5
20080,2,55,65,,8,,1
13545,1,,1,12,,,,,,,20
271722,1,1,1,4,5,6,1
271723,1,1,1,4,5,8,1
271724,1,1,1,4,5,16,1
271726,1,1,1,4,5,10,1
271727,1,1,1,4,5,1,1
271728,1,1,1,4,5,7,1
271730,1,1,1,4,5,3,1
271725,1,1,1,4,5,20,1
271729,1,1,1,4,5,5,1
271733,1,1,1,4,5,6,1
271734,1,1,1,4,5,8,1
271735,1,1,1,4,5,16,1
271737,1,1,1,4,5,10,1
271738,1,1,1,4,5,1,1
271739,1,1,1,4,5,7,1
271743,1,1,1,4,5,3,1
271736,1,1,1,4,5,20,1
271742,1,1,1,4,5,5,1
281288,2,,57,4,,11,1
271746,1,1,1,4,5,6,1
271747,1,1,1,4,5,8,1
271748,1,1,1,4,5,16,1
271750,1,1,1,4,5,10,1
271751,1,1,1,4,5,1,1
271752,1,1,1,4,5,7,1
271754,1,1,1,4,5,3,1
271749,1,1,1,4,5,20,1
271753,1,1,1,4,5,5,1
280729,1,1,1,4,5,19,1
280740,1,1,1,15,4,,1
3753,2,,34,4,2,6,1
3754,2,,33,4,2,10,1
1547,2,,30,4,6,14,1
259460,,1,1,4,6,14
12021,3,,54,4,4,8,1
272396,4,60,60,4,2,6,1,1024
18511,4,57,62,4,1,16,2
6566,1,19,24,4,1,3
11389,,,1,15,,,,,,,5
277238,2,40,45,4,4,9,1
5190,1,,1,12,,,4
220167,1,,1,12,,,4
228191,1,,1,12,,,4
2616,1,18,23,4,1,20
7558,2,20,25,4,,23,2
2676,1,,1,12,,,4,,,,20
276903,2,1,52,2,15,21,1
276904,2,1,52,4,,23,1
12060,1,,1,12,,,4
15797,2,,59,4,4,9,1
253899,3,12,17,4,1,8,1
253959,3,20,25,4,1,1,1
253923,3,15,20,4,1,10,1
253971,3,22,27,4,1,5,1
253997,3,25,30,4,1,7,1
250542,2,40,45,4,4,8,2
250540,2,40,45,4,4,5,2
250545,2,44,49,4,4,10,2
250543,2,43,48,4,4,1,2
250544,2,44,49,4,4,7,2
250541,2,40,45,4,4,3,2
253935,3,17,22,4,1,6,1
2870,3,24,29,4,3,5,2
9637,2,,45,4,4,8,1
16171,1,45,55,,5,,,,,,20
6529,1,,10,,8,,,,,,20
11939,,,1,15,,,,,,,20
5435,,,1,15,,,,,,,5
3786,,34,39,2,15,13
17057,1,,1,15,1,,,,,,20
286209,1,1,1,12,,,4,,,,20
4554,,,1,15,,,,,,,5
4536,1,1,5,,5,,,,,,20
779,,,1,15,,,,,,,5
1824,,18,23,2,1,17
9250,1,40,40,12,,,1
5076,1,,1,12,,,4,,,,20
3564,1,,1,12,,,4
216491,1,,1,,8,,1,,,,20
266891,1,,1,12,,,4
10738,1,,1,12,,,4
6178,1,,1,12,,,4
280179,1,10,1,12,,,1
280180,1,10,1,12,,,1
208007,1,,1,13
282286,1,,5,1,11,18,1
223323,1,,55,4,,4,1
22379,3,,65,2,15,21,1
11915,2,,55,4,6,14,1
11916,2,,55,4,2,3,1
11917,2,,55,4,1,9,1
2783,,17,22,2,3,26
1829,,24,29,2,7,21
11850,1,,5,4,1,16,1
3319,1,4,9,2,7,21
15810,1,20,25,2,6,17
2132,1,1,4,2,10,17
275892,1,,1,15,,,,,,,5
1812,,12,17,2,1,17
2131,1,1,3,2,7,13
22515,4,60,86,4,1,3,1
281278,2,,50,4,4,3,1
281277,2,,50,4,3,3,1
4127,2,,40,2,3,26,1
227552,,1,1,15,,,1
210188,,1,25,15,,,1
210147,1,1,1,,8,,,,,,5
16740,2,,31,4,1,10,1
16642,1,,1,12,,,1
16643,1,,1,12,,,1
16644,1,,1,12,,,1
16645,1,,1,12
16654,1,,1,12
16655,1,,1,12
16656,1,,1,12
16646,1,,1,12
16647,1,,1,12
16648,1,,1,12
16649,1,,1,12
16650,1,,1,12
16651,1,,1,12
16652,1,,1,12
16653,1,,1,12
281035,1,1,1,12,,,4
210146,1,1,1,,8,,,,,,20
257107,1,,1,12,,,4
254378,1,,1,12,,,4,,,,8
7679,1,,1,12,,,4,,,,20
15877,1,,1,12,,,4
21412,4,60,67,4,1,16,1,16
21418,4,60,67,4,1,16,1,256
1532,1,,1,12,,,4,,,,20
15405,2,,17,4,2,10,1
269000,1,,1,15,,,4
16001,1,,1,12,,,4
16003,1,,1,12,,,4
16002,1,,1,12,,,4
21392,4,60,70,2,,13,1,1
6299,1,1,5,,5,,,,,,20
3349,1,,1,12,,,4
15691,2,,38,2,3,26,1
3151,1,,10,4,3,5,1
4450,1,,1,12,,,4,,,,20
4458,1,,1,12,,,4
4467,1,,1,12,,,4
4440,1,,1,12,,,4
4648,1,,1,12,,,4
231789,1,,1,15,,,1
4453,1,,1,12,,,4
4466,1,,1,12,,,4
4640,1,,1,12,,,4
20810,1,,1,12,,,1
211448,1,,1,12,,,4
4995,1,,1,12,,,4
251924,1,,1,12,,,4,,,,20
20432,1,,1,12,,,,,,,20
20435,1,,1,12,,,,,,,20
20433,1,,1,12,,,,,,,20
20436,1,,1,12,,,,,,,20
8703,2,,45,12,,12,1,,164,185
23018,4,60,83,4,,11,1
21402,4,60,65,4,,11,1,4
21393,4,60,65,4,,11,1,1
21196,4,60,60,4,,11,1
21197,4,60,65,4,,11,1
21198,4,60,70,4,,11,1
21199,4,60,75,4,,11,1
21200,4,60,80,4,,11,1
21201,4,60,60,4,,11,1
21202,4,60,65,4,,11,1
21203,4,60,70,4,,11,1
21204,4,60,75,4,,11,1
21205,4,60,80,4,,11,1
21206,4,60,60,4,,11,1
21207,4,60,65,4,,11,1
21208,4,60,70,4,,11,1
21209,4,60,75,4,,11,1
21210,4,60,80,4,,11,1
9520,2,,41,2,15,13,1
20384,1,,1,12,,,,,,,200
20498,1,,55,7,6,,,,,,20
5058,1,,1,12,,,4,,,,20
17345,1,,1,12,,,4,,,,20
5855,1,,1,12,,,4,,,,20
5269,,,1,15,,,,,,,5
5854,1,,1,12,,,4,,,,20
22381,1,,1,12,,,4,,,,20
8072,1,1,1,13,,,4
6450,1,,1,,7,,,,2942,100,20
4306,1,,30,7,5,,,,,,20
7050,2,27,32,4,1,1,2
2913,2,,28,4,1,3,1
253973,1,,25,1,11,18,2
4291,1,,30,7,5,,,,,,20
15964,2,39,44,4,,23,2
16791,2,,38,4,1,9,1
253891,3,12,17,4,1,8,1
253951,3,20,25,4,1,1,1
253915,3,15,20,4,1,10,1
253963,3,22,27,4,1,5,1
253989,3,25,30,4,1,7,1
253927,3,17,22,4,1,6,1
2842,2,,10,7,7,,,,,,20
4404,1,,18,7,1,,,,,,20
12191,1,,1,12,,,4
2618,1,45,50,4,1,20
19714,3,58,61,12,,,,,,,250
5567,,,1,15,,,,,,,5
272014,2,,60,15,,2
2775,2,,10,7,7,,,,,,20
7342,1,,30,4,,11
6338,1,,20,7,12
20860,2,,1,12,,,,,,,250
22200,1,,1,15,,,1,,,,20
15869,2,,20,,8,,,,164,75,20
4128,2,,41,2,5,17,1
3463,2,,35,2,16,25,1
11522,1,,1,4,,23,4
3224,2,7,12,4,1,9,2
4379,2,21,26,2,3,26,2
15928,2,26,31,4,,23,2
277243,3,40,45,2,,13,1
3482,2,21,26,4,3,8,2
2869,2,21,26,4,3,5,2
3483,2,22,27,4,3,10,2
10423,2,26,31,4,3,7,2
3481,2,20,25,4,3,3,2
765,1,,5,7,9,,,,,,20
11472,1,,1,12,,,4,,,,10
274966,1,,1,12,,,4,,,,10
277242,2,40,45,4,4,8,1
211815,1,1,1,,8,,1
19506,1,,20,4,,19,1
211813,2,18,1,12,,,1
19213,2,,1,12,,,1,,,,250
11172,1,,1,12,,,4,,,,20
8344,1,,1,12,,,4
281145,1,18,1,15,4,,1
22380,3,,65,2,4,21,1
18952,1,,1,12,,,4
9744,1,7,12,4,1,9
10053,1,,47,4,,20
15933,2,10,15,4,,23,2
2216,,11,16,4,6,14
9745,1,6,11,4,1,16
9742,1,7,12,4,1,6
4565,1,1,6,2,15,13
6786,1,,10,4,,20
10284,1,,30,7,8,,,,,,20
9746,1,8,13,4,1,10
10047,2,10,15,4,1,7,2
256935,1,,5,1,,18,1
9542,1,,1,12,,,4
10046,1,4,9,4,1,8
10045,1,2,7,4,1,7
9544,1,,1,12,,,4
9547,1,,1,12,,,4
282422,1,,1,12
6497,1,,1,12,,,4
12635,1,,1,12,,,4
255716,1,,16,7,11,,,,,,20
9543,1,,1,12,,,4
9546,1,,1,,8,,4
9743,1,7,12,4,1,8
9545,1,,1,12,,,4
6488,1,,1,12,,,4
3421,1,,10,4,,23
4470,1,,5,7,11,,,,,,20
246770,1,1,1,12,,,4
246778,1,1,1,12,,,4
278081,1,,1,12,,,4
281043,1,,1,15,4,,1,,,,20
270113,2,,50,4,1,5,1
20737,1,,1,15,,,,,,,200
10443,1,40,48,12,,,1
215456,1,,1,15
213421,1,1,1,15,,,1
6486,1,,1,,8,,4,,,,20
4520,1,,1,12,,,4
3917,1,,1,12,,,4,,,,20
3918,1,,1,12,,,4,,,,20
33154,2,,1,15,2,,,,,,,,42609
260633,1,,25,,5,,,,,,20
210213,1,,1,13,,,1
19234,3,,1,12
221295,3,,1,15
19273,3,,1,12
221304,3,,1,15
221286,3,,1,15
19282,3,,1,12
19263,3,,1,12
221277,3,,1,15
12741,1,,1,12,,,4
191414,3,1,1,,8,,1,,,,20
14619,1,,1,12,,,4,,,,20
191477,4,60,60,15,,,1
191480,4,40,60,15,,,1
23193,4,60,60,15,,,1,,,,,,29059
2378,1,,1,12,,,4,,,,20
13704,1,,1,13,,,4
14644,1,,1,12,,,4
9634,2,,46,4,1,10,1
2596,1,,15,,5,,,,,,20
12753,2,,1,12,,,1,,,,10
1939,1,,1,12,,,4
20931,4,,1,12,,,1,1350
7005,1,1,4,2,14,13
252461,3,30,35,4,2,6,1
252528,3,35,40,4,2,10,1
252590,3,50,55,4,3,6,1
252564,3,40,45,4,3,8,1
252572,3,45,50,4,3,9,1
252586,3,50,55,4,3,10,1
252578,3,47,52,4,3,8,1
252568,3,42,47,4,3,3,1
3254,1,,1,12,,,4,,,,20
283389,1,,1,12
4971,2,,12,2,4,21,1
3079,2,,12,2,3,26,1
252520,3,30,35,4,2,6,1
252469,3,47,52,4,2,8,1
252540,3,45,50,4,2,9,1
252548,3,50,55,4,2,10,1
252525,3,35,40,4,2,10,1
252531,3,40,45,4,2,8,1
252535,3,42,47,4,2,3,1
252474,3,50,55,4,2,6,1
263432,2,,10,2,15,13,1
5045,1,35,45,,8
2066,1,3,8,2,,21
7388,1,,1,,8,,4
12956,1,,1,12,,,4
4984,2,,41,4,,23,1
18148,1,1,60,12,,,4
10420,1,,1,12,,,4
3739,2,,25,4,,11,1
5047,1,40,40,,8
208847,1,1,1,15,,,1,1
269257,1,,1,12,,,4,,,,20
5626,2,,20,2,1,17,1
10708,2,,52,4,,23,1
9521,2,,41,2,1,17,1
19705,2,,1,12,,,,,,,250
2466,1,,1,12,,,4,,,,20
1524,1,,1,12,,,4,,,,20
17003,2,,61,2,4,21,1
246164,2,,13,2,4,21,1
280449,1,,20,4,,19,1
263993,1,,1,12,,,4
252522,3,30,35,4,2,6,1
252471,3,47,52,4,2,8,1
252542,3,45,50,4,2,9,1
252550,3,50,55,4,2,10,1
252529,3,35,40,4,2,10,1
252532,3,40,45,4,2,8,1
252537,3,42,47,4,2,3,1
252476,3,50,55,4,2,6,1
252589,3,50,55,4,3,6,1
252563,3,40,45,4,3,8,1
252571,3,45,50,4,3,9,1
252585,3,50,55,4,3,10,1
252577,3,47,52,4,3,8,1
252567,3,42,47,4,3,3,1
257272,1,,5,4,3,6,1
19025,1,,1,12,,,4
257339,1,,10,4,1,9,1
263509,1,5,15,,5,,,,,,20
257344,2,,13,4,2,5,1
13853,1,,1,12,,,4,,,,15
19126,2,,49,4,4,10,1
19124,2,,48,4,4,7,1
19033,1,,1,12,,,4
16890,2,,24,2,7,13,1
23041,4,60,90,4,,12,1
11402,,,1,15,,,,,,,10
5689,1,,1,12,,,4
9598,2,,10,4,1,20,1
240945,1,1,1,,8,,,,,,20
17507,1,,1,12,,,1
21926,1,1,1,15,,,4
273002,1,,1,12,,,4
20766,1,,30,15
4875,,,1,15,,,,,,,5
3676,,,1,15,,,,,,,10
5784,1,,15,7,6,,,,,,10
273323,1,,1,12,,,4
249872,1,5,15,,5,,,,,,20
216951,1,,1,12,,,1
787,1,1,10,,5,,,,,,20
268814,,,1,15,,,,,,,5
3434,1,,7,,8,,1,,,,10
260632,1,,15,,5,,,,,,20
2102,1,1,1,11,3,18
276279,1,1,1,15,4,,1
5523,1,,10,7,11
11393,,,1,15,,,,,,,10
5571,1,,5,1,,18
828,1,,5,1,,18
21558,1,,1,15,3,,,,,,20
2719,1,,1,13,,,4
14343,3,,50,7,12,,,,,,20
4374,1,,29,,,,,,202,120,10
4496,1,,5,1,,18
15699,1,,1,15,,,1
6353,1,,15,15
3176,,,1,15,,,,,,,10
2764,,13,18,2,15,13
6889,1,,5,7,8,,,,,,20
4402,1,,25,7,11,,,,,,5
5134,1,,1,12,,,,,,,5
10978,3,,20,7,12,,,,,,20
11138,3,,30,7,12,,,,,,20
4302,2,7,12,2,15,13,2
5572,1,,5,1,,18
21559,1,,1,15,3,,,,,,20
2484,1,1,4,2,15,13
7279,1,1,5,11,3,18
4813,,,1,15,,,,,,,10
6354,1,,20,15,,,,,,,,1
5498,2,,15,7,11,,,,,,20
22202,1,,1,7,7,,,,,,20
5374,,,1,15,,,,,,,5
4656,1,1,5,,5,,,,,,20
21560,1,,1,15,3,,,,,,20
5439,1,1,5,11,2,18
11177,3,,40,7,12,,,,,,20
5124,,,1,15,,,,,,,10
805,1,,5,1,,18
21557,1,,1,15,3,,,,,,20
2219,,17,22,4,6,14
11966,1,,1,15
280567,1,1,1,,8,,1
19937,,,1,15,,,,,,,10
17008,1,28,28,15,,,1
4367,1,,20,,,,,,202,100,10
2133,1,1,5,4,6,14
17184,1,1,3,4,6,14
5441,1,1,5,11,3,18
4245,1,,25,1,,18
22243,2,,20,1,1,18,1,256
5465,1,,5,7,8,,,,,,20
4626,1,,1,12,,,4,,,,20
1167,1,5,10,4,6,14
17186,1,3,8,4,6,14
2947,1,1,3,2,16,25
2498,1,3,8,2,,13
1475,1,,1,7,11,,,,,,5
21561,1,,1,15,3,,,,,,20
2055,1,1,4,2,4,21
21562,1,,1,15,3,,,,,,20
1176,1,,8,,8,,1
1310,2,,20,4,2,7,1
18959,1,,1,12,,,4
6890,1,1,10,,5,,,,,,20
20452,1,45,55,,5,,,,,,20
232438,1,35,45,,8,,,,,,20
21072,1,10,20,,5,,,,,,20
278121,1,15,25,,5,,,,,,20
17523,2,,58,4,1,16,1
16992,2,,60,2,3,26,1
16993,2,,60,2,19,26,1
15736,1,,1,12,,,4
269504,1,,52,1,,18
7126,1,,1,12,,,4,,,,20
2410,1,,1,4,,23
21216,1,,1,15,,,1
17727,1,,1,15,,,1
17685,1,,1,15,,,1
17726,1,,1,15,,,1
21315,1,,1,15,,,1
21545,1,,1,12,,,4
6991,1,,1,12,,,4,,,,20
5659,1,,1,12,,,4,,,,20
5208,1,15,20,2,19,26
12529,1,,59,15,,,,,,,,,16450
277952,1,,10,12,,,4,,,,20
3972,,51,56,4,1,16
3976,,52,57,4,2,5
3969,,50,55,4,2,6
3970,,49,54,4,2,8
3971,,54,59,4,2,9
3973,,53,58,4,2,10
8753,,52,57,4,2,1
3974,,48,53,4,2,7
3975,,47,52,4,2,3
5568,1,13,18,6,3,24,,,,,200
4586,,,1,15,,,,,,,5
4552,,,1,15,,,,,,,10
257329,1,,9,4,1,6,1
5581,1,,5,2,10,17,1
3932,1,,1,12,,,4
4130,2,,50,4,,12,1
3935,1,20,25,2,7,21,4
270109,2,,50,4,,11,1
270037,2,,28,4,2,7,1
268796,1,1,1,15,,,4,,,,8
213527,1,1,40,12,,,4
19026,1,,50,,8,,,,,,10
277228,2,40,45,4,3,3,1
5814,2,,30,4,2,5,1
4104,1,,1,12,,,4,,,,20
1476,,,1,15,,,,,,,5
9330,1,,1,12,,,4
4538,1,15,25,,5,,,,,,20
265357,1,,1,12,,,4
11871,2,,54,4,2,3,1
3619,1,,1,12,,,4
8391,1,1,1,12,,,,,,,20
10548,1,40,48,,14,,,,,,5
6173,1,,5,4,1,8,1
17202,1,,5,15,3,,,,,,20
21309,1,,1,15,3,,3,,,,,,26469
17716,1,,38,,14,,,,202,190
2114,1,3,8,4,1,20
269830,1,,20,15,2,,,,,,,,1286629
3910,1,,1,12,,,4,,,,20
6684,1,,1,12,,,4
5897,1,,1,12,,,4
250066,1,45,55,,5,,,,,,20
5019,1,,1,12,,,4,,,,20
4601,1,35,45,,5,,,,,,20
4582,1,,1,12,,,,,,,5
246885,1,1,1,12,,,4
5468,1,,15,7,8,,,,,,10
80,1,,5,4,1,8,1
2817,2,,12,4,2,5,1
280087,1,,1,12,,,4,,,,20
3402,,,1,15,,,,,,,5
280088,1,,5,1,,18,1
16661,2,,27,4,1,16,1
4919,1,,5,4,1,6,1
4915,1,,5,4,1,8,1
4916,1,,5,4,1,5,1
15874,1,,1,13,,,4
15924,1,,1,12,,,4,,,,10
4312,2,11,16,4,1,8,2
274747,2,30,35,4,1,8,1
6549,1,9,14,4,1,16
277235,2,,45,4,4,1,1
18954,1,,1,12,,,4
10505,1,,35,7,1,,,,,,20
2510,1,1,3,2,3,26
257337,1,,10,2,4,21,1
11725,1,,1,12,,,4,,,,20
10507,1,,35,,,,,,202,175,20
7966,1,,35,7,7,,,,,,20
3851,2,26,31,2,5,17,2
1158,1,,10,2,4,21,1
7964,1,25,35,,8,,,,,,20
3033,1,25,30,6,3,24,,,,,200
7912,1,,35,7,7,,,,,,20
7965,1,25,35,,8,,,,,,20
275940,,,1,15,,,,,,,20
4261,2,5,10,4,1,7,2
277219,2,,30,4,2,1,1
11367,1,,1,12,,,4
1409,1,,1,12,,,4
266895,1,,1,12,,,4
1407,1,,1,12,,,4
4782,2,13,18,4,1,20,2
13356,1,,1,12,,,1,,,,20
13815,1,,1,12,,,4
286300,,,1,15,,,,,,,20
265738,1,,1,12,,,4,,,,20
3713,1,,30,7,11,,,,,,20
3729,1,15,25,,5,,,,,,20
225675,1,1,1,15,,,1
6492,1,,1,12
6914,1,,1,12,,,4,,,,20
9882,2,38,43,4,,23,2
22062,3,,65,4,1,6,1
22063,3,,65,4,1,9,1
22064,4,,60,4,1,8,1
22065,4,,60,4,1,1,1
22066,4,,55,4,1,10,1
22067,3,,66,4,1,7,1
22068,3,,65,4,1,3,1
22069,4,,60,4,1,20,1
263310,2,,11,4,1,10,1
22229,1,,1,12,,,4
3788,1,35,40,4,,12,,16
11083,1,,25,7,12,,,,,,20
3912,1,,1,12,,,4
20475,1,,1,,8
231800,1,1,1,15,,,1
231799,1,1,1,15,,,1
231798,1,1,1,15,,,1
208743,1,1,1,15,,,1,256
231792,1,1,1,15,,,1
209045,1,1,1,15,,,1,257
231797,1,1,1,15,,,1
21340,2,,52,1,1,18,2,256
6265,1,,10,15,1,,1
12847,1,,1,12,,,4
211427,3,,1,12
13624,1,,1,12,,,4
13752,1,,1,12,,,4
19774,2,,50,7,11,,,,,,20
22086,3,,65,4,4,6,1
22087,4,,60,4,4,8,1
22088,3,,65,4,4,9,1
22089,4,,60,4,4,5,1
22090,4,,55,4,4,10,1
22091,4,,60,4,4,1,1
22092,3,,66,4,4,7,1
22093,3,,65,4,4,3,1
271804,3,35,42,2,4,21,1
249393,3,25,30,2,10,17,1
16893,1,,40,,8,,1
277212,2,40,45,4,1,3,1
268421,1,1,1,12,,,4
274939,2,,40,4,3,7,1
20640,2,,45,4,4,1,1
20641,2,,45,4,1,8,1
20519,1,,1,12,,,4,,,,20
7968,1,,1,12,,,4
3703,1,,1,,5,,,,,,10
277981,2,1,44,4,,2,1
274749,3,30,35,4,,2,1
10821,2,,15,4,1,16,1
272977,1,55,55,12,,,4
209056,1,1,1,15,,,1,384
12296,2,,17,2,19,26,1
9363,1,,1,15,,,1
11940,,,1,15,,,,,,,20
1282,2,,33,4,3,1,1
22001,3,,65,4,4,3,1
277279,1,,60,12,,,4,,,,30
11109,1,1,5,,5
5803,1,,1,12,,,4,,,,20
4556,,,1,15,,,,,,,5
19807,1,,45,15,4,,1,,,,40
238641,2,55,65,,8,,,,,,20
277714,3,,1,15,2,,1,,,,,,1302650
277717,3,,1,4,,19,1
1453,1,,1,12,,,4
259226,1,1,1,12,,,4,,,,20
272180,2,1,43,2,7,13,1
260629,1,1,1,,5,,,,,,20
9653,2,,50,4,1,1,1
221487,2,1,50,,8,,1,128,,,,,401754
225689,2,1,60,,8,,1,128,,,,,401722
211691,2,1,25,,8,,1,128,,,,,401757
211386,2,1,25,9,,,1,128,,,,,425171
223147,2,1,50,,8,,1,128,,,,,429311
209028,2,,10,15,,,1,128
208853,2,1,10,9,,,1,128,2851,1,,,401752
203748,2,1,10,9,,,1,128,,,,,401759
203751,2,,10,15,,,1,128
235597,2,1,1,,8,,1,128,,,,,429304
203749,2,1,10,9,,,1,128,,,,,415942
203747,2,1,10,9,,,1,128,2851,1,,,401765
225690,2,1,60,,8,,1,128,,,,,440858
203745,2,1,10,9,,,1,128,2851,1,,,401760
235598,2,1,1,,8,,1,128,,,,,425170
210179,2,,10,15,,,1
208799,2,1,10,,8,,1,128,,,,,415936
203746,2,1,10,9,,,1,128,2851,1,,,401768
211514,2,1,25,,8,,1,128,,,,,415939
203752,2,,10,15,,,1,128
213112,2,1,40,,8,,1,128,,,,,401763
221480,2,1,50,,8,,1,128,,,,,429308
225691,2,1,60,,8,,1,128,,,,,401764
208753,2,1,10,9,,,1,128,,,,,401767
210654,2,1,25,9,,,1,128,,,,,401761
203753,2,,10,15,,,1,128
235599,2,1,1,,8,,1,128,,,,,429306
208754,2,,10,15,,,1,128
210655,2,,10,15,,,1
4684,1,8,13,4,1,6
2971,1,9,14,4,1,8
3643,1,9,14,4,1,9
4683,1,8,13,4,1,16
2972,1,9,14,4,1,10
15926,2,12,17,4,,23,2
250934,1,25,5,,1,,,,,,20
6677,2,,26,2,19,26,1
10502,2,,43,4,1,1,2,,202,215
15999,2,,54,4,1,1,2,,202,270
14395,1,,1,12,,,4
5522,1,,36,4,,,1
216635,2,,1,12,,,1
19304,1,5,15,,5,,,,,,20
12216,1,25,35,,5,,,,,,20
2680,1,1,10,,5,,,,,,20
17408,1,35,45,,5,,,,,,20
249875,1,35,45,,5,,,,,,20
4328,2,31,36,4,1,6,2
3174,1,,10,7,8,,,,,,10
4428,,,1,15,,,,,,,5
17222,1,35,45,,5,,,,,,20
4321,2,23,28,4,1,8,2
3328,1,4,9,4,1,20
3182,1,,20,7,5,,,,,,20
4320,3,20,25,4,1,8,2
276891,2,,29,1,,18,1
276892,2,,29,1,11,18,1
1187,2,27,33,,8,,1
280911,1,,1,12,,,4,,,,5
13822,,48,53,2,15,13
3329,1,6,11,2,4,21
11391,,,1,15,,,,,,,10
8957,1,45,55,,5,,,,,,20
279943,1,,28,,8,,,,197,140,20
254687,,,1,2,10,17,1
12530,1,,1,12,,,4,,,,20
4792,2,18,23,4,1,16,2
6720,2,,37,4,2,1,1
276783,1,,1,12,,,1
4488,1,,1,12,,,4
4490,1,,1,12,,,4
9686,2,,51,2,4,21,1
20079,2,55,65,,8,,1
2922,1,15,20,4,,12,,16
281323,2,,27,4,3,6,1
276541,4,60,61,4,3,8,2,64
276539,4,60,61,4,3,10,2,64
276538,4,60,61,4,3,7,2,64
276540,4,60,61,4,3,3,2,64
20481,3,57,62,4,3,9,2
20479,3,57,62,4,3,5,2
20480,3,57,62,4,3,10,2
258051,,,60,15,,,,,,,5
22726,5,60,60,15,,,1,1424,,,40
239012,5,,60,7,,,1,,,,20
18659,4,60,71,12,,,1
228749,4,60,71,12,,,1
2485,1,1,3,2,4,21
9590,1,,1,12,,,4,,,,2
7098,,,1,15,,,,,,,5
4020,,44,49,2,1,17
3916,1,,1,12,,,4,,,,20
4606,1,15,25,,5,,,,,,20
8431,1,,1,12,,,4
5341,2,,15,4,2,5,1
11507,1,,1,12,,,4,,,,20
1467,1,,1,12,,,4,,,,20
6887,1,35,45,,5,,,,,,20
11804,1,,1,12,,,4
15722,1,,1,12,,,4
44803,2,,1,4,5,1,2
13847,1,,25,15,,23
13848,1,,25,15,,23
13846,1,,25,15,,23
13849,1,,25,15,,23
11474,1,,47,15,,,,,,,,,15067
16990,2,,27,4,1,16,1
5205,1,5,15,,8,,,,,,10
5917,1,,1,12,,,4
4879,,,5,15,,,,,,,5
4951,1,1,7,4,2,6
226201,1,,50,12,,,4
286314,,,1,15,,,,,,,20
43,1,,1,4,1,8
44,,1,1,4,1,7
6118,,1,1,4,1,7
236356,2,,61,15,,,1
236383,2,,61,15,,,1
236394,2,,61,15,,,1
45,1,,1,4,,4
6117,1,,1,4,,4
2688,1,,1,,8
17115,1,10,1,12,,,1
17116,1,10,1,12,,,1
11386,,,1,15,,,,,,,10
4789,2,13,18,4,2,8,2
21935,1,,1,12,,,4,,,,20
22289,1,,1,15,3
22733,5,,1,12,,,4
238347,1,1,1,12,,,4
260207,2,,55,2,10,17,1
277253,2,,43,2,10,17,1
10464,1,,1,12,,,4
15106,2,,40,2,10,17,1,256
10826,2,,48,2,10,17,1
15105,2,,40,2,10,17,1,256
254692,1,,1,12,,,4
7733,1,,1,12,,,4
12252,2,34,39,2,10,17,2
271797,2,35,38,2,10,17,1
15109,3,,25,2,10,17,1,256
275291,2,,58,2,10,17,1
267079,2,,60,12,,,4
5613,2,,23,2,10,17,1
277973,1,,1,12,,,4
5471,1,,23,7,8,,,,,,20
274035,2,,57,4,1,16,1
257332,1,,10,2,15,13,1
4801,1,,1,12,,,4,,,,20
252521,3,30,35,4,2,6,1
252526,3,35,40,4,2,10,1
252588,3,50,55,4,3,6,1
252562,3,40,45,4,3,8,1
252570,3,45,50,4,3,9,1
252584,3,50,55,4,3,10,1
252576,3,47,52,4,3,8,1
252566,3,42,47,4,3,3,1
4831,2,21,26,4,2,7,2
250599,4,56,61,4,4,1,2
3457,2,,18,4,1,7,1
1818,,19,24,2,8,17
10444,1,1,1,12,,,4
4263,1,5,10,4,6,14
4406,1,10,22,,14,,,,,,5
4329,2,35,40,4,1,6,2
219454,1,,50,15,,,,,,,20
4646,1,,1,12,,,4
7910,2,,50,7,11,,,,,,20
11291,1,,30,7,11,,,,,,20
219488,1,,50,12,,,1
22227,1,,1,12,,,4
9660,2,,43,4,1,16,1
219487,1,,50,15,,,,,,,20
219486,2,,50,15,,,,,,,20
9306,1,,1,12,,,4
5609,2,,22,4,2,6,1
279247,4,60,65,4,7,28,2
4939,2,,11,2,8,17,1
260827,2,55,60,,14,,,,202,250
22728,2,,55,15,4
16170,1,15,25,,5,,,,,,20
250071,1,45,55,,5,,,,,,20
17411,1,,1,12,,,4
17403,1,,15,,5,,,,,,20
274755,2,50,55,4,1,10,1
5123,,,1,15,,,,,,,5
3859,1,,35,7,7,,,,,,20
7963,2,35,40,4,3,5,2
4637,2,,40,15,,,,,,,,175
7922,2,40,43,4,4,1,2
250605,2,32,37,2,6,17,2
6041,1,,38,,6,,,,164,190,5
15207,2,,20,4,6,14,1
2999,1,,1,12,,,4
6360,2,20,25,2,4,13,2
10707,2,,52,4,4,8,1
5837,1,,1,12,,,4
11187,1,,5,4,1,9,1
4015,,57,62,4,3,5
4008,,58,63,4,3,6
4009,,60,65,4,3,8
4010,,61,66,4,3,9
4011,,63,68,4,1,16
4012,,62,67,4,3,10
4013,,59,64,4,3,7
4014,,64,69,4,3,3
250483,2,20,25,4,3,8,2
250487,2,25,30,4,3,5,2
250485,2,21,26,4,3,10,2
250484,2,21,26,4,3,7,2
250486,2,22,27,4,3,3,2
7100,,,1,15,,,,,,,5
5602,,,1,15,,,,,,,10
2785,,23,28,2,2,15
2494,1,3,8,2,15,13
254679,,60,69,2,2,15,1
4948,2,,11,2,4,21,1
18962,1,,1,12,,,4
15465,2,,28,2,19,26,1
20604,1,,1,12,,,4
3360,1,25,30,4,,23,1
1817,,14,19,2,7,21
267415,1,,1,12,,,4,,,,20
247839,1,,1,12,,,4,,,,8
247805,1,,1,12,,,4,,,,20
280806,1,,1,12,,,4,,,,20
265065,1,,1,12,,,4
279383,1,1,30,12,,,4,,,,15
275709,1,,1,12,,,4
265358,1,,1,12,,,4,,,,40
252760,1,,1,12,,,4,,,,10
277953,1,,1,12,,,4,,,,20
5061,1,,1,12,,,4,,,,20
256892,1,1,1,12,,,4,,,,20
267489,1,,60,12,,,4,,,,20
17662,1,,1,12,,,4
274023,3,1,1,4,5,1,1
280841,1,,1,12,,,4,,,,10
9245,1,,1,12,,,4
9244,1,,1,12,,,4
3741,2,,24,4,2,8,1
281259,2,,50,4,4,8,1
4877,,,1,15,,,,,,,5
2900,1,,10,4,6,14,1
10556,1,,1,12,,,4
3787,,35,40,2,4,21
781,1,4,9,2,4,21
15199,1,,40,4,,19,1
272450,1,,40,4,,19,1
285952,1,,1,12,,,4
281358,1,,1,13,,,1,,,,5
6724,6,1,1,4,,11
6728,6,1,1,4,,11
6708,6,1,1,4,,11
6711,6,1,1,4,,11
6707,6,1,1,4,,11
6698,6,1,1,4,,11
5233,1,,1,12,,,4
4034,1,,1,12,,,4
20858,2,,1,12,,,,,,,250
1383,1,,5,2,,21,1
1828,,22,27,2,1,17
286360,1,1,1,12,,,4
15963,2,34,39,4,,23,2
20375,1,,1,12,,,4,,,,20
20374,1,,1,12,,,4,,,,20
20373,1,,1,12,,,4,,,,20
13422,1,,45,7,11,,,,,,20
13423,1,,50,7,11,,,,,,20
239218,5,,60,12,,,4
6648,1,,4,12,,,4
2268,1,5,10,2,7,21
5109,1,12,17,4,1,5
5582,1,,1,12,,,4,,,,20
277917,1,,1,12,,,4,,,,20
277915,1,,1,12,,,4,,,,6
270104,2,,50,4,2,8,1
5345,2,,14,2,5,17,1
220349,1,,50,5,,,1
229362,1,1,1,15,,,1
17423,1,,1,12,,,1,,,,100
12632,3,54,59,4,3,10,2
4747,1,,1,12,,,4
21372,4,60,81,4,3,1,1,64
21373,4,60,78,4,3,8,1,64
21374,4,60,88,4,3,5,1,64
21375,4,60,81,4,3,7,1,64
21376,4,60,78,4,3,3,1,64
250617,3,58,63,2,1,17,2
10039,2,45,50,4,1,8,2
10011,2,39,44,4,1,10,2
10032,2,43,48,4,1,1,2
10010,2,39,44,4,1,7,2
10038,2,44,49,4,1,3,2
10020,2,40,45,4,1,5,2
221544,1,1,1,15,,,1
6794,2,,40,4,2,10,1
279186,1,1,1,12,,,4
17353,1,,1,12,,,1
17849,1,,1,12,,,4
19030,4,60,60,15,5,,1,,,,,,23510
17823,1,,1,12,,,4
19045,3,,1,,8,,1
19032,1,,20,4,,19,1
19094,3,55,60,4,1,6,1
17328,1,,1,12,,,1,,,,100
17691,2,,60,4,,12,1
17900,2,,60,4,,12,1
17901,2,,60,4,,12,1
17902,3,,60,4,,12,1
17903,3,,60,4,,12,1
17904,4,,60,4,,12,1
19093,3,55,60,4,2,6,1
17327,1,,1,12,,,1,,,,100
19092,3,55,60,4,3,6,1
19091,3,55,60,4,4,6,1
19086,3,55,60,4,1,16,1
19098,3,55,60,4,,2,1
17306,1,,1,12,,,1,,,,100
19084,3,55,60,4,1,16,1
17326,1,,1,12,,,1,,,,100
19097,3,55,60,4,,2,1
17689,1,,1,12,,,1
5998,1,,1,12,,,4
23053,4,60,92,4,,2,1
16997,3,,62,2,19,26,1
252492,3,15,20,4,2,5,1
252432,3,12,17,4,2,6,1
252443,3,17,22,4,2,8,1
252498,3,15,20,4,2,10,1
252514,3,25,30,4,2,1,1
252506,3,20,25,4,2,1,1
252518,3,25,30,4,2,7,1
252502,3,20,25,4,2,7,1
252510,3,22,27,4,2,5,1
272399,4,60,60,4,3,6,1,64
15056,3,52,57,4,2,5,2
21278,3,57,62,4,2,10,2
15057,3,50,55,4,2,7,2
15058,3,54,59,4,2,3,2
4952,1,,15,,8,,1,,,,10
19104,3,60,65,2,4,13,1
748,1,,1,12,,,4
1707,1,25,35,,5,,,,,,20
1360,1,,10,4,3,10,1
11442,1,,1,15,,,4
15446,1,,1,12,,,1
22131,1,1,1,15,3
6084,2,,13,4,3,7,1
22143,1,,1,15,3,,,,,,20
275685,2,,59,4,,11,1
277648,1,,10,15,4,,1
12585,1,,65,15,,,1
20492,1,,1,12,,,4
22285,1,,1,15,3
269683,3,40,40,15,5,,3,,,1,,,1286026
13823,,46,51,2,10,17
1408,1,,1,12,,,4
250621,3,10,15,4,3,8,1
10940,1,,10,7,12,,,,,,20
228144,1,,50,12,,,1
2563,1,,1,12,,,4
16782,2,21,21,12,,,1
20639,4,60,72,4,4,7,1
12292,1,,1,12,,,4
3820,1,,20,7,9,,,,,,20
17035,1,,30,15,1,,,,,,20
249274,2,,60,7,9,,,,,,20
3984,,59,64,4,2,5
3977,,58,63,4,2,6
3978,,64,69,4,2,8
3979,,62,67,4,2,9
3980,,57,62,4,1,16
3981,,63,68,4,2,10
3982,,61,66,4,2,7
3983,,60,65,4,2,3
13223,1,,1,12
13180,1,,1,12,,,1,,,,50
226472,1,1,1,15,,,1
19574,2,,60,4,,2,1,1
19575,3,,60,4,,2,1,1
19576,3,,68,4,,2,1,1
9683,2,,50,2,10,17,1
4837,2,25,30,4,,23,2
2818,2,,15,4,2,7,1
5469,1,,10,7,8,,,,,,20
5477,1,1,10,,5,,,,,,20
3411,1,,1,12,,,4,,,,20
21366,4,60,81,4,3,1,1,4
21365,4,60,78,4,3,8,1,4
21370,4,60,88,4,3,5,1,4
21368,4,60,81,4,3,7,1,4
21367,4,60,81,4,3,3,1,4
3071,1,,12,2,,21,1
729,1,,10,7,8,,,,,,20
2672,1,,5,7,8,,,,,,20
21552,1,35,45,,5,,,,,,20
4506,1,,1,12,,,4,,,,20
270068,2,,39,4,3,9,1
4741,2,,37,4,3,7,1
270073,2,,40,4,3,9,1
270056,2,,37,4,1,7,1
270057,2,,37,4,2,7,1
6453,1,,26,,8,,,,,,20
6365,1,5,10,2,20,17,,,356,10
3466,1,,25,7,11,,,,,,10
213701,1,1,1,15,,,1,,,,10
4636,2,,35,15,,,,,,,,125
12639,4,57,62,4,4,10,2
9666,2,,50,4,3,6,1
280312,2,40,45,4,3,1,1,,202,200
2464,1,32,37,4,2,6
1913,2,7,12,2,4,21,2
2467,1,32,37,4,2,8
2468,1,32,37,4,2,9
2463,1,32,37,4,2,5
2469,1,32,37,4,2,10
3890,1,32,37,4,2,1
6524,1,17,22,4,2,5
2465,1,32,37,4,2,7
15695,2,,38,4,6,14,1
216619,2,,33,,8,,1,,,,30
15790,1,,1,12,,,4
260628,1,45,55,,5,,,,,,20
3834,1,,8,4,1,7,1
7134,1,,1,12,,,4,,,,20
20583,2,,45,4,5,1,2
20584,2,,45,4,5,1,2
20585,2,,45,4,5,1,2
20586,2,,45,4,5,1,2
20587,2,,45,4,5,1,2
20588,2,,45,4,5,1,2
20589,2,,45,4,5,1,2
20590,2,,45,4,5,1,2
16884,1,,40,15,,,,,,,,175
2327,1,5,10,4,2,9
6355,1,,30,15,,,,,,,,70
246213,1,,1,12,,,4,,,,15
1652,1,,35,1,,18
20591,2,,45,4,5,1,2
20592,2,,45,4,5,1,2
20593,2,,45,4,5,1,2
20594,2,,45,4,5,1,2
20595,2,,45,4,5,1,2
20596,2,,45,4,5,1,2
20597,2,,45,4,5,1,2
20598,2,,45,4,5,1,2
11306,2,27,32,2,2,15,2
274617,1,,55,12,,,4,,,,20
19431,4,60,75,4,,12,1
18633,1,5,15,,5,,,,,,20
3427,1,,40,4,,4
6384,1,,25,4,,4
6385,1,,25,4,,4
4330,1,,22,4,,4
281314,3,,32,2,15,13,1
274757,2,50,55,4,3,6,1
6623,1,,1,12,,,4
2685,1,15,25,,5,,,,,,20
17182,5,60,80,2,5,17,1
249410,2,,25,7,11,,,,,,20
17193,4,60,67,2,5,17,2
17203,4,,60,7,7,,,,,,20
206388,2,1,1,4,9,28,1,64,,,,,425344
4432,1,,1,12,,,4
23224,1,,1,,8
275668,2,,59,4,1,16,1
250101,,1,1,2,6,17
209778,1,1,1,12,,,4,,,,20
4958,1,,8,4,1,16,1
275927,1,,1,12,,,4,,,,20
274751,2,40,45,4,2,3,1
276754,3,,55,4,6,14,1
6146,1,,1,12,,,4,,,,20
8838,1,,46,7,9,,,,,,20
286359,1,1,1,12,,,4
249869,1,35,45,,5,,,,,,20
20649,2,,60,4,,2,1
238639,1,55,65,,8,,,,,,20
5165,1,,1,12,,,,,,,20
6849,1,,1,12,,,4,,,,20
5734,1,,1,12,,,4
9328,1,,1,12,,,4
5878,1,,1,,8,,,,,,20
11834,1,,1,12,,,4,,,,20
184938,2,,60,,8,,1
247242,1,35,45,,1,,,,,,5
250942,1,45,55,,1,,,,,,20
17349,1,35,45,,1,,1,,,,10
3928,1,35,45,,1,,,,,,5
288896,1,1,10,,1,,,,,,20
17352,1,35,45,,1,,1,,,,10
13443,1,41,51,,1,,,,,,5
288897,1,1,10,,1,,,,,,20
250948,1,45,55,,1,,,,,,20
255718,1,,36,7,11,,,,,,20
250936,1,45,55,,1,,,,,,20
252595,2,51,56,4,3,6,2
252574,2,46,51,4,3,8,2
252582,2,50,55,4,3,9,2
252597,2,52,57,4,3,1,2
252580,2,48,53,4,3,7,2
252601,2,56,61,4,3,8,2
252592,2,51,56,4,3,3,2
252599,2,54,59,4,3,5,2
1922,1,,1,12,,,4
22679,3,,60,1,,18,1
217014,2,,40,,8,,1
237263,2,,40,,8,,1
275019,1,,1,12,,,4
4629,1,,1,12,,,4,,,,20
211365,2,1,10,7,11,,1
211367,2,1,10,7,11,,1
211368,2,1,10,7,11,,1
211839,2,1,25,7,11,,1
211840,2,1,25,7,11,,1
211841,2,1,25,7,11,,1
217337,2,1,40,7,11,,1
217338,2,1,40,7,11,,1
217339,2,1,40,7,11,,1
221008,2,1,50,7,11,,1
221009,2,1,50,7,11,,1
221010,2,1,50,7,11,,1
237504,2,1,50,7,11,,1
210772,2,1,10,7,11,,1
6810,1,,1,12,,,4
276274,3,1,25,4,1,8,1
278225,1,,1,12,,,4,,,,20
255722,1,,58,7,11,,,,,,10
268816,1,1,1,12,,,4
10827,2,,48,4,2,5,1
229415,1,,1,12,,,4
227748,1,,50,12,,,4
271806,2,1,43,4,,2,1
274411,1,,1,12,,,4
237196,1,,1,13,,,4,,,,5
254676,1,,1,12,,,4,,,,20
237230,1,,1,13,,,4,,,,5
274754,3,40,45,4,,11,1
231732,2,1,71,12,,,4,256,,,5
273294,1,1,1,12,,,4
215425,1,1,1,15,,,1
270052,2,,35,4,,11,1
4505,2,,31,4,1,7,1
277245,3,40,45,2,4,13,1
272430,3,60,65,4,8,28,1
275608,3,53,58,4,1,6,2
275609,3,53,58,4,1,8,2
275607,3,53,58,4,1,10,2
9636,2,,45,4,1,6,1
270334,1,,1,4,,4,1
1708,1,25,35,,5,,,,,,20
22239,1,,1,,8,,1,,,,20
265808,1,,1,12,,,4,,,,8
267341,1,55,60,,5,,,,,,20
18788,4,60,60,15,5,,3,,,1,,,23241
7391,2,35,40,4,2,8,2
18786,4,60,60,15,5,,3,,,1,,,23238
18777,4,60,60,15,5,,3,,,1,,,23229
269671,4,60,60,15,5,,3,,,1,,,1286011
18508,3,57,62,4,3,9,2
18787,4,60,60,15,5,,3,,,1,,,23239
18772,4,60,60,15,5,,3,,,1,,,23225
18789,4,60,60,15,5,,3,,,1,,,23242
18790,4,60,60,15,5,,3,,,1,,,23243
18776,4,60,60,15,5,,1,,,1,,,23227
19872,4,60,60,15,5,,1,,,,,,24242
269673,4,60,60,15,5,,3,,,1,,,1286021
269678,4,60,60,15,5,,3,,,1,,,1286022
274933,4,60,60,15,5,,3,,,1,,,1295683
18773,4,60,60,15,5,,3,,,1,,,23223
18785,4,60,60,15,5,,3,,,1,,,23240
18778,4,60,60,15,5,,3,,,1,,,23228
18774,4,60,60,15,5,,3,,,1,,,23222
19902,4,60,60,15,5,,1,,,,,,24252
274387,4,60,65,6,2,24,1,,,,200
1400,1,2,12,,8
20081,2,55,65,,8,,1
2459,1,5,15,,1,,,,,,5
287975,1,1,15,,1,,1,,,,20
288898,1,1,10,,1,,,,,,20
6745,2,,33,4,1,16,1
274388,4,60,65,6,3,24,1,,,,200
250072,1,45,55,,5,,,,,,20
2452,1,,15,7,9,,,,,,20
6372,1,10,20,,1,,,,,,5
268521,1,,1,12,,,4
255645,1,,1,7,11,,,,,,5
4807,1,,1,12,,,4
4977,2,,41,2,7,21,1
281289,2,,13,4,1,16,1
4793,2,19,24,4,1,16,2
22757,3,60,70,4,1,1,2
11308,2,44,49,2,2,15,2
22758,3,60,70,4,1,3,2
22756,3,60,70,4,1,5,2
286291,,,1,15,,,,,,,20
17033,1,,30,15,1,,,,,,5
220169,1,,1,12,,,4
21177,1,,60,15,1,,,,,,100
6866,1,12,12,12,,,1
14625,1,,1,12,,,4
10552,1,,1,12,,,4
210044,1,1,1,12,,,1,1024
210043,1,1,1,12,,,1,1024
210026,1,1,1,12,,,1,1024
19783,3,60,60,15,,,1,2
17124,1,,1,12,,,1,,,,100
17347,2,,1,12
3601,1,,1,12,,,4
275706,1,,1,12,,,4
206391,2,3,5,4,9,28,1,64,,,,,410105
1196,1,9,14,2,1,17
191481,4,,1,4,,19,1
11364,1,,1,4,,19,1
22999,1,,60,4,,19,1
215450,1,,20,4,,19,1
7516,1,,1,,8,,1
251486,2,,24,4,1,9,1
1032,1,8,8,9,,,,576
5702,1,18,18,9,,,,576
4171,1,28,28,9,,,,576
4181,1,38,38,9,,,,576
4170,1,30,30,9,,,,576,,,,,556
10538,1,,1,12,,,4
1035,1,10,10,9,,,,576,,,,,2008
1603,1,40,40,9,,,,576
9183,1,40,40,9,,,,576
9133,1,46,46,9,,,,576
9157,1,54,54,9,,,,576
4189,1,32,32,9,,,,576,,,,,421
9102,1,40,40,9,,,,576,,,,,945
9140,1,48,48,9,,,,576,,,,,945
9167,1,56,56,9,,,,576,,,,,945
238244,1,1,1,12,,,4
9062,1,22,22,9,,,,576
9096,1,38,38,9,,,,576
9039,1,4,4,9,,,,576
9044,1,8,8,9,,,,576,,,,,324
9051,1,14,14,9,,,,576
9069,1,24,24,9,,,,576,,,,,905
9095,1,36,36,9,,,,576,,,,,915
9142,1,48,48,9,,,,576,,,,,945
9177,1,60,60,9,,,,576,,,,,945
9041,1,6,6,9,,,,576
4168,1,16,16,9,,,,576
5714,1,34,34,9,,,,576
5708,1,24,24,9,,,,576
4180,1,34,34,9,,,,576
5707,1,26,26,9,,,,576,,,,,6196
9049,1,12,12,9,,,,576
9065,1,22,22,9,,,,576
9085,1,32,32,9,,,,576,,,,,421
9128,1,42,42,9,,,,576,,,,,943
9152,1,52,52,9,,,,576
4186,1,32,32,9,,,,576
9075,1,18,18,9,,,,576,,,,,548
9127,1,42,42,9,,,,576,,,,,943
9170,1,58,58,9,,,,576,,,,,943
9047,1,10,10,9,,,,576
9054,1,18,18,9,,,,576,,,,,548
9074,1,28,28,9,,,,576,,,,,548
9184,1,40,40,9,,,,576,,,,,548
9151,1,52,52,9,,,,576
23320,3,60,60,9,,,,576,,,,,29228
9072,1,26,26,9,,,,576,,,,,915
9126,1,42,42,9,,,,576,,,,,943
9165,1,56,56,9,,,,576,,,,,945
9059,1,10,10,9,,,,576
9064,1,22,22,9,,,,576
9094,1,36,36,9,,,,576,,,,,915
9148,1,50,50,9,,,,576,,,,,943
9066,1,24,24,9,,,,576,,,,,905
9185,1,38,38,9,,,,576,,,,,905
9158,1,54,54,9,,,,576
9058,1,20,20,9,,,,576,,,,,131
9089,1,34,34,9,,,,576,,,,,131
9135,1,46,46,9,,,,576
9174,1,58,58,9,,,,576,,,,,943
9057,1,20,20,9,,,,576,,,,,131
9090,1,34,34,9,,,,576,,,,,131
9139,1,48,48,9,,,,576,,,,,945
5699,1,12,12,9,,,,576,,,,,2645
5711,1,30,30,9,,,,576
9125,1,42,42,9,,,,576,,,,,943
9164,1,56,56,9,,,,576,,,,,945
21293,3,60,60,9,,,,576,,,,,25359
9078,1,30,30,9,,,,576
4185,1,40,40,9,,,,576
9081,1,30,30,9,,,,576
9103,1,40,40,9,,,,576,,,,,945
9147,1,50,50,9,,,,576,,,,,943
9181,1,60,60,9,,,,576,,,,,945
5697,1,6,6,9,,,,576
5700,1,12,12,9,,,,576
5705,1,20,20,9,,,,576
5710,1,28,28,9,,,,576
4183,1,36,36,9,,,,576
9040,1,6,6,9,,,,576
9050,1,12,12,9,,,,576,,,,,370
9056,1,18,18,9,,,,576,,,,,548
9168,1,56,56,9,,,,576,,,,,945
9070,1,24,24,9,,,,576,,,,,905
9086,1,32,32,9,,,,576,,,,,421
9105,1,40,40,9,,,,576,,,,,945
9143,1,48,48,9,,,,576,,,,,945
21291,3,60,60,9,,,,576,,,,,25357
4188,1,40,40,9,,,,576
10539,1,,1,12,,,4
11126,1,,1,12,,,4
1037,1,10,10,9,,,,576,,,,,529
1058,1,18,18,9,,,,576,,,,,548
3129,1,26,26,9,,,,576,,,,,915
4178,1,34,34,9,,,,576,,,,,943
9123,1,42,42,9,,,,576,,,,,943
9145,1,50,50,9,,,,576,,,,,943
9169,1,58,58,9,,,,576,,,,,943
5698,1,8,8,9,,,,576,,,,,324
1048,1,16,16,9,,,,576,,,,,325
1591,1,24,24,9,,,,576,,,,,905
4175,1,32,32,9,,,,576,,,,,945
9100,1,40,40,9,,,,576,,,,,945
9137,1,48,48,9,,,,576,,,,,945
9162,1,56,56,9,,,,576,,,,,945
9079,1,30,30,9,,,,576
9124,1,42,42,9,,,,576,,,,,943
9159,1,54,54,9,,,,576
1597,1,20,20,9,,,,576
1619,1,30,30,9,,,,576
5715,1,40,40,9,,,,576
9076,1,18,18,9,,,,576,,,,,548
9097,1,38,38,9,,,,576
9138,1,48,48,9,,,,576,,,,,945
9171,1,58,58,9,,,,576,,,,,943
9071,1,26,26,9,,,,576,,,,,915
9093,1,36,36,9,,,,576,,,,,915
9136,1,46,46,9,,,,576
9166,1,56,56,9,,,,576,,,,,945
3133,1,30,30,9,,,,576
238245,1,1,1,12,,,4
10540,1,,1,12,,,4
1031,1,6,6,9,,,,576
1053,1,14,14,9,,,,576
1588,1,22,22,9,,,,576
3132,1,30,30,9,,,,576
4184,1,38,38,9,,,,576
9132,1,46,46,9,,,,576
9156,1,54,54,9,,,,576
4177,1,32,32,9,,,,576,,,,,530
9080,1,30,30,9,,,,576
9130,1,44,44,9,,,,576
9178,1,60,60,9,,,,576,,,,,945
1036,1,16,16,9,,,,576,,,,,2870
1063,1,26,26,9,,,,576,,,,,2871
1033,1,18,18,9,,,,576,,,,,526
1061,1,26,26,9,,,,576,,,,,550
9063,1,22,22,9,,,,576
238246,1,1,1,12,,,4
1049,1,12,12,9,,,,576,,,,,370
9087,1,32,32,9,,,,576,,,,,421
9048,1,12,12,9,,,,576,,,,,370
1038,1,8,8,9,,,,576,,,,,332
1057,1,16,16,9,,,,576,,,,,547
3130,1,24,24,9,,,,576,,,,,913
4179,1,32,32,9,,,,576,,,,,939
5716,1,40,40,9,,,,576,,,,,959
9037,1,1,1,9,,,,576,,,,,529
9053,1,16,16,9,,,,576,,,,,529
9082,1,30,30,9,,,,576
9129,1,44,44,9,,,,576
9175,1,58,58,9,,,,576,,,,,943
4631,1,,1,12,,,4
10541,1,,1,12,,,4
9188,1,20,20,9,,,,576
9083,1,30,30,9,,,,576
9104,1,40,40,9,,,,576,,,,,945
9146,1,50,50,9,,,,576,,,,,943
9182,1,60,60,9,,,,576,,,,,945
5701,1,14,14,9,,,,576
9092,1,34,34,9,,,,576,,,,,131
1029,1,4,4,9,,,,576
3125,1,10,10,9,,,,576
5706,1,20,20,9,,,,576
5712,1,30,30,9,,,,576
4187,1,40,40,9,,,,576
5696,1,4,4,9,,,,576,,,,,2607
3126,1,12,12,9,,,,576,,,,,2606
3127,1,20,20,9,,,,576,,,,,2608
4173,1,28,28,9,,,,576,,,,,2609
4174,1,36,36,9,,,,576,,,,,2610
1052,1,14,14,9,,,,576
1589,1,28,28,9,,,,576
9043,1,8,8,9,,,,576
9055,1,18,18,9,,,,576,,,,,548
9077,1,18,18,9,,,,576,,,,,548
9099,1,38,38,9,,,,576
9141,1,48,48,9,,,,576,,,,,945
9176,1,58,58,9,,,,576,,,,,943
9052,1,14,14,9,,,,576
9068,1,24,24,9,,,,576,,,,,905
9091,1,34,34,9,,,,576,,,,,131
9131,1,44,44,9,,,,576
9161,1,54,54,9,,,,576
9046,1,10,10,9,,,,576
9067,1,24,24,9,,,,576,,,,,905
9098,1,38,38,9,,,,576
9150,1,52,52,9,,,,576
21292,3,60,60,9,,,,576,,,,,25361
5713,1,32,32,9,,,,576,,,,,6346
5703,1,20,20,9,,,,576,,,,,6343
4172,1,36,36,9,,,,576
1034,1,22,22,9,,,,576
4176,1,36,36,9,,,,576
1030,1,10,10,9,,,,576
4169,1,24,24,9,,,,576
4182,1,38,38,9,,,,576
6535,1,,1,12,,,4
5704,1,20,20,9,,,,576,,,,,131
5709,1,28,28,9,,,,576,,,,,546
5824,1,,1,12,,,4
9084,1,32,32,9,,,,576,,,,,421
9134,1,46,46,9,,,,576
9180,1,60,60,9,,,,576,,,,,945
9073,1,26,26,9,,,,576,,,,,915
9101,1,40,40,9,,,,576,,,,,945
9160,1,54,54,9,,,,576
4094,1,,1,12,,,4
11470,1,,1,12,,,4
20809,1,,1,15,,,1
21245,2,60,60,12,,,1
20945,2,60,60,12,,,1
20946,2,58,60,12,,,1
21751,2,60,60,12,,,1
20947,2,60,60,12,,,1
20944,2,60,60,12,,,1
20948,2,60,60,12,,,1
21165,2,60,60,12,,,1
21166,2,60,60,12,,,1
21167,2,60,60,12,,,1
20943,2,60,60,12,,,1
14613,1,,1,12,,,4
4890,1,,1,12,,,4,,,,20
271627,2,1,1,15,4,,1,,197,300
270883,2,1,1,15,4,,1
225942,1,,1,15,,,1
5217,1,,1,12,,,4
3520,1,,1,12,,,4
9576,1,,1,12,,,4
9577,1,,1,12,,,4
9579,1,,1,12,,,4
9578,1,,1,12,,,4
205019,1,,10,15,,,1
282346,1,,1,12,,,4
11513,1,,1,12,,,1,,,,20
270313,1,,1,15
20071,3,58,63,4,,12,1
21117,3,48,53,4,,12,1
21118,3,38,43,4,,12,1
21119,3,28,33,4,,12,1
22678,4,,60,4,,12,1
17783,5,60,80,4,,2,1
17782,5,60,80,4,,2,1
12355,1,,1,12,,,4
18820,4,60,66,4,,12,1
217609,1,1,45,12,,,4
5029,2,42,47,4,,2,2
8050,1,,1,12,,,1
271779,1,1,1,12,,,4
3877,1,,1,12,,,4
249441,3,40,45,4,8,28,1,1024
3462,2,,24,2,7,21,1
7667,1,,1,12,,,4
15908,1,,10,12,,,4
15911,1,,10,12,,,4
15913,1,,10,12,,,4
15914,1,,10,12,,,4
15915,1,,10,12,,,4
15916,1,,10,12,,,4
15917,1,,10,12,,,4
15919,1,,10,12,,,4
15920,1,,10,12,,,4
15921,1,,10,12,,,4
15922,1,,10,12,,,4
15923,1,,10,12,,,4
264163,1,,10,12,,,4
266158,1,,10,12,,,4
266253,1,,10,12,,,4
266254,1,,10,12,,,4
267272,1,,10,12,,,4
267298,1,,10,12,,,4
5504,1,,23,7,8,,,,,,20
1843,1,12,17,4,2,6
843,1,12,17,4,2,8
1844,1,12,17,4,2,9
844,1,12,17,4,2,10
846,1,12,17,4,2,5
845,1,12,17,4,2,7
279941,1,,28,,8,,,,165,140,20
13817,,53,58,2,8,17
6076,1,,5,4,1,7,1
8585,1,,1,12,,,4
14540,1,,1,12,,,4
3498,1,,1,12,,,4
3550,1,,1,12,,,4
2221,,23,28,4,6,14
4366,1,,17,,14,,,,202,85,10
2754,1,1,3,2,8,17
2380,1,1,5,4,3,6
2383,1,1,5,4,3,8
2384,1,1,5,4,3,9
2385,1,1,5,4,3,10
2381,1,1,5,4,3,7
2379,1,1,5,4,3,5
273164,1,,1,12,,,4,,,,8
231904,1,50,60,12,,,4
9333,,,1,4,,2,,,,,20
226404,2,1,60,12,,,1,,,,250
3728,1,25,35,,5,,,,,,20
250079,1,1,10,,5,,,,,,20
23175,1,,55,,8,,1,,,,20
3595,1,1,5,4,1,6
195,1,1,5,4,1,8
3596,1,1,5,4,1,9
711,1,1,5,4,1,10
194,1,1,5,4,1,7
193,1,1,5,4,1,5
20219,3,,59,4,1,16,1
260347,1,1,1,15,,,1
6997,1,,1,12,,,4
212748,2,30,30,15,4,,1,64
272319,2,30,30,12,,,1,64
274463,1,30,30,12,,,4,64
6493,1,,1,12
274721,2,,57,4,1,8,1
280042,1,1,1,12,,,4
251925,,,1,15,,,,,,,5
279391,1,,23,4,1,1,1
18145,1,1,60,12,,,1,,,,100
3778,,26,31,2,2,15
7208,1,,1,12,,,4
7295,1,,1,12,,,1
7209,1,,1,15,,,4,,,,,1
268805,1,,1,12,,,4,,,,20
15723,2,50,60,,8,,1
10747,2,,41,4,1,6,1
15293,4,60,60,15,5,,3,,,1,,,18992
5611,2,,16,4,,23,1
246938,1,1,1,12,,,4
5038,1,,1,12,,,4
213552,1,1,1,5,,,1
213553,1,1,1,5,,,1
255878,1,,1,12,,,4,,,,20
2779,1,,1,12,,,4
18233,,,1,15,,,,,,,5
18604,1,,1,12,,,4,,,,5
9444,1,21,26,4,6,14
9277,1,,1,12,,,4
4537,1,5,15,,5,,,,,,20
208608,1,1,1,15
208605,1,1,1,,8,,1,8
5077,1,,1,12,,,4,,,,20
6675,2,,27,4,3,9,1
206382,2,1,10,4,9,28,1,64,,,,,410097
12627,1,,1,12,,,4
12206,1,,40,7,8,,,,,,20
3667,1,,23,7,8,,,,,,20
274151,1,,1,12,,,1
287505,1,,1,12,,,4
12208,1,,40,7,8,,,,,,20
18045,1,35,45,,5,,,,,,20
287973,1,1,45,,5,,1,,,,20
205950,2,1,25,,8,,1,16,,,,,415996
249397,3,20,25,4,7,28,1,2
253378,2,,20,15,,,3
21694,4,60,75,4,1,3,1
5505,1,,1,12,,,4
274935,1,35,45,,1,,1,,,,5
191660,3,1,1,,8,,1,,,,5
276337,2,,59,4,,12,1
219771,1,,50,12,,,1
270088,2,,45,2,4,21,1
9706,2,,43,4,6,14,1
9705,2,,43,4,2,6,1
1260,1,,1,12,,,4
7586,1,,1,12,,,4
7870,1,,1,12,,,4
12033,1,,60,15,,,,,,,,275
9587,1,,45,1,,18,1
16332,1,,1,12,,,4
7275,1,,1,12,,,4
19594,4,,65,4,,2,1,16
208185,1,,10,5,,,1
18358,3,54,60,12,,,,128
10586,1,,45,,,,,,202,225,10
19337,4,60,76,4,,12,1,256
6283,1,,1,12,,,4
23558,4,60,81,4,,12,1
276916,1,,1,12,,,4
2239,1,,1,12,,,4
2223,1,,1,12,,,4
209844,1,,25,5,,,1
13471,1,,1,12,,,4
13448,1,,1,12,,,4
13450,1,,1,12,,,4
13451,1,,1,12,,,4
2382,1,,1,12,,,4
18364,3,54,60,12,,,,1024
229965,3,,50,12,,,4
18646,4,60,71,4,,12,1,16
18665,4,60,71,4,,12,2
19591,2,,60,4,,2,1,16
19592,3,,60,4,,2,1,16
19593,3,,68,4,,2,1,16
17735,1,,1,15,,,4
270308,1,,1,12,,,4
2005,1,,1,12,,,4
277195,1,,15,12,,,4,,,,20
275996,1,1,1,12,,,4
270311,1,,1,12,,,4
2008,1,,1,12,,,4
251523,,1,1,15
268824,1,,1,12,,,4,,,,20
19484,1,,1,15
1294,1,,1,12,,,4
13852,1,,1,12,,,4
15868,1,,1,12,,,4
18361,3,54,60,12,,,,4
11309,1,,1,12,,,4
19882,1,,1,12,,,4,,,,20
20010,1,,1,12
253258,1,,60,12,,,4
19321,4,60,60,4,6,14,1
272974,1,,60,12,,,4,,,,18
228138,1,,60,5,,,1
4644,1,,1,12,,,4
207972,1,,10,5,,,1
2833,1,,1,12,,,4
18359,3,54,60,12,,,,2
220347,1,,50,5,,,1
19324,4,55,60,2,15,13,1
273169,1,,1,12,,,4
23579,1,45,55,,1,,,,,,10
13151,1,,1,,8,,1
21152,1,,1,12,,,1
17781,1,,1,12
22520,4,60,60,15,,,1
22656,4,,60,2,3,26,1
23046,4,60,90,4,,12,1
7337,1,,60,4,,11
7146,2,,1,13,,,1
21175,1,,60,15,,,1
270309,1,,1,12,,,4
2006,1,,1,12,,,4
7741,1,,1,12
7954,3,42,47,2,4,13,2
16872,1,,1,12,,,4
16871,1,,1,12,,,4
16869,1,,1,12,,,4
16870,1,,1,12,,,4
277250,3,40,45,2,5,17,1
1293,1,,1,12,,,4
2154,,,1,15,,,1
13152,1,,1,,8,,1
270310,1,,1,12,,,4
2007,1,,1,12,,,4
22377,3,,65,2,15,13,1
18719,1,,1,12,,,4
18582,6,70,100,2,7,13,1
19323,4,55,60,2,5,17,1
2056,,5,10,2,4,21
274483,1,,1,15,4,,1,64
20415,1,,1,15,,,1
3154,2,,18,2,,21,1
271659,1,,1,4,1,8
271658,,1,1,4,1,7
271655,1,,1,4,,4
251900,1,1,1,12,,,4
271661,1,,1,4,1,8
271662,,1,1,4,1,7
271663,1,,1,4,,4
257263,1,,5,4,2,6,1
257264,1,,5,4,1,10,1
257257,1,,5,4,3,8,1
271665,1,,1,4,1,8
271666,,1,1,4,1,7
271668,1,,1,4,,4
271671,1,,1,4,1,8
271672,,1,1,4,1,7
271669,1,,1,4,,4
17684,1,,1,12,,,4,,,,30
285170,1,,1,,8,,1
285168,1,,1,,8,,1
276504,1,,20,4,,19,1
215428,1,1,1,15,,,1
271940,4,60,65,4,4,10,1
271941,4,50,55,4,4,10,1
271945,4,60,65,4,1,10,1
271946,4,50,55,4,1,10,1
5078,1,,1,12,,,4,,,,20
271955,4,60,65,4,2,3,1
271908,3,58,63,4,,11,1
271909,3,48,53,4,,11,1
271910,3,38,43,4,,11,1
271911,3,28,33,4,,11,1
285169,1,,1,,8,,1
19315,4,55,60,4,,23,1
9299,1,,1,13,,,4
9644,2,,51,4,,23,1
8173,1,30,40,,6,,,,,,10
4911,1,,5,4,6,14,1
6952,1,,1,12,,,4,,,,20
20611,1,,1,15,,,4,,,,20
3964,,41,46,4,1,16
3597,1,17,22,4,1,6
3598,1,17,22,4,1,9
203,1,17,22,4,1,10
201,1,17,22,4,1,7
202,1,17,22,4,1,8
200,1,17,22,4,1,5
4583,,,1,15,,,,,,,5
8169,1,,40,7,6,,,,,,20
5122,,,1,15,,,,,,,10
4304,1,,40,7,6,,,,,,20
8218,2,40,45,11,3,18
3961,,39,44,4,2,6
3962,,43,48,4,2,8
3963,,38,43,4,2,9
3965,,44,49,4,2,10
8750,,37,42,4,2,1
3966,,37,42,4,2,7
3967,,42,47,4,2,3
3968,,40,45,4,2,5
272941,1,,60,7,11,,,,,,20
5782,2,29,34,4,2,5,2
5785,1,,35,7,6,,,,,,10
22196,4,60,72,4,4,5,2
270087,2,,43,4,3,6,1
4555,,,1,15,,,,,,,5
3167,,,1,15,,,,,,,10
4337,1,,35,7,5,,,,,,20
3489,2,12,17,2,,13,2
8368,1,,40,7,6,,,,,,10
12366,1,,1,12,,,4,,,,20
8973,1,,1,12,,,4,,,,20
5524,1,,20,7,11
5595,1,,11,2,5,17,1
284845,1,,1,12,,,4,,,,20
271100,1,,25,12,,,4,,,,20
7868,1,,16,15,,,1,520
5060,1,15,15,15,1,,1
5135,,,1,15,,,,,,,5
2121,1,1,5,4,1,5
3599,1,1,5,4,1,6
3600,1,1,5,4,1,9
2119,1,1,5,4,1,10
2120,1,1,5,4,1,7
2117,1,1,5,4,1,8
5082,1,,10,7,6,,,,,,10
12411,1,,1,12,,,4
12898,1,,1,12,,,4
231845,1,1,1,,8,,1
240836,3,,1,13,,,1
7676,1,5,15,,5,,,1032,,,10
15976,2,31,36,4,,23,2
1875,1,,1,12,,,4
8603,1,,1,12,,,4
1386,1,,5,2,1,17,1
5586,1,,5,2,7,21,1
12447,1,,5,2,2,15,1
5392,1,,5,2,15,13,1
10544,1,,5,2,4,21,1
5393,1,,5,2,10,17,1
273799,1,,1,12,,,4
273800,2,,58,4,,11,1
12405,2,45,50,4,4,5,2
12359,1,,50,7,7,,,,,,20
12406,2,45,50,4,4,6,2
12409,2,51,56,4,4,8,2
12408,2,46,51,4,4,9,2
18628,4,60,60,12,,,1
227730,4,60,60,12,,,1
250614,3,50,55,2,13,13,1
250613,3,50,55,2,5,17,1
12764,2,47,52,2,8,17,2
15993,1,,52,,,,,,202,260,10
18042,2,52,57,6,2,24,,,,,200
12410,2,51,56,4,4,1,2
12414,2,55,60,4,4,7,2
5759,2,,55,15,,,,,,,,225
10620,1,,40,7,7,,,,,,20
10551,1,,1,12,,,4,,,,10
250615,3,52,57,2,6,17,2
15995,2,47,52,2,3,26,2
11286,1,,1,12,,,4
15997,2,52,57,6,3,24,,,,,200
12645,2,,55,,6,,,,164,250,5
16000,1,,39,7,1,,,,,,20
15994,1,,52,7,1,,,,,,20
263227,1,,60,12,,,4,,,,18
2908,2,,20,2,15,13,1
16622,2,,57,2,2,15,1
18297,1,55,60,,8,,1,,,,5
272187,3,1,43,4,4,6,1
5587,2,,13,2,4,21,1
276889,2,1,24,4,6,14,1
18222,,,1,15,,,,,,,20
281270,2,,10,4,2,9,1
286299,,,1,15,,,,,,,20
276204,3,40,45,4,6,14,1
19231,3,,1,12
221292,3,,1,15
19270,3,,1,12
221301,3,,1,15
221283,3,,1,15
19279,3,,1,12
19260,3,,1,12
221274,3,,1,15
2608,,,10,15,,,,,,,5
2669,1,,1,12,,,4,,,,20
5516,,11,16,2,15,13
2668,1,,1,12,,,4,,,,20
5412,1,,1,12,,,4,,,,20
271805,3,35,42,4,,23,1
227373,4,,55,15,,,1
227348,4,,55,15,,,1
227395,4,,55,15,,,1
4959,1,,7,2,16,25
121,1,,1,4,1,8
6138,1,,1,4,1,8
120,,1,1,4,1,7
6137,,1,1,4,1,7
2105,1,,1,4,,4
6136,1,,1,4,,4
6203,2,8,13,4,6,14,2
3623,1,,1,12,,,4
7326,2,,15,2,,21,1,1
7327,2,,15,2,15,13,1,1
7587,1,,1,12,,,1
7328,2,,15,2,4,21,1,1
7329,2,,15,2,7,21,1,1
2686,1,1,1,,5,,,,,,10
247824,1,1,1,,5,,,,,,10
22135,1,1,1,15,3
20497,1,,1,12,,,4
22297,1,,1,15,3
5143,1,,1,12,,,4,,,,20
4895,1,,1,12,,,4
5470,1,,22,7,8,,,,,,20
744,2,,44,4,,12,1
19019,5,60,80,2,7,13,1
4897,1,,1,12,,,4,,,,20
5164,1,,1,12,,,4
5415,1,,1,12,,,4
4963,1,,8,4,1,16,1
281139,1,1,1,12,,,4
4480,1,25,35,,8,,,,,,10
4485,1,,1,13,,,4
220916,1,1,1,12,,,4
17223,4,58,63,2,6,17,1
279045,1,1,1,12,,,4
2837,1,,1,12,,,4
2830,1,,1,12,,,4
2760,1,,1,12,,,4
279913,1,,49,12,,,4
281298,2,,49,4,1,7,1
9234,1,,1,12,,,4
21348,4,60,81,4,1,1,1,16
21327,1,1,1,15,,,1
270076,2,,40,4,2,9,1
18398,3,,63,4,,11,1
272431,3,60,65,4,9,28,1
280605,3,1,40,2,13,21,1
15705,2,,57,2,7,13,1
4942,1,,12,4,2,8,1
4107,2,,37,4,2,10,1
12202,1,,30,7,8,,,,,,20
818,2,,15,7,11,,,,,,20
20708,1,,15,15
7228,1,15,25,,5,,,,,,20
3444,1,,11,4,2,5,1
282064,2,,12,2,15,21,1
5315,2,,18,4,1,9,1
7739,2,,18,4,1,16,1
5168,1,,1,12,,,4,,,,20
5169,1,,1,12,,,4,,,,20
19049,3,56,61,4,2,10,2
21155,1,,1,12,,,4
260171,2,,52,4,,2,1
252484,4,56,61,4,2,5,2
235518,1,1,1,12,,,4
226679,3,1,60,,8,,1,1,,,,,440494
15886,1,50,50,12,,,1
3576,1,,20,7,7,,,,,,20
2771,1,,20,7,7,,,,,,20
210056,1,1,1,12,,,4
12438,1,,1,12,,,4
268503,1,,30,15,2,,,,,,,,10696
5517,1,,18,15,1,,,128,,,10
268502,1,,30,15,2,,,,,,,,10699
8147,1,,42,15,1,,,128,,,10
8499,1,,30,15,2,,,,,,,,10697
8498,1,,30,15,2,,,,,,,,10698
3177,,,1,15,,,,,,,10
5518,1,,30,15,1,,,128,,,10
8148,1,,54,15,1,,,128,,,10
286292,,,1,15,,,,,,,20
14872,1,,1,12,,,4
2846,1,,1,12,,,4,,,,20
208034,1,1,1,,8,,1,8
270865,1,1,1,12,,,1
270866,1,1,1,12,,,1
287958,1,1,1,12,,,1
287959,1,1,1,12,,,1
279993,1,1,1,12,,,4
22385,4,55,60,4,4,7,2
23211,1,1,1,,8,,1,,,,20
21267,1,,1,15,3
9678,2,,43,2,5,17,1
9679,2,,43,2,1,17,1
9680,2,,43,2,15,13,1
268967,1,,60,12,,,4
7871,1,1,1,12,,,4
281240,1,1,1,12,,,4
2490,1,4,9,2,,13
5529,,,30,15,,,,,,,20
2929,1,,12,7,11,,,8,,,10
286204,1,,1,12,,,4,,,,5
8807,1,18,18,9,,,,640,,,,,604
8821,1,30,30,9,,,,640,,,,,604
8855,1,42,42,9,,,,640,,,,,604
8882,1,54,54,9,,,,640,,,,,604
18600,3,56,56,9,,,,640,,,,,23028
19308,4,55,60,4,,23,1
8804,1,14,14,9,,,,640,,,,,5143
8812,1,22,22,9,,,,640,,,,,5143
8822,1,30,30,9,,,,640,,,,,5143
8898,1,38,38,9,,,,640,,,,,5143
8837,1,46,46,9,,,,640,,,,,5143
8880,1,54,54,9,,,,640,,,,,5143
8802,1,1,1,9,,,,640,,,,,1460
3091,1,14,14,9,,,,640,,,,,1460
3102,1,28,28,9,,,,640,,,,,1461
8852,1,42,42,9,,,,640,,,,,1461
8883,1,56,56,9,,,,640,,,,,1461
4159,1,8,8,9,,,,640,,,,,5143
1559,1,16,16,9,,,,640,,,,,5144
4153,1,24,24,9,,,,640,,,,,5145
8826,1,32,32,9,,,,640,,,,,5145
8849,1,40,40,9,,,,640,,,,,5145
8862,1,48,48,9,,,,640,,,,,5145
8885,1,56,56,9,,,,640,,,,,5145
21280,3,60,60,9,,,,640,,,,,25345
5647,1,22,22,9,,,,640,,,,,1953
4162,1,38,38,9,,,,640
5649,1,20,20,9,,,,640,,,,,10
3100,1,28,28,9,,,,640,,,,,6141
8832,1,36,36,9,,,,640,,,,,6141
8857,1,44,44,9,,,,640,,,,,6141
8872,1,52,52,9,,,,640,,,,,6141
8895,1,60,60,9,,,,640,,,,,6141
975,1,10,10,9,,,,640,,,,,113
1004,1,30,30,9,,,,640,,,,,512
8815,1,26,26,9,,,,640,,,,,113
8829,1,34,34,9,,,,640,,,,,113
8854,1,42,42,9,,,,640,,,,,113
8866,1,50,50,9,,,,640,,,,,113
8888,1,58,58,9,,,,640,,,,,113
4141,1,6,6,9,,,,640,,,,,587
4143,1,12,12,9,,,,640,,,,,597
4147,1,22,22,9,,,,640,,,,,990
4152,1,32,32,9,,,,640,,,,,6129
8853,1,42,42,9,,,,640,,,,,6129
8871,1,52,52,9,,,,640,,,,,6129
22897,3,60,60,9,,,,640,,,,,28612
4145,1,28,28,9,,,,640,,,,,759
8840,1,38,38,9,,,,640,,,,,759
8861,1,48,48,9,,,,640,,,,,759
8889,1,58,58,9,,,,640,,,,,759
5644,1,4,4,9,,,,640,,,,,5504
3097,1,10,10,9,,,,640,,,,,5505
5650,1,20,20,9,,,,640,,,,,5506
4150,1,30,30,9,,,,640,,,,,6127
8850,1,40,40,9,,,,640,,,,,6127
8868,1,50,50,9,,,,640,,,,,6127
8892,1,60,60,9,,,,640,,,,,6127
4148,1,24,24,9,,,,640,,,,,2139
275989,2,,1,15,4,,1
4157,1,12,12,9,,,,640,,,,,604
8813,1,24,24,9,,,,640,,,,,604
8834,1,36,36,9,,,,640,,,,,604
8863,1,48,48,9,,,,640,,,,,604
8894,1,60,60,9,,,,640,,,,,604
8805,1,16,16,9,,,,640,,,,,604
19989,3,,52,4,,23,1
6775,1,12,12,12,,,1
6916,1,12,12,12,,,1
237041,2,60,60,9,,,1,516,,,,,1221404
3096,1,12,12,9,,,,640,,,,,130
19311,4,55,60,4,,23,1
968,1,6,6,9,,,,640,,,,,2136
3094,1,14,14,9,,,,640,,,,,2137
3095,1,22,22,9,,,,640,,,,,2138
8823,1,30,30,9,,,,640,,,,,2138
8841,1,38,38,9,,,,640,,,,,2138
8859,1,46,46,9,,,,640,,,,,2138
8878,1,54,54,9,,,,640,,,,,2138
1574,1,20,20,9,,,,640,,,,,543
8820,1,30,30,9,,,,640,,,,,543
8843,1,40,40,9,,,,640,,,,,543
8869,1,50,50,9,,,,640,,,,,543
8897,1,60,60,9,,,,640,,,,,543
8803,1,6,6,9,,,,640,,,,,143
973,1,12,12,9,,,,640,,,,,143
992,1,12,12,9,,,,640,,,,,145
4161,1,18,18,9,,,,640,,,,,3140
8860,1,48,48,9,,,,640,,,,,3140
8814,1,24,24,9,,,,640,,,,,3140
8824,1,30,30,9,,,,640,,,,,3140
8835,1,36,36,9,,,,640,,,,,3140
8851,1,42,42,9,,,,640,,,,,3140
8877,1,54,54,9,,,,640,,,,,3140
8890,1,60,60,9,,,,640,,,,,3140
21279,3,60,60,9,,,,640,,,,,25306
3089,1,16,16,9,,,,640,,,,,2120
3093,1,24,24,9,,,,640,,,,,2121
3092,1,32,32,9,,,,640,,,,,6146
8848,1,40,40,9,,,,640,,,,,6146
8864,1,48,48,9,,,,640,,,,,6146
8886,1,56,56,9,,,,640,,,,,6146
974,1,10,10,9,,,,640,,,,,7300
5648,1,20,20,9,,,,640,,,,,7301
989,1,10,10,9,,,,640,,,,,122
1571,1,26,26,9,,,,640,,,,,865
3101,1,40,40,9,,,,640,,,,,6131
8879,1,54,54,9,,,,640,,,,,6131
966,1,8,8,9,,,,640
980,1,20,20,9,,,,640
4149,1,34,34,9,,,,640
967,1,22,22,9,,,,640,,,,,28609
8876,1,32,32,9,,,,640,,,,,28609
8825,1,42,42,9,,,,640,,,,,28609
8875,1,52,52,9,,,,640,,,,,28609
22890,3,60,60,9,,,,640,,,,,28609
3090,1,4,4,9,,,,640,,,,,116
986,1,8,8,9,,,,640,,,,,205
1554,1,14,14,9,,,,640,,,,,837
4151,1,20,20,9,,,,640,,,,,7322
8867,1,50,50,9,,,,640,,,,,7322
8816,1,26,26,9,,,,640,,,,,7322
8828,1,32,32,9,,,,640,,,,,7322
8842,1,38,38,9,,,,640,,,,,7322
8856,1,44,44,9,,,,640,,,,,7322
8884,1,56,56,9,,,,640,,,,,7322
21214,3,60,60,9,,,,640,,,,,25304
8870,1,50,50,9,,,,640,,,,,885
994,1,30,30,9,,,,640,,,,,7302
3099,1,40,40,9,,,,640,,,,,7320
8865,1,50,50,9,,,,640,,,,,7320
8891,1,60,60,9,,,,640,,,,,7320
4160,1,38,38,9,,,,640,,,,,885
6778,1,,30,12
985,1,18,18,9,,,,640,,,,,491
1567,1,30,30,9,,,,640,,,,,857
4158,1,42,42,9,,,,640
8881,1,54,54,9,,,,640
1002,1,26,26,9,,,,640,,,,,66
13153,1,,1,,8,,1
8808,1,20,20,9,,,,640,,,,,10
8818,1,28,28,9,,,,640,,,,,10
8833,1,36,36,9,,,,640,,,,,10
8858,1,44,44,9,,,,640,,,,,10
8873,1,52,52,9,,,,640,,,,,10
8896,1,60,60,9,,,,640,,,,,10
6779,1,,40,12
4144,3,60,60,9,,,,640,,,,,28270
4142,3,60,60,9,,,,640,,,,,28272
4146,1,40,40,9,,,,640,,,,,851
22739,3,60,60,9,,,,640,,,,,28271
976,1,18,18,9,,,,640,,,,,475
8806,1,18,18,9,,,,640,,,,,475
6777,1,,20,12,,,1
18602,3,,60,4,,23,1,256
8811,1,22,22,9,,,,640,,,,,28609
8819,1,28,28,9,,,,640,,,,,28609
8830,1,34,34,9,,,,640,,,,,28609
8899,1,40,40,9,,,,640,,,,,28609
8847,1,46,46,9,,,,640,,,,,28609
8874,1,52,52,9,,,,640,,,,,28609
8887,1,58,58,9,,,,640,,,,,28609
19309,4,55,60,4,,23,1
8809,1,8,8,9,,,,640,,,,,700
8810,1,20,20,9,,,,640,,,,,205
8844,1,40,40,9,,,,640,,,,,205
8893,1,60,60,9,,,,640,,,,,205
3098,1,28,28,9,,,,640,,,,,246
4154,1,40,40,9,,,,640,,,,,6146
6999,1,,1,12,,,4
19310,4,55,60,4,,23,1
16665,2,60,60,9,,,1,516,,,,,19801
280943,1,,15,15,,,1
267104,1,,1,12,,,4
6776,1,20,20,12,,,1
1568,1,30,30,9,,,,640
4155,1,40,40,9,,,,640
3660,1,,1,12,,,4
227928,1,1,1,15,,,1
252552,2,51,56,4,2,5,2
252544,2,47,52,4,2,6,2
252545,2,48,53,4,2,8,2
252557,2,54,59,4,2,9,2
252555,2,53,58,4,2,1,2
252558,2,55,60,4,2,3,2
252553,2,52,57,4,2,10,2
252560,2,56,61,4,2,7,2
20019,1,,1,15,,,4
18780,3,50,60,12
18782,3,50,60,12
18784,3,50,60,12
7498,1,,1,12,,,4
22047,1,,1,12,,,4
203785,1,1,1,,8
207108,1,1,1,,8,,1
208036,1,1,1,,8,,1
208215,1,1,1,,8,,1
208602,1,1,1,,8,,1
203784,1,1,1,,8
207109,1,1,1,,8,,1
208035,1,1,1,,8,,1
208213,1,1,1,,8,,1
208601,1,1,1,,8,,1
4528,1,,1,12,,,4
248820,2,,60,7,11,,,,,,20
235517,1,60,60,15,,,,,,260
277329,1,,1,12,,,4
2808,1,,29,2,14,21,1
7344,2,,33,4,,23,1
279246,4,60,65,2,19,26,2
10515,1,,1,4,,17,4
6653,1,,1,12,,23,4
6654,1,,1,12,,23,4
5240,2,,21,2,19,26,1
11855,2,,19,4,,23,1
2932,1,,40,7,11,,,8,,,10
11407,1,,1,12,,,,,,,10
3510,1,,1,12,,,4,,,,20
5136,,,1,15,,,,,,,5
251928,,,1,15,,,,,,,5
216956,1,,1,12,,,4
780,1,,1,12,,,4,,,,20
217161,1,35,40,15,,,1
4102,,,1,15,,,,,,,10
281347,1,,1,15,,,1,,,,5
20467,1,,1,12,,,4
4518,1,,1,12,,,4
225938,2,1,60,15,,,1,128
225939,2,1,60,15,,,1,128
225940,2,1,60,15,,,1,128
225941,2,1,60,15,,,1,128
210713,1,1,1,12,,,4
271350,1,1,1,12,,,4
11568,1,,48,15,,,4
249443,3,40,45,4,9,28,1
263412,2,,10,4,9,28,1,64
23005,4,60,83,4,9,28,1
4783,1,,1,12,,,4
1131,2,,25,4,,23,1
22396,4,60,78,4,9,28,1
23199,3,60,65,4,9,28,2
272432,3,60,65,4,9,28,1
228176,3,60,65,4,9,28,1
279249,4,60,65,4,9,28,2
249694,1,,1,12,,,4
249693,1,,1,12,,,4
257685,2,,1,12,,,4
5313,2,,25,4,,11,1
252435,3,15,20,4,2,5,1
252431,3,12,17,4,2,6,1
252442,3,17,22,4,2,8,1
252497,3,15,20,4,2,10,1
252456,3,25,30,4,2,1,1
252448,3,20,25,4,2,1,1
252458,3,25,30,4,2,7,1
252446,3,20,25,4,2,7,1
252451,3,22,27,4,2,5,1
22935,4,60,83,4,,2,1
1806,,23,28,4,1,16
1080,1,,15,7,8,,,,,,20
274022,3,1,1,4,5,1,1
4540,1,1,5,,5,,,,,,20
117,1,1,5,,5,,,,,,20
1810,,22,27,4,2,5
1803,,25,30,4,2,6
1804,,21,26,4,2,8
1805,,22,27,4,2,9
1807,,24,29,4,2,10
1808,,25,30,4,2,7
1809,,21,26,4,2,3
8209,2,42,47,4,3,8,2
8205,2,39,44,4,3,9,2
8203,2,39,44,4,3,5,2
8204,2,40,45,4,3,10,2
8208,2,45,50,4,3,1,2
8206,2,44,49,4,3,7,2
8207,2,43,48,4,3,3,2
750,1,,1,12,,,4,,,,20
267416,1,,1,12,,,4,,,,20
2314,2,19,24,4,2,5,2
4253,3,22,27,4,2,10,2
5621,1,,1,12,,,4
270066,2,,39,4,2,8,1
2222,,24,29,4,6,14
13365,,,1,15,,,,,,,20
238798,1,,60,12,,,4
5638,1,,1,12,,,4
12822,1,,1,12,,,4,,,,20
273015,1,,1,12,,,4
279940,1,,28,,8,,,,129,140,20
274386,2,,58,4,,12,1
263330,2,,13,4,2,7,1
275973,3,60,68,4,,11,1
275972,3,60,68,4,,11,1
275974,3,60,68,4,,11,1
275975,3,60,68,4,,11,1
5399,1,,5,4,3,8,1
15689,2,,35,4,,11,1
10467,1,,1,15,,,4
10653,2,,30,4,2,8,1
211499,3,25,25,15,,,1,,,,,,429857
211498,3,25,25,15,,,1,,,,,,429856
6774,2,35,42,4,,23,1
21277,1,,60,15,2,,,,,,,,26010
4125,2,,46,4,,23,1
2917,2,,34,4,,11,1
279256,4,60,65,4,3,9,2
276895,2,1,30,4,,12,1
1656,1,,1,12,,,4
3248,1,,1,12,,,4
270312,1,,1,15
272124,1,,1,15
135522,1,1,1,4,5,5,2
135550,1,1,1,4,5,8,2
135549,1,1,1,4,5,10,2
135548,1,1,1,4,5,7,2
135510,1,1,1,4,5,1,2
268586,1,,1,12,,,4
269719,1,,1,12,,,4,,,,10
6127,1,,1,4,1,8
252491,3,15,20,4,2,5,1
252429,3,12,17,4,2,6,1
252440,3,17,22,4,2,8,1
252495,3,15,20,4,2,10,1
252513,3,25,30,4,2,1,1
252505,3,20,25,4,2,1,1
252517,3,25,30,4,2,7,1
252501,3,20,25,4,2,7,1
252509,3,22,27,4,2,5,1
6126,,1,1,4,1,7
6131,,1,1,4,1,7
127,1,,1,4,,4
6130,1,,1,4,,4
279938,1,,60,,8,,,,393,300,20
277223,2,,45,4,2,10,1
4500,2,,55,1,,18
277289,2,1,23,4,1,16,1
221315,3,,60,4,,,1
263414,1,,8,4,2,10,1
9593,1,,1,12,,,4,,,,20
9606,1,,1,12,,,4
246683,1,1,1,12,,,4
20393,1,,1,15,,,1
265810,1,1,1,12,,,4
18492,4,,1,12,,,4
228697,4,,1,12,,,4
281030,1,1,1,12,,,1
11026,1,,35,15,2,,,,,,,,10704
266161,1,,1,12,,,4
11911,2,,55,4,1,7,1
4532,1,,1,12,,,4
4531,1,,1,12,,,4
4530,1,,1,12,,,4
4525,1,,1,12,,,4
278868,1,36,1,12,,,4
5825,1,,1,12,,,4
267454,1,,1,12,,,1
16991,1,,1,12,,,4
249868,1,25,35,,5,,,,,,20
239316,1,1,1,12,,,4,,202,1
4675,1,5,10,4,2,6
3284,1,7,12,4,2,8
3285,1,5,10,4,2,9
3649,1,6,11,4,6,14
4674,1,4,9,4,1,16
3286,1,7,12,4,2,10
4587,,,1,15,,,,,,,10
4967,1,,11,4,6,14,1
220168,1,,1,12,,,4
4953,1,,17,,8,,1,,,,10
2064,1,6,11,2,4,21
2787,1,1,3,2,15,13
2054,1,1,4,2,,21
6186,2,,18,2,8,17,1
2536,1,,1,12,,,4,,,,20
268558,1,7,7,12,,,1
16602,1,,1,12,,,4,,,,20
1520,,,1,15,,,,,,,5
9523,1,,1,12,,,4,,,,20
9259,1,,1,15,,,,,,,20
3826,1,26,36,,2,,,,,,20
268560,1,7,7,12,,,1
1685,1,,45,1,,18
277194,1,,15,12,,,4,,,,20
276724,2,,24,4,3,6,1
20016,,,1,15
4769,1,,1,12,,,4,,,,20
21352,4,60,81,4,1,7,1,16
9263,1,,1,12,,,4
260809,1,1,48,,,,,,,,10
7049,2,25,30,4,1,10,2
14154,4,57,62,4,1,20,1,528
6037,2,,50,7,7,,,,,,20
7939,3,44,49,4,4,5,2
7960,3,47,52,2,8,17,2
249455,3,45,50,4,,23,1
7938,3,40,45,4,4,10,2
7911,2,,40,7,7,,,,,,20
11144,1,,40,7,12
22235,1,,1,15,3,,3,,,,,,27570
15871,2,,40,,8,,,,164,175,20
18631,1,,50,7,1,,,,,,20
260209,2,,55,2,4,21,1
2524,1,29,34,2,4,21
287416,1,1,10,,5,,,,,,20
281313,3,,32,2,8,17,1
263313,2,,10,2,4,13,1
231901,4,60,79,12,,,4,2
277254,3,40,45,2,2,15,1
267224,1,1,1,12,,,4
275957,1,,60,15,4,,1
18143,1,1,60,12,,,1,,,,100
4099,,,1,15,,,,,,,5
275843,,,1,15,,,,,,,10
267630,1,,60,12,,,4,,,,20
4106,1,,1,12,,,4,,,,20
15458,2,,28,4,2,8,1
3110,1,,1,12,,,4,,,,20
2037,2,,18,4,3,8,1
15791,2,,58,4,1,6,1
23002,1,,1,15,3,,1,,,,,,28738
18963,1,,20,15,2,,3
18965,1,,20,15,2,,3
18966,1,,20,15,2,,3
18964,1,,20,15,2,,3
18967,1,,20,15,2,,3
3712,1,,30,7,8,,,,,,20
8167,1,,35,7,6,,,,,,20
8198,2,37,42,4,3,9,2
8189,2,37,42,4,3,5,2
8187,2,36,41,4,3,10,2
217270,2,36,41,4,3,10,2
8191,2,41,46,4,3,1,2
8185,2,42,47,4,3,7,2
259990,,,60,15
249696,1,,1,12,,,4
10036,1,30,35,4,1,5
10035,1,30,35,4,1,7
10034,1,,1,4,,4
6174,,15,20,2,14,17,2
7170,,15,20,2,14,17,2
4728,1,,1,4,3,3
277974,1,,1,12,,,4
250077,1,5,15,,5,,,,,,20
267234,1,,1,12,,,4,,,,12
275051,2,,46,4,6,14,1
20803,1,,1,12,,,4
227372,4,,55,15,,,1
274920,2,,40,2,7,13,1
266425,1,,1,12,,,4,,,,25
20408,2,60,60,4,1,1
20406,2,60,60,4,1,3
20422,1,,1,12,,2
20451,1,60,60,12,,11
20407,2,60,60,4,1,20
267073,1,1,1,12,,,4,,,,20
227347,4,,55,15,,,1
227394,4,,55,15,,,1
265821,1,,1,12,,,4,,,,20
20394,1,,1,12,,,5
20395,1,,1,12,,,5
20396,1,,1,12,,,5
275028,2,,45,4,1,1,1
265745,1,,1,12,,,4,,,,20
269773,1,36,1,12,,,1
7556,2,35,40,4,,23,2
275046,2,,46,4,1,16,1
266424,1,,1,12,,,4,,,,20
5879,1,,1,12,,,4,,,,20
268516,1,1,1,12,,,4
20378,1,1,1,12,,,4,,,,20
5584,1,,1,12,,,4,,,,20
3944,,48,53,4,1,6
3945,,50,55,4,1,8
3946,,49,54,4,1,9
3947,,47,52,4,1,16
8754,,51,56,4,1,1
3948,,53,58,4,1,10
3949,,54,59,4,1,7
3950,,51,56,4,1,3
3951,,52,57,4,1,5
210209,1,,1,13,,,1,8
254680,,1,1,2,10,17
274047,1,,1,12,,,4,,,,5
274045,1,,1,12,,,4,,,,5
274044,1,,1,12,,,4,,,,5
249144,2,37,42,2,19,26,2
274046,1,,1,12,,,4,,,,5
249456,3,45,50,4,,23,1
7119,1,,1,12,,,4
278160,1,,1,12,,,4,,,,20
19230,3,,1,12
221291,3,,1,15
19269,3,,1,12
221300,3,,1,15
221282,3,,1,15
19278,3,,1,12
19259,3,,1,12
221273,3,,1,15
2489,1,2,7,2,8,17
231877,3,1,1,4,,12,1
14083,1,1,4,2,10,17
6767,1,,1,12,,,4
11476,1,,1,12,,,4
268879,1,,20,15,,,,,,,,,1283932
21687,4,60,76,4,,11,1
7629,1,,1,,8,,4
275722,1,5,4,12,,,1
257517,1,1,1,12,,,4
18639,3,55,60,4,,12,2,,202,300
260825,2,,1,15,4,,3,,202,250
260822,2,60,60,,14,,,,,,5
18986,2,,52,15,4,,3,,202,260
274930,3,40,40,15,5,,3,,,1,,,1295678
6978,2,,15,2,,21,1,1
6981,2,,15,2,15,13,1,1
6982,2,,15,2,4,21,1,1
6800,1,,1,12,,,4,,,,20
6984,2,,15,2,7,21,1,1
286298,,,1,15,,,,,,,20
12928,1,,1,12,,,4
11829,1,,1,12,,,4,,,,20
12763,1,45,55,,5,,,,,,20
11478,1,,1,12,,,4,,,,10
12235,1,,1,12,,,4,,,,20
11018,1,,1,12,,,,,,,100
11479,1,,1,12,,,4,,,,10
15102,1,,50,15,,,4
11480,1,,1,12,,,4,,,,10
12219,1,,1,12
238794,1,,1,12,,,4,,,,20
1816,,14,19,2,,21
274940,2,,40,2,6,17,1
210195,2,10,10,4,8,28,1,1024
22259,1,,1,,8,,1,,,,10
276901,2,1,54,4,1,16,1
7128,1,,1,12,,,4,,,,20
268416,2,,20,7,9,,,,,,20
5052,1,,1,12
12444,1,,1,12,,,4,,,,20
9238,1,,1,12,,,4,,,,20
10450,1,1,1,12,,,,,,,20
9322,1,,1,12,,,4,,,,20
228132,1,,60,5,,,1
273130,2,,60,15,1,,,,,,20
11463,2,40,40,12,,,1
1221,1,,1,12,,,4,,,,20
280699,1,,30,15,2,,,,,,,,1309546
22134,1,1,1,15,3
277649,1,,10,15,4,,1
20491,1,,1,12,,,4
22300,1,,1,15,3
20643,2,,47,4,2,1,1
16766,1,35,45,,5,,,,,,20
271994,1,,1,15,,,1
270077,2,,40,4,3,7,1
8543,1,25,35,,5,,,,,,20
265772,1,1,1,12,,,4
265732,1,1,1,12,,,4
265747,1,1,1,12,,,4
258734,1,1,1,12,,,4
14645,1,,1,12,,,4
18489,4,,1,12,,,1
12812,3,,60,12,,,1
12806,3,,60,12,,,1
12323,1,,1,12,,,4
219406,1,,25,12,,,1
19462,1,,35,15,,,1
11102,1,,1,12,,,1
270298,1,,10,12,,,1
205181,1,,1,15,,,1
5733,1,,1,12,,,4
274776,1,55,1,12,,,1
1217,1,,1,12
6183,1,,10,,8,,,,142,25,10
190307,1,,1,12,,,4
11319,1,,1,12,,,4
19609,4,,65,4,,2,1,64
13322,3,40,40,15,5,,3,,,1,,,17454
5884,1,,1,12,,,4,,,,20
6169,1,,1,12,,,4,,,,20
5842,1,,1,12,,,4
280319,1,1,1,12,,,4
284869,1,,52,,,,,18,,,10
213599,2,1,10,,8,,1,16,,,,,425310
21143,1,58,60,12,,,1
276423,1,,1,15,4,,1,,,,250
213378,2,,40,7,5,,1,,,,20
279020,1,,1,12,,,4
10560,1,,40,7,1,,,,,,20
227382,4,,55,15,,,1
227357,4,,55,15,,,1
227404,4,,55,15,,,1
278402,1,,1,12,,,4,,,,20
275985,3,60,60,15,4,,1
257228,1,,60,12,,,4,,,,20
260176,1,,1,12,,,4,,,,10
247889,1,,60,12,,,4,,,,20
8584,1,,1,12,,,4
9437,1,,1,12,,,4,,,,20
9439,1,,1,12,,,4,,,,20
9442,1,,1,12,,,4,,,,20
7886,1,,1,12,,,4
227924,1,1,60,15,,,1
268417,2,,36,7,9,,,,,,20
269774,1,,60,12,,,4,,,,20
282026,2,53,58,4,,11,2
9251,1,,1,12
7266,1,,1,,8,,4
2238,1,,10,4,1,7,1
11886,1,,1,12,,,4
21322,2,,58,4,4,5,1
16303,2,20,20,12,,,1
245983,1,,1,12,,,4,,,,20
9443,1,,1,12,,,,,,,20
247885,,,1,15,,,,,,,5
256061,1,,1,12,,,4
258661,1,,1,12,,,4
256058,1,,1,12,,,4
286280,,,1,15,,,,,,,20
19850,1,,1,12,,,4
270048,2,,32,2,4,13,1
274163,1,,1,12,,,4,,,,20
12339,1,,1,12,,,4
5617,2,,13,4,2,7,1
257338,1,,10,4,3,10,1
3613,1,,1,12,,,4
286294,,,1,15,,,,,,,20
22059,1,,1,15
22058,1,,1,15,3
15801,2,,58,2,7,21,1
272403,4,60,60,4,4,6,1,1
278002,2,,11,2,4,21,1
14649,1,1,1,12,,,4
281328,,,1,15,,,1
21579,4,60,88,4,,12,1
286306,,,1,15,,,,,,,20
15866,2,,15,4,,23,1,1024
4940,1,,10,4,2,10,1
6799,1,,1,12,,,4
20930,4,,1,12,,,1,1102
20926,4,,1,12,,,1,401
5520,1,,1,12,,,4
5521,1,,1,12,,,4
268422,1,,60,12,,,4,,,,20
273822,,1,1,2,7,13
9321,1,,1,12,,,4
2634,1,,1,12,,,4
274162,1,,1,12,,,4,,,,20
46362,1,,1,12,,,4
220350,1,,50,5,,,1
249871,1,1,5,,5,,,,,,20
19342,4,60,76,4,,12,1,8
15966,2,49,54,4,,23,2
275605,3,53,58,4,1,6,2
275606,3,53,58,4,1,8,2
275604,3,53,58,4,1,10,2
4904,1,,1,12,,,4,,,,20
4886,1,,1,12,,,4,,,,20
22216,1,,1,12,,,4
206159,1,1,1,12,,,4
4834,1,,1,12,,,4
5718,1,,1,12,,,4
7389,1,,1,12,,,4
5717,1,,1,12,,,4
210187,1,1,25,15,,,1
247892,1,,60,12,,,4,,,,20
9581,1,,1,12,,,4
9580,1,,1,12,,,4
274916,2,,38,4,3,8,1
6953,3,,31,2,5,17,1,2
22688,3,,66,2,15,21,1
7466,2,32,37,4,,11,2
7467,2,30,35,4,,2,2
20872,3,,61,12,,,,1098,,,250
2832,1,,1,12,,,4
1283,1,,1,12,,,4
5023,1,,1,12,,,4
16167,1,5,15,,5,,,,,,20
226698,1,,60,12,,,4,,,,20
22238,1,,1,,8,,1,,,,20
7867,1,,1,12,,,4,,,,20
19016,5,60,70,12,,,1
19071,1,,1,12,,,4,,,,10
273309,1,,1,12,,,4
21320,2,,58,4,3,5,1
22102,4,,60,4,3,5,1
21351,4,60,88,4,1,20,1,16
279174,1,1,1,4,5,6,1
279176,1,1,1,4,5,8,1
279177,1,1,1,4,5,9,1
279173,1,1,1,4,5,5,1
279179,1,1,1,4,5,16,1
279178,1,1,1,4,5,10,1
279180,1,1,1,4,5,1,1
279175,1,1,1,4,5,7,1
280611,3,40,40,15,5,,1,,,1,,,1309405
280623,1,1,1,4,5,16,1
279181,1,1,1,4,5,3,1
2979,1,9,14,4,3,8
3213,1,8,13,4,3,9
4677,1,7,12,4,1,16
4678,1,9,14,4,3,6
250503,3,17,22,4,3,8,1
250513,3,12,17,4,3,6,1
250498,3,25,30,4,3,1,1
250493,3,20,25,4,3,7,1
250488,3,15,20,4,3,5,1
250508,3,15,20,4,3,10,1
250528,3,20,25,4,3,1,1
250523,3,25,30,4,3,7,1
250518,3,22,27,4,3,5,1
286215,1,1,1,12,,,4,,,,20
5646,1,,1,12,,,4
213554,1,1,1,12,,,1
16973,1,,1,12,,,4
258296,2,1,1,12,,,4
6989,1,,1,12,,,4,,,,20
5620,1,,1,12,,,4,,,,20
6841,1,,1,,8,,4
7810,1,,1,12,,,4
1130,1,,1,12,,,4,,,,20
260245,2,1,1,12,,,4,,,,5
5117,1,,1,12,,,,,,,10
223332,2,,50,12,,,1
254859,1,,60,12,,,4,,,,50
2872,1,,1,12,,,4,,,,20
270106,2,,50,2,16,25,1
232344,4,1,60,,8,,,,,,20
11243,1,,1,12,,,4,,,,20
13873,1,,1,13,,,1
4975,2,,39,4,6,14,1
6487,1,,1,12,,,4,,,,20
3325,1,4,9,2,1,17
278244,1,,1,12,,,4,,,,3
3327,1,4,9,2,10,17
2859,1,,1,12,,,4,,,,20
19702,2,,1,12,,,,,,,250
279225,1,,1,12,,,4,,,,20
6075,1,,1,12,,,5
259229,1,1,1,12,,,4
272404,4,60,60,4,4,6,1,2
9657,2,,49,4,2,6,1
11190,1,,5,4,1,10,1
2571,1,,7,4,1,8,1
8528,1,,1,12,,,4
5767,1,4,9,4,1,20
235852,2,60,1,12,,,1
6502,2,,22,4,3,5,1
8526,1,,1,12,,,4
17506,1,,1,12,,,1
6589,2,21,26,4,,11,2
249431,2,,60,7,11,,,,,,20
249896,1,,50,15,,,1,,,,,,1250014
22078,3,,65,4,1,6,1
22079,3,,65,4,1,9,1
22080,4,,60,4,1,1,1
22081,4,,55,4,1,10,1
22082,3,,65,4,1,3,1
22083,4,,60,4,1,20,1
22084,4,,60,4,1,8,1
22085,3,,66,4,1,7,1
260237,1,1,1,12,,,4
213529,1,1,40,15,,,1
11137,1,,35,7,12,,,,,,20
19606,2,,60,4,,2,1,64
19607,3,,60,4,,2,1,64
19608,3,,68,4,,2,1,64
6828,2,,38,4,6,14,1
15977,2,32,37,4,,23,2
13370,1,,1,12,,,4
19786,3,60,60,15,,,1,64
16009,2,,58,4,,2,2
6544,1,,1,12,,,4
9260,1,,1,,1,,,,,,10
22338,1,,1,12,,,4,,,,30
15053,2,52,57,4,2,5,2
12792,2,53,58,2,4,13,2
15054,2,49,54,4,2,7,2
15055,2,56,61,4,2,3,2
225838,2,1,1,4,9,28,1,64,,,,,440634
271904,3,33,38,4,,12,1
271906,3,48,53,4,,12,1
1996,2,32,37,4,,11,2
8149,1,,1,12,,,4
20609,1,,1,15,,,4,,,,10
6664,2,,26,4,1,3,1
210080,1,,1,12,,,4
270333,1,,1,12,,,4,,,,20
5538,1,,1,12,,,4
13352,1,,1,12,,,4
257280,1,,5,4,2,9,1
257942,1,,1,12,,,4
8396,1,1,1,12,,,,,,,20
3399,,,1,15,,,,,,,5
20466,1,,1,12,,,4
6464,1,,1,,8,,4,,,,20
2495,1,3,8,2,10,17
1202,1,12,17,4,6,14
269742,2,,18,2,3,26,1
19108,3,,63,2,19,26,1
5252,2,,21,2,19,26,1
21328,1,,1,15,,,1
271795,2,35,38,2,8,17,1
6095,2,,24,4,1,8,1
10748,2,,41,4,2,8,1
221314,1,,1,12,,,1,,,,20
2525,1,30,35,2,5,17
6074,1,,1,,8,,4
2533,1,40,45,2,5,17
14727,2,14,19,4,3,7,2
14728,1,17,22,4,3,3
276064,1,,60,12,,,4,,,,20
277222,2,,58,4,2,9,1
4745,2,,40,4,3,9,1
2535,1,40,45,2,10,17
15482,1,6,11,4,3,9
15483,1,5,10,4,1,16
15480,1,8,13,4,3,6
15481,1,8,13,4,3,8
15484,1,7,12,4,3,10
15064,3,50,55,4,2,5,2
252485,4,56,61,4,2,1,2
15419,1,,50,7,6,,,,,,20
15065,3,52,57,4,2,7,2
8463,1,,1,12,,,4
10757,1,,1,13,,,4
5357,2,,27,4,6,14,1
275824,3,1,48,2,1,17
231644,2,,60,15,,,1
231642,2,,60,15,,,1
252460,3,30,35,4,2,6,1
252470,3,47,52,4,2,8,1
252541,3,45,50,4,2,9,1
252549,3,50,55,4,2,10,1
252527,3,35,40,4,2,10,1
252466,3,40,45,4,2,8,1
252536,3,42,47,4,2,3,1
252475,3,50,55,4,2,6,1
275982,4,60,65,4,,11,1
275981,4,60,65,4,,11,1
275983,4,60,65,4,,11,1
275984,4,60,65,4,,11,1
250558,3,30,35,4,3,6,1
250548,3,40,45,4,4,8,1
250568,3,35,40,4,3,10,1
250553,3,50,55,4,4,10,1
250578,3,42,47,4,4,3,1
250563,3,47,52,4,4,8,1
250573,3,50,55,4,4,6,1
250583,3,45,50,4,4,9,1
274918,1,,38,,8,,1
11195,2,,57,4,4,5,1
18584,6,70,100,2,7,13,1
18583,6,70,100,2,7,13,1
14864,2,54,59,4,4,6,2
6899,,,35,4,,23,1,768
12563,1,55,1,12,,,1
16565,4,60,74,4,3,5,1,4
16566,4,60,74,4,3,1,1,4
16568,4,60,74,4,3,3,1,4
16551,4,60,74,4,2,3,1,1024
16549,4,60,74,4,2,5,1,1024
16550,4,60,74,4,2,1,1,1024
17591,4,60,74,4,1,1,1,256
17590,4,60,74,4,1,3,1,256
17592,4,60,74,4,1,20,1,256
16563,4,60,74,4,2,5,1,8
16561,4,60,74,4,2,1,1,8
16562,4,60,74,4,2,3,1,8
16577,4,60,74,4,3,5,1,64
16578,4,60,74,4,3,1,1,64
16580,4,60,74,4,3,3,1,64
16541,4,60,74,4,4,5,1,1
16542,4,60,74,4,4,1,1,1
16544,4,60,74,4,4,3,1,1
17623,4,60,74,4,1,1,1,16
17622,4,60,74,4,1,3,1,16
17624,4,60,74,4,1,20,1,16
16536,4,60,74,4,1,3,1,128
16533,4,60,74,4,1,1,1,128
16535,4,60,74,4,1,20,1,128
19257,4,1,1,12
235277,4,1,1,15
229416,1,,1,12,,,4,,,,20
3216,1,,10,4,1,20,1
227286,1,,1,,8,,1
23027,4,60,85,4,,12,1
12712,1,,1,,8,,4
12730,1,,1,12,,,1
1821,,19,24,2,7,21
1505,,7,12,4,1,16
1502,,9,14,4,2,6
1503,,10,15,4,2,8
1504,,6,11,4,2,9
1506,,8,13,4,2,10
1507,,9,14,4,2,7
1509,,6,11,4,2,5
269246,1,,60,12,,,4,,,,5
2967,1,5,10,4,3,8
3214,1,4,9,4,3,9
3648,1,4,9,4,6,14
4658,1,3,8,4,1,16
4659,1,3,8,4,3,6
2968,1,4,9,4,3,10
1438,1,4,9,4,6,14
16745,1,,1,12,,,4
211816,1,1,1,,8,,1
19505,1,,20,4,,19,1
16977,3,,27,4,2,8,1
16978,3,,27,4,3,10,1
19060,1,45,55,,8,,1,,,,20
19062,1,25,35,,8,,1,,,,20
19061,1,35,45,,8,,1,,,,20
19067,1,35,45,,7,,1,,2942,175,20
20558,2,,1,,8,,1,,,,30
20256,2,,1,12,,,1,,,,250
19066,1,45,55,,7,,1,,2942,225,20
19068,1,25,35,,7,,1,,2942,125,20
19322,2,,1,12,,,1,,,,250
16744,1,,1,12,,,4,,,,20
211814,2,18,1,12,,,1
16765,1,,1,12,,,4
16746,1,,1,12,,,1,,,,20
16763,1,,1,12,,,4
16975,3,,27,4,1,6,1
16742,1,,1,12,,,4
16764,1,,1,12,,,4
22374,3,,60,12,,,,,,,200
22376,3,,60,12,,,,,,,200
22373,3,,60,12,,,,,,,200
22375,3,,60,12,,,,,,,200
5103,1,10,10,12,,,1
20712,3,,63,4,3,10,1
221549,1,1,43,12,,,4
8483,1,,1,12,,,,,,,20
277950,2,35,40,4,,12,1
2953,2,,33,4,1,16,1
273322,1,,1,12,,,4,,,,10
263410,1,,5,4,3,5,1
275977,4,60,60,4,,11,1
275976,4,60,60,4,,11,1
275979,4,60,60,4,,11,1
275980,4,60,60,4,,11,1
15973,2,25,30,4,,23,2
3923,1,,1,12,,,4,,,,20
18958,1,,1,12,,,4,,,,20
4823,1,,1,12,,,4
4755,1,,1,12,,,4
6637,1,,1,,8,,1
5177,1,,20,15,1,,1
5265,1,1,1,,5,,,,,,10
247817,1,,1,12,,,4,,,,20
6352,1,,25,15,4
4433,1,25,25,12,,,1
247813,1,,1,12,,,4,,,,20
247818,1,,1,12,,,4,,,,20
21113,1,,25,15
20685,4,60,65,4,,2,1
20087,1,,1,15,,,4,,,,20
5337,2,,16,4,1,10,1
248549,2,10,1,15,,,,,,,20
248685,1,10,1,,8,,,,,,5
248702,2,10,1,,8,,,,,,5
248682,1,10,1,,8,,,,,,5
248703,2,10,1,,8,,,,,,5
248683,1,10,1,,8,,,,,,5
248704,2,10,1,,8,,,,,,5
248684,1,10,1,,8,,,,,,5
248699,1,35,1,,8,,,,,,5
248711,2,35,1,,8,,,,,,5
248712,2,35,1,,8,,,,,,5
248697,1,35,1,,8,,,,,,5
248713,2,35,1,,8,,,,,,5
248698,1,35,1,,8,,,,,,5
248695,1,35,1,,8,,,,,,5
248690,1,20,1,,8,,,,,,5
248694,1,20,1,,8,,,,,,5
248708,2,20,1,,8,,,,,,5
248709,2,20,1,,8,,,,,,5
248692,1,20,1,,8,,,,,,5
248710,2,20,1,,8,,,,,,5
248693,1,20,1,,8,,,,,,5
248696,1,35,1,,8,,,,,,5
248691,1,20,1,,8,,,,,,5
248689,1,10,1,,8,,,,,,5
248705,2,10,1,,8,,,,,,5
248686,1,10,1,,8,,,,,,5
248706,2,10,1,,8,,,,,,5
248687,1,10,1,,8,,,,,,5
248707,2,10,1,,8,,,,,,5
248688,1,10,1,,8,,,,,,5
275642,1,,1,15,4
215407,2,1,35,7,11,,1
215402,2,1,30,7,11,,1
220940,2,1,45,7,11,,1
211331,2,1,10,7,11,,1
211819,2,1,25,7,11,,1
211327,2,1,10,7,11,,1
211328,2,1,10,7,11,,1
211822,2,1,25,7,11,,1
215401,2,1,35,7,11,,1
210771,2,1,10,7,11,,1
211319,2,1,10,7,11,,1
215414,2,1,35,7,11,,1
211831,2,1,25,7,11,,1
215403,2,1,30,7,11,,1
220923,2,1,45,7,11,,1
215410,2,1,35,7,11,,1
211935,2,1,25,7,11,,1
215395,2,1,35,7,11,,1
215396,2,1,40,7,11,,1
211326,2,1,10,7,11,,1
220928,2,1,45,7,11,,1
215389,2,1,30,7,11,,1
215421,2,1,30,7,11,,1
215413,2,1,30,7,11,,1
215411,2,1,30,7,11,,1
215405,2,1,40,7,11,,1
211837,2,1,25,7,11,,1
215406,2,1,40,7,11,,1
215385,2,1,35,7,11,,1
211833,2,1,25,7,11,,1
215393,2,1,35,7,11,,1
215398,2,1,30,7,11,,1
215408,2,1,30,7,11,,1
211325,2,1,10,7,11,,1
211934,2,1,10,7,11,,1
215387,2,1,30,7,11,,1
211332,2,1,10,7,11,,1
220921,2,1,45,7,11,,1
215399,2,1,35,7,11,,1
215419,2,1,35,7,11,,1
211838,2,1,25,7,11,,1
211329,2,1,10,7,11,,1
220931,2,1,45,7,11,,1
211832,2,1,25,7,11,,1
215390,2,1,35,7,11,,1
211321,2,1,10,7,11,,1
211824,2,1,25,7,11,,1
215394,2,1,40,7,11,,1
211315,2,1,10,7,11,,1
220930,2,1,45,7,11,,1
215397,2,1,40,7,11,,1
211821,2,1,25,7,11,,1
211318,2,1,10,7,11,,1
211828,2,1,25,7,11,,1
211322,2,1,10,7,11,,1
215386,2,1,35,7,11,,1
215404,2,1,40,7,11,,1
220934,2,1,45,7,11,,1
220919,2,1,45,7,11,,1
211830,2,1,25,7,11,,1
211316,2,1,10,7,11,,1
211834,2,1,25,7,11,,1
215392,2,1,35,7,11,,1
215415,2,1,35,7,11,,1
215420,2,1,30,7,11,,1
211324,2,1,10,7,11,,1
211825,2,1,25,7,11,,1
211323,2,1,10,7,11,,1
211933,2,1,10,7,11,,1
220937,2,1,45,7,11,,1
220926,2,1,45,7,11,,1
220941,2,1,45,7,11,,1
211320,2,1,10,7,11,,1
211827,2,1,25,7,11,,1
220939,2,1,45,7,11,,1
215412,2,1,35,7,11,,1
211820,2,1,25,7,11,,1
211826,2,1,25,7,11,,1
211317,2,1,10,7,11,,1
211829,2,1,25,7,11,,1
211836,2,1,25,7,11,,1
211835,2,1,25,7,11,,1
215400,2,1,30,7,11,,1
215417,2,1,35,7,11,,1
211330,2,1,10,7,11,,1
215418,2,1,35,7,11,,1
220922,2,1,45,7,11,,1
220929,2,1,45,7,11,,1
211823,2,1,25,7,11,,1
220920,2,1,45,7,11,,1
220927,2,1,45,7,11,,1
215388,2,1,35,7,11,,1
220925,2,1,45,7,11,,1
220935,2,1,45,7,11,,1
220932,2,1,45,7,11,,1
220933,2,1,45,7,11,,1
220924,2,1,45,7,11,,1
220936,2,1,45,7,11,,1
215409,2,1,40,7,11,,1
220942,2,1,45,7,11,,1
220918,2,1,45,7,11,,1
215416,2,1,40,7,11,,1
220938,2,1,45,7,11,,1
215391,2,1,30,7,11,,1
2880,1,,5,7,11,,,,,,10
272438,3,60,65,4,,12,1
1173,1,,10,4,2,8,1
6495,1,,1,12
3583,1,,12,4,2,6,1
281293,2,,25,2,7,13,1
271807,2,1,43,4,,2,1
239545,1,,60,12,,,4
275719,1,,1,12,,,4,,,,5
6489,1,,1,12
6148,1,5,10,4,1,8
3261,1,1,5,4,1,16
11830,1,,1,12,,,4,,,,20
3263,1,1,3,4,1,7
11831,1,,1,12,,,4,,,,20
5167,1,,1,12,,,4,,,,20
10640,1,,1,12,,,4,,,,20
282284,2,1,10,2,15,13,1
3412,1,,1,12,,,4,,,,20
5166,1,,1,12,,,4,,,,20
6837,1,,1,4,,20
8493,1,,1,,8
280456,1,,1,15,2,,1,,,,,,1308870
3131,1,3,8,2,16,25
5325,2,,16,4,6,14,1
254842,1,1,1,12,,,4,,,,213
12254,2,39,44,4,1,16,2
4808,1,,1,12,,,4,,,,20
254545,1,,1,12,,,4,,,,20
1171,1,,10,4,1,20,1
1008,1,,10,2,7,21,1
277207,2,,40,4,1,16,1
257334,1,,10,4,2,7,1
15401,2,,14,4,1,10,1
208140,1,1,1,15
3008,2,6,11,4,1,16,2
2671,1,,1,12,,,4,,,,20
1972,1,8,8,12,,,1
733,1,5,15,,5,,,,,,20
267178,1,1,1,12,,,4
280403,1,1,1,12,,,4
281302,2,,44,4,,2,1
4018,,37,42,2,8,17
280306,2,30,35,4,1,6,1,,202,175
251524,1,,15,7,11,,,,,,20
11951,1,45,55,,5,,1,,,,20
19911,1,,1,15,,,4,,,,5
6975,3,,40,2,1,17,1,1
6894,1,,1,12,,,4
6977,3,,40,2,8,17,1,1
6976,3,,40,2,5,17,1,1
4375,1,,25,7,1,,,,,,20
216947,1,,1,12,,,1
268423,1,,60,12,,,4,,,,20
221518,3,,53,2,5,17,1
268812,1,7,1,12,,,1
4781,2,15,20,4,1,5,2
12107,2,,60,4,1,7,1
18246,4,40,40,15,5,,1,,,1,,,22721
8588,3,40,40,15,5,,3,,,1,,,8395
13317,4,60,60,15,5,,3,,,1,,,17450
216492,3,40,40,15,,,1,,,,,,436288
8586,4,60,60,15,5,,3,,,1,,,16084
8591,3,40,40,15,5,,3,,,1,,,10796
46102,4,60,60,15,,,1,,,1,,,64659
8592,3,40,40,15,5,,3,,,1,,,10799
10008,2,38,43,4,1,1,2
11862,2,,52,4,,11,1
11863,2,,52,2,13,22,1
11864,2,,52,2,6,17,1
4543,2,,40,4,2,1,1
275993,3,40,40,15,5,,3,,,1,,,1298450
5574,1,,15,1,,18
3547,1,1,1,4,2,5
2311,2,8,13,4,2,5,2
6241,2,5,10,4,1,20,2
2576,1,,7,4,,4
13326,4,60,60,15,5,,3,,,1,,,15779
18159,2,,1,12,,,4
22780,1,,1,15,,,,,,,,,28487
3527,1,1,1,4,3,5
9279,1,,1,12,,,1
5873,3,40,40,15,5,,3,,,1,,,6898
11477,1,,1,12,,,4,,,,10
21577,1,,1,15,3,,,,,,20
8625,1,,10,4,,23
12205,1,,40,7,8,,,,,,20
2415,1,40,40,15,,,3,,,1
12353,4,60,60,15,5,,3,,,1,,,16083
6795,1,,32,4,,4
23712,1,,1,15,,,,,,,,,30152
13897,1,,10,4,,20
6833,1,,25,4,5,4
10040,1,30,35,4,1,20
6787,2,17,22,4,1,20,2
275666,2,,59,4,2,3,1
19101,3,60,65,2,10,17,1
12633,3,55,60,4,4,1,2
6994,1,,1,12,,,4
2137,1,,5,2,15,13,1
242363,2,1,1,,8,,1
8146,1,,45,7,11,,,,,,5
15085,2,56,61,4,2,5,2
15088,2,55,60,4,2,6,2
252479,2,52,57,4,2,8,2
15084,2,48,53,4,2,9,2
15083,2,47,52,4,2,10,2
15086,2,51,56,4,2,1,2
15087,2,53,58,4,2,7,2
252556,2,54,59,4,2,3,2
281263,2,,29,2,19,26,1
7943,2,40,45,2,7,13,2
249876,1,45,55,,5,,,,,,20
15327,1,35,40,2,16,25
4935,1,,8,4,3,6,1
259846,2,,48,4,1,1,1,,356,1
13080,3,58,63,4,1,20,1
17021,1,,50,15,1,,,,,,20
274956,1,,1,15,2,,1,,,,,,1295738
247841,1,,1,,8,,1
270067,2,,39,4,2,1,1
3771,1,25,35,,5,,,,,,20
238503,1,1,1,12,,,4,,,,11
279258,3,60,65,,6,,,,,,10
8213,2,44,49,4,2,8,2
8215,2,45,50,4,1,16,2
8214,2,40,45,4,2,1,2
8212,2,45,50,4,2,7,2
8210,2,39,44,4,2,3,2
8211,2,40,45,4,2,5,2
209841,1,1,25,15,,,1
221262,2,,45,15,,,1,,,,20
16169,1,25,35,,5,,,,,,20
17024,1,,50,15,1,,,,,,20
3355,1,,22,7,9,,,,,,20
17026,1,,60,15,1,,,,,,20
275739,3,,61,4,2,9,1
271823,1,,1,12,,,4,,,,20
269717,2,,18,2,8,17,1
16658,2,,32,4,1,16,1
15202,2,,18,4,2,7,1
12433,1,,1,12,,,,,,,20
10819,1,,1,12,,,4,,,,20
9594,1,,1,12,,,4,,,,20
9618,1,,1,12,,,4
5416,1,,1,12,,,4
4749,1,,1,12,,,4
221272,4,1,1,15
12624,3,49,54,4,3,5,2
8153,1,,40,7,9,,,,,,20
9144,1,35,45,,1,,,,,,5
221261,2,,45,15,,,1
7336,2,,24,4,3,5,1
1327,1,,1,12,,,4
9685,2,46,51,2,1,17,1
10652,2,,51,2,1,17,1
957,1,,1,12,,,4
15787,2,,59,4,3,5,1
7554,2,14,19,4,,23,2
249898,1,,50,15,,,1,,,,,,1250016
262357,1,,1,12,,,4,,,,10
5306,2,,20,2,10,17,1
262668,1,,1,12,,,4
257341,1,,10,4,2,8,1
11950,1,45,55,,8,,1,,,,20
257335,1,,10,4,1,7,1
257277,1,,5,4,1,16,1
6719,2,,30,4,2,6,1
263430,2,,10,2,19,26,1
5630,2,,20,4,2,10,1
206170,1,,1,12,,,4,,,,20
4751,1,,1,12,,,4,,,,20
280832,1,1,1,12,,,4
16985,2,,25,4,1,8,1
272410,4,60,60,4,3,6,1,64
263305,2,,10,4,6,14,1
281287,2,,57,4,,2,1
281331,1,30,35,12,,,1
12041,3,,54,4,2,7,1
263336,2,,13,4,1,9,1
15469,2,,29,4,2,6,1
257941,1,,1,12,,,4,,,,20
15468,2,,29,4,1,16,1
255663,1,,1,,8,,,,,,50
258772,1,,1,12,,,4,,,,50
273877,1,,10,2,2,15,1
263339,2,,13,4,1,8,1
19582,4,60,65,4,3,9,1
19583,4,50,55,4,3,9,1
19584,4,40,45,4,3,9,1
211941,3,58,66,2,6,17,1
2722,1,,1,12,,,4
11475,1,,5,4,1,16,1
15104,2,,39,4,1,8,1
9665,2,,50,4,1,10,1
263434,2,,10,2,10,17,1
12565,1,,5,15,,,4
34086,1,,1,4,5,8,2
22324,1,45,55,,5,,,,,,20
21254,1,,55,,5,,1,,,,5
21241,1,,55,,8,,1,,,,20
21235,1,,55,,5,,1,,,,20
12829,1,,1,12,,,4
12431,1,,1,12,,,,,,,20
12820,1,45,50,,2,,,,,,10
20742,1,50,50,15,,,1
21383,1,,1,12,,,1,,,,250
5411,1,,1,4,,,4
3819,1,,39,7,9,,,,,,20
21928,1,,1,12,,,4,,,,20
281242,1,,1,12,,,4,,,,20
19047,3,53,58,4,1,6,2
252493,3,15,20,4,2,5,1
252433,3,12,17,4,2,6,1
252444,3,17,22,4,2,8,1
252499,3,15,20,4,2,10,1
252515,3,25,30,4,2,1,1
252507,3,20,25,4,2,1,1
252519,3,25,30,4,2,7,1
252503,3,20,25,4,2,7,1
252511,3,22,27,4,2,5,1
276723,2,,18,4,3,10,1
4786,2,15,20,4,1,6,2
274420,3,53,58,2,10,17,1
3322,2,5,10,4,1,16,2
270079,2,,41,4,1,5,1
280834,1,1,1,12,,,4
5064,1,,1,12,,,4,,,,20
19703,2,,1,12,,,,,,,250
4522,1,,1,12,,,4,,,,20
9320,1,,1,12,,,4,,,,20
7273,1,,1,12,,,4,,,,20
4503,1,,1,12,,,4,,,,20
190187,1,,1,12,,,4
190232,1,,1,12,,,4
1411,,3,8,2,10,17
16738,2,,48,4,1,10,1
20750,1,40,50,,8
4827,2,23,28,4,1,6,2
6170,1,,1,12,,,4
14132,2,50,55,4,1,7,2
14128,2,55,60,4,1,20,2
14130,2,56,61,4,1,1,2
2082,1,,5,1,,18,1
5603,1,,15,1,,18,1
11846,1,,15,,5,,,,,,20
4794,2,20,25,4,2,9,2
6171,1,,5,4,2,10,1
6016,1,,1,12,,,4
10283,1,,1,12,,,4
204907,1,1,1,15
263424,1,,10,4,2,6,1
1306,2,,20,4,2,9,1
8345,3,40,45,4,2,1,2,1536
212568,3,40,60,,8,,1,1024
6070,1,,5,4,2,9,1
271629,1,,1,12,,,4,,,,20
271877,1,,1,12,,,4,,,,20
3189,1,3,8,2,1,17
11027,1,,35,15,2,,,,,,,,10703
5018,1,,1,12,,,4,,,,20
2214,,10,15,4,6,14
190186,1,,1,12,,,4
190309,1,,1,12,,,4
5475,1,,1,13,,,4
2493,1,4,9,2,5,17
1820,,17,22,2,5,17
2215,,6,11,4,6,14
4399,1,,10,7,1,,,,,,10
2501,1,4,9,2,5,17
11189,1,,5,4,1,20,1
5395,1,,5,4,6,14,1
4907,1,,5,4,2,5,1
9266,1,,1,12,,,4
9237,1,,1,12,,,4,,,,20
5615,2,,20,2,8,17,1
263972,1,,1,12,,,4,,,,20
3530,1,,1,,7,,,,2942,50,20
2592,1,,15,7,5,,,,,,20
275827,2,,56,4,1,6,1
4240,1,,15,1,,18
287971,1,1,15,1,,18,1
2583,2,14,19,4,1,8,2
2584,2,11,16,4,1,16,2
253667,1,,15,1,11,18,2
255720,1,,21,7,11,,,,,,20
10550,1,,12,4,1,10,1
23055,1,,1,7,11,,,,,,10
13158,1,,1,12,,,1
12264,1,,59,15,,,,,,,,,15999
280375,1,,1,12,,,4,,,,20
896,1,,1,12,,,4,,,,20
895,1,,1,12,,,4,,,,20
6893,1,,1,13,,,1
18660,2,,50,,14,,,,202,250
242266,2,1,1,,8,,1
223168,2,1,45,,8,,,,,,5
21613,4,60,81,4,2,8,1
21614,4,60,81,4,2,1,1
21610,4,60,81,4,6,14,1
21612,4,60,81,4,3,8,1
268997,1,,60,12,,,4,,,,18
37,1,1,2,2,,21
12282,1,1,2,2,1,17
280400,1,1,2,2,4,21
1733,,10,15,4,1,16
2092,1,1,2,2,15,13
8165,1,,45,7,6,,,,,,20
7996,1,15,20,4,1,1,,,356,1
257273,1,,5,2,8,17,1
258882,1,1,5,2,8,17
1516,,9,14,2,,21
2376,1,5,10,4,6,14
1421,,5,10,4,1,16
16883,1,,30,15,,,,,,,,70
2213,,2,7,4,6,14
1418,,2,7,4,2,6
3659,1,,1,12,,,4
1419,,3,8,4,2,8
1420,,4,9,4,2,9
1422,,1,6,4,2,10
1423,,2,7,4,2,7
1425,,4,9,4,2,5
36,1,1,2,2,4,21
1730,,7,12,4,3,6
1731,,8,13,4,3,8
1732,,9,14,4,3,9
1734,,6,11,4,3,10
1735,,7,12,4,3,7
1737,,9,14,4,3,5
270007,2,,18,4,1,6,1
5348,1,,1,12,,,4,,,,20
18225,,,1,15,,,,,,,5
2504,1,1,2,2,2,15
25,1,1,2,2,7,21
3714,1,,1,12,,,4,,,,20
876,1,1,1,4,6,14
2362,1,1,1,4,6,14
10918,1,32,32,,8,,,8,,,20
10920,1,40,40,,8,,,8,,,20
10921,1,48,48,,8,,,8,,,20
10922,1,56,56,,8,,,8,,,20
3606,1,5,10,4,1,6
2367,1,5,10,4,1,8
3607,1,5,10,4,1,9
2369,1,5,10,4,1,10
19159,3,,51,4,,2,1
2366,1,5,10,4,1,7
2364,1,5,10,4,1,5
3425,1,,1,12,,,4
122270,1,1,1,18,,,1
122284,1,1,1,18,,,1
15698,2,,38,4,3,3,1
13367,,,1,,8
5015,1,,1,,8
277158,1,,10,12,,,4,,,,20
21831,1,,1,15,3
5014,1,,1,,8
21190,4,,66,4,,11,1
5490,1,,1,12,,,4,,,,20
21587,4,60,88,4,4,9,1
21588,4,60,88,4,3,9,1
22593,1,,1,15,,,4
13197,1,,1,12,,,4
19955,4,60,65,4,,12,1,1024
19956,4,60,65,4,,12,1,64
19941,2,,1,12,,,1
280092,1,,1,12,,,4,,,,10
209819,1,1,1,15,,,1,4
7268,1,,1,12,,,4
18670,1,,1,12,,,1
18687,1,,1,12,,,4
10681,1,1,1,12,,,4
275698,2,,58,2,4,21,1
4647,1,,1,12,,,4
276336,2,,60,4,,23,1
10699,1,,1,12,,,4
10818,1,,50,12,,,1
4341,1,,25,7,11,,,,,,20
19709,3,58,61,12,,,,,,,250
11188,1,,1,12,,,,,,,100
9280,1,,1,12,,,4
21324,3,60,60,15,5,,1,,,,,,26055
21578,1,,1,15,3,,,,,,20
9315,1,,20,,8,,,,,,5
288340,1,,20,,8,,,,,,5
17965,2,,1,15
277566,1,,60,12,,,4,,,,30
278569,1,1,5,,5,,,,,,20
270122,2,,55,4,2,7,1
3720,1,,1,12,,,4,,,,20
2805,2,,34,4,1,16,1
251960,2,5,10,2,1,17,2
3397,1,,1,12,,,4,,,,20
276902,2,1,54,2,2,15,1
3614,1,,1,12,,,4
272026,3,,60,12,,,4
22139,1,,1,12,,,1
22137,1,,1,15,,,1
252023,1,1,5,,5,,,,,,20
265751,1,,1,12,,,4
15785,1,,1,12,,,4
4866,1,,1,12,,,4
5628,1,,1,12,,,4
19829,4,,61,4,3,6,1,64
19830,4,,61,4,3,9,1,64
19828,4,,65,4,3,5,1,64
19842,4,,61,4,1,6,1,16
19841,4,,68,4,1,3,1,16
19843,4,,61,4,1,9,1,16
19849,4,,61,4,1,3,1,256
20033,4,,65,4,1,20,1,256
19848,4,,61,4,1,9,1,256
19827,4,,61,4,4,9,1,2
19826,4,,61,4,4,6,1,2
19825,4,,65,4,4,5,1,2
19839,4,,61,4,2,6,1,1024
19840,4,,61,4,2,9,1,1024
19838,4,,65,4,2,5,1,1024
19858,2,,1,12,,,1,,,,250
19845,4,,61,4,1,3,1,128
20034,4,,65,4,1,20,1,128
19846,4,,61,4,1,9,1,128
19836,4,,61,4,2,9,1,8
19835,4,,61,4,2,3,1,8
19834,4,,65,4,2,5,1,8
19832,4,,61,4,3,6,1,4
19833,4,,61,4,3,9,1,4
19831,4,,68,4,3,3,1,4
20077,3,,60,12,,,1
20076,3,,60,12,,,1
20078,3,,60,12,,,1
19824,4,,61,4,4,9,1,1
19823,4,,61,4,4,6,1,1
19822,4,,65,4,4,5,1,1
19948,4,,68,4,,12,1
19950,4,,68,4,,12,1
19949,4,,68,4,,12,1
19617,4,,65,4,,2,1,8
19614,2,,60,4,,2,1,8
19615,3,,60,4,,2,1,8
19616,3,,68,4,,2,1,8
4016,1,,1,12,,,4,,,,20
16306,1,,1,12,,,4
286302,,,1,15,,,,,,,20
276890,1,1,1,12,,,4
276614,1,,1,12,,,4
277093,1,9,14,4,2,9,1
277089,1,9,14,4,2,6,1
277105,1,9,14,2,7,13,1
277107,1,9,14,2,4,13,1
277091,1,9,14,4,2,8,1
277110,1,9,14,2,2,15,1
277087,1,9,14,4,2,9,1
277083,1,9,14,4,3,6,1
277080,1,9,14,4,3,5,1
277101,1,9,14,4,1,6,1
277111,1,9,14,2,18,26,1
277099,1,9,14,4,1,9,1
277097,1,9,14,4,2,8,1
277082,1,9,14,4,3,10,1
277088,1,9,14,4,2,10,1
277109,1,9,14,2,10,17,1
277104,1,9,14,2,8,17,1
277085,1,9,14,4,3,8,1
277100,1,9,14,4,1,10,1
277086,1,9,14,4,2,5,1
277092,1,9,14,4,2,5,1
277108,1,9,14,2,15,13,1
277102,1,9,14,4,1,7,1
277084,1,9,14,4,3,7,1
277094,1,9,14,4,2,10,1
277096,1,9,14,4,2,7,1
277103,1,9,14,4,1,8,1
277106,1,9,14,2,5,17,1
277095,1,9,14,4,2,6,1
277090,1,9,14,4,2,7,1
277098,1,9,14,4,1,5,1
277081,1,9,14,4,3,9,1
257128,1,5,1,12,,,4,,,,8
13582,3,,20,15,,,1,,,,,,17709
281167,3,,20,15,,,1,,,,,,1310330
7974,1,,45,7,8,,,,,,20
5086,1,,1,12,,,4,,,,20
5318,2,,20,2,1,17,1
3907,1,,1,12,,,4,,,,20
22233,2,,60,1,,18,1
232652,4,,60,13,,,1,256
17384,3,,1,12,,,1
17410,3,,1,12,,,1
8525,1,,1,12,,,4
276101,,,1,15
7106,2,,33,4,1,10,1
3439,1,,8,4,2,8,1
3435,1,,8,4,2,9,1
3272,1,,5,4,2,7,1
19040,2,,48,2,7,13,1
18904,1,,1,12,,,4
19039,2,,48,4,2,1,1
6089,1,,1,12,,,4
18961,1,,1,12,,,4,,,,20
221361,1,,50,12,,,4,,,,20
3908,1,,1,12,,,4,,,,20
19698,2,,1,12,,,,,,,250
19975,1,,1,12,,,,,,,20
277112,1,,1,12,,,4
2529,1,41,46,2,8,17
]==]
