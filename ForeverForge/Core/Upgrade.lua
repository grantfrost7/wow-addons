--[[---------------------------------------------------------------------------
    ForeverForge - Core/Upgrade.lua

    "Is this better than what I wear?" - shared by the whole suite. The
    Auction module's +5 | +3 | -1.4 columns, the Bags module's green
    arrows and the arrows on quest rewards (below) all ask here.

    An item is compared with what you wear in its slot, on the three stats
    ranked in Core » Upgrades (upgrades.stat1-3), so the ranking works
    without the Auction module. They lived in Auction's settings before
    core 1.28; Core/Init.lua copies the old picks over once. Defaults: DPS /
    Armor, Stamina, main stat.

    Stats come from C_Item.GetItemStats. "DPS / Armor" is one choice: a
    weapon is compared on damage per second, anything else on armor, so it
    can be set once and left. Rings, trinkets and one-hand weapons compare
    against the weaker of your two.

    Spell damage for one school (Fire, Frost...) isn't in GetItemStats, so
    it is read from the item's tooltip text instead, once per link (see
    "Tooltip stats" below). Damage for all spells counts toward every
    school. Resistances come from GetItemStats, or the tooltip when the
    item data has none.

    Better or worse (the arrows): the first-ranked stat decides; when it is
    the same (a ring has no armor), the next one does. Gear you can't wear
    yet (level, armor or weapon type) gets no arrow.

    Never waits on the server: an item whose info isn't loaded yet gets
    nothing, and "pending" says so - callers redraw on
    GET_ITEM_INFO_RECEIVED.

    For any character (2.0, alt-aware): every question takes a profile,
    { key, class, level, prof, stats = { s1, s2, s3 }, equip = { [slot] =
    item string }, live } - UP.Me() is you, read live; F.Alts:Profile(key)
    is an alt, from what was saved when it last played:

        UP:CompareFor(link, profile)       deltas | nil, pending, why
        UP.CanWearFor(link, profile, win)  true | false, reason | nil, "unknown"
        UP:VerdictFor(link, profile)       "up" | "down" | nil, pending, deltas, reason,
                                           better (beats the worn one, wearable or not),
                                           deltas (always)
        UP:WornFor(link, profile)          the worn link it's compared with, slot
                                           (also deltas.vs / deltas.slot)
        UP.WeaponSkillFor(link)            the weapon skill line it uses (UP.WEAPON_SKILL)

    UP:Compare / UP.CanWear / UP:Verdict are those for you, as before.
    Unknown is never yes: an alt whose gear or weapon skills were never
    read gets no verdict, never an arrow. `prof` is a bitmask of the armor
    and weapon skills (UP.PROF_BITS), nil when not read.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local UP = {}
F.Upgrade = UP

-- Looked up when used, so a client (or a test) that sets it up late works.
local function GetItemStats(link)
    local fn = (C_Item and C_Item.GetItemStats) or _G.GetItemStats
    return fn(link)
end

local function store() return F.Config:GetStore("core") end

-- The choices offered in settings. `keys` are GetItemStats table keys.
UP.STATS = {
    { key = "dpsarmor", name = "DPS / Armor",  short = "DPS/Arm" },
    { key = "main",  name = "Main stat for your class" },
    { key = "sta",   name = "Stamina",          short = "Sta",   keys = { "ITEM_MOD_STAMINA_SHORT" } },
    { key = "str",   name = "Strength",         short = "Str",   keys = { "ITEM_MOD_STRENGTH_SHORT" } },
    { key = "agi",   name = "Agility",          short = "Agi",   keys = { "ITEM_MOD_AGILITY_SHORT" } },
    { key = "int",   name = "Intellect",        short = "Int",   keys = { "ITEM_MOD_INTELLECT_SHORT" } },
    { key = "spi",   name = "Spirit",           short = "Spi",   keys = { "ITEM_MOD_SPIRIT_SHORT" } },
    { key = "ap",    name = "Attack power",     short = "AP",    keys = { "ITEM_MOD_ATTACK_POWER_SHORT", "ITEM_MOD_RANGED_ATTACK_POWER_SHORT" } },
    -- tipFallback: the tooltip's damage for all spells when the item data
    -- lists none.
    { key = "sp",    name = "Spell power",      short = "SP",    keys = { "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT" }, tipFallback = true },
    -- tipHeal (SkullCandyEdit 11-25): "Increases damage and healing done by
    -- magical spells" (of Magic, of the Channeler, of the Elder...) heals
    -- too, but the item data only lists it as spell damage.
    { key = "heal",  name = "Healing",          short = "Heal",  keys = { "ITEM_MOD_SPELL_HEALING_DONE_SHORT" }, tipHeal = true },
    { key = "crit",  name = "Critical strike",  short = "Crit",  keys = { "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_CRIT_MELEE_RATING_SHORT", "ITEM_MOD_CRIT_SPELL_RATING_SHORT" } },
    { key = "hit",   name = "Hit",              short = "Hit",   keys = { "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_HIT_MELEE_RATING_SHORT", "ITEM_MOD_HIT_SPELL_RATING_SHORT" } },
    { key = "def",   name = "Defense",          short = "Def",   keys = { "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT" } },
    { key = "mp5",   name = "Mana per 5 sec",   short = "MP5",   keys = { "ITEM_MOD_POWER_REGEN0_SHORT", "ITEM_MOD_MANA_REGENERATION_SHORT" } },
    { key = "dps",   name = "DPS only",         short = "DPS",   keys = { "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" } },
    { key = "armor", name = "Armor only",       short = "Armor", keys = { "RESISTANCE0_NAME" } },
    { key = "none",  name = "Nothing",          short = "" },
    -- Read from the tooltip (below). `head` starts a group in the settings
    -- list. Damage for all spells counts toward each school.
    { key = "fire",   name = "Fire spell damage",   short = "Fire",   school = "fire",   head = "SPELL DAMAGE BY SCHOOL" },
    { key = "frost",  name = "Frost spell damage",  short = "Frost",  school = "frost" },
    { key = "arcane", name = "Arcane spell damage", short = "Arcane", school = "arcane" },
    { key = "shadow", name = "Shadow spell damage", short = "Shadow", school = "shadow" },
    { key = "nature", name = "Nature spell damage", short = "Nature", school = "nature" },
    { key = "holy",   name = "Holy spell damage",   short = "Holy",   school = "holy" },
    -- RESISTANCE2-6_NAME in GetItemStats (1 is Holy, which no gear has).
    -- The players' own short names.
    { key = "fireres",   name = "Fire resistance",   short = "FR",  resist = "fire",   keys = { "RESISTANCE2_NAME" }, head = "RESISTANCES" },
    { key = "frostres",  name = "Frost resistance",  short = "FrR", resist = "frost",  keys = { "RESISTANCE4_NAME" } },
    { key = "natureres", name = "Nature resistance", short = "NR",  resist = "nature", keys = { "RESISTANCE3_NAME" } },
    { key = "shadowres", name = "Shadow resistance", short = "SR",  resist = "shadow", keys = { "RESISTANCE5_NAME" } },
    { key = "arcaneres", name = "Arcane resistance", short = "AR",  resist = "arcane", keys = { "RESISTANCE6_NAME" } },
}
UP.BY_KEY = {}
for _, s in ipairs(UP.STATS) do UP.BY_KEY[s.key] = s end

-- The defaults for the three stat settings (Core » Upgrades).
local DEFAULT_RANK = { "dpsarmor", "sta", "main" }
UP.DEFAULT_RANK = DEFAULT_RANK

--- A sensible first choice for a class's main stat (yours when `class`,
--- "WARRIOR" etc., is left out).
function UP.DefaultMainStat(class)
    if not class then class = select(2, UnitClass("player")) end
    if class == "WARRIOR" or class == "PALADIN" or class == "DEATHKNIGHT" then return "str" end
    if class == "ROGUE" or class == "HUNTER" then return "agi" end
    return "int"
end

-- Where each inventory type goes. Two slots means "compare with the weaker".
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 },
    INVTYPE_BODY = { 4 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 },
    INVTYPE_RELIC = { 18 },
}
UP.SLOTS = SLOTS

local WEAPON_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Weapon) or 2
local ARMOR_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Armor) or 4

-- What lets you wear each kind (Classic): the proficiency spell, or the
-- class for relics. Kinds not listed (rings, necks, cloaks, fishing poles)
-- anyone can wear.
local ARMOR_SPELL = { [1] = 9078, [2] = 9077, [3] = 8737, [4] = 750, [6] = 9116 }
local RELIC_CLASS = { [7] = "PALADIN", [8] = "DRUID", [9] = "SHAMAN" }
local WEAPON_SPELL = {
    [0] = 196, [1] = 197, [2] = 264, [3] = 266, [4] = 198, [5] = 199, [6] = 200,
    [7] = 201, [8] = 202, [10] = 227, [13] = 15590, [15] = 1180, [16] = 2567,
    [18] = 5011, [19] = 5009,
}
-- Weapon kinds -> their weapon skill line (Classic IDs), for the rank an
-- alt has in it (Core/AltCapture.lua saves skills by these IDs: a client
-- with other IDs simply shows no rank).
UP.WEAPON_SKILL = {
    [0] = 44, [1] = 172, [2] = 45, [3] = 46, [4] = 54, [5] = 160, [6] = 229,
    [7] = 43, [8] = 55, [10] = 136, [13] = 473, [15] = 173, [16] = 176,
    [18] = 226, [19] = 228,
}
local CLOTH_SPELL = 9078
local DUAL_WIELD_SPELL = 674

-- The armor and weapon skills as bits, for a character that isn't online:
-- Core/AltCapture.lua saves the mask as each character plays. Bit numbers
-- are saved: never renumber, only add.
local ARMOR_BIT = { [1] = 0, [2] = 1, [3] = 2, [4] = 3, [6] = 4 }
local WEAPON_BIT = {
    [0] = 5, [1] = 6, [2] = 7, [3] = 8, [4] = 9, [5] = 10, [6] = 11, [7] = 12, [8] = 13,
    [10] = 14, [13] = 15, [15] = 16, [16] = 17, [18] = 18, [19] = 19,
}
local DUAL_WIELD_BIT = 20

-- bit -> the spell that teaches it.
UP.PROF_BITS = { [DUAL_WIELD_BIT] = DUAL_WIELD_SPELL }
for sub, b in pairs(ARMOR_BIT) do UP.PROF_BITS[b] = ARMOR_SPELL[sub] end
for sub, b in pairs(WEAPON_BIT) do UP.PROF_BITS[b] = WEAPON_SPELL[sub] end

--- Is bit `n` set in `mask`?
function UP.HasBit(mask, n)
    if type(mask) ~= "number" or type(n) ~= "number" then return false end
    return math.floor(mask / 2 ^ n) % 2 == 1
end

--- The skills mask for a character, `isKnown(spellID)` answering for it.
--- nil when cloth reads as unknown: the spellbook isn't ready (or the
--- client can't tell), and nil means "unknown", never "can't".
function UP.ProfMask(isKnown)
    if type(isKnown) ~= "function" or not isKnown(CLOTH_SPELL) then return nil end
    local mask = 0
    for b, spell in pairs(UP.PROF_BITS) do
        if isKnown(spell) then mask = mask + 2 ^ b end
    end
    return mask
end

local statCache = {}

local function statsOf(link)
    if not link then return nil end
    local hit = statCache[link]
    if hit then return hit end
    local ok, stats = pcall(GetItemStats, link)
    if not ok or type(stats) ~= "table" then return nil end
    statCache[link] = stats
    return stats
end

------------------------------------------------------------ Tooltip stats

-- Spell damage for one school has no GetItemStats key on this client: it
-- is an Equip line ("Increases damage done by Fire spells and effects by
-- up to 7.") or a random-suffix line ("+7 Fire Spell Damage"). Read the
-- item's tooltip text once per link and remember what it said.

local SCHOOL = { fire = true, frost = true, arcane = true, shadow = true, nature = true, holy = true }

-- Lines that aren't the item's own stats: an enchant or gem put on it
-- (the item to compare with is judged bare, like GetItemStats does), and
-- grayed-out lines.
local LT = Enum and Enum.TooltipDataLineType
local SKIP_TYPE = {
    [(LT and LT.ItemEnchantmentPermanent) or 15] = true,
    [(LT and LT.GemSocketEnchantment) or 30] = true,
    [(LT and LT.DisabledLine) or 42] = true,
}

local function tipLine(out, t)
    t = string.lower(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    t = t:gsub("^%s+", ""):gsub("^equip:%s*", "")
    -- Use, Chance on hit and set bonuses aren't worn stats.
    if t:find("^use:") or t:find("^chance on hit:") or t:find("^set:") or t:find("^%(%d+%) set:") then return end

    local function school(word, n)
        if SCHOOL[word] then out.school[word] = (out.school[word] or 0) + tonumber(n) end
    end
    local function generic(n) out.generic = out.generic + tonumber(n) end
    -- Bonus healing: lines that heal too (Heal column, SkullCandyEdit 11-25).
    local function heal(n) out.heal = (out.heal or 0) + tonumber(n) end

    -- "Increases damage done by Fire spells and effects by up to 7."
    local word, n = t:match("^increases damage done by (%a+) spells and effects by up to (%d+)")
    if word then
        if word == "magical" then generic(n) else school(word, n) end
        return
    end
    -- "Increases damage and healing done by magical spells and effects by up to 7."
    n = t:match("^increases damage and healing done by magical spells and effects by up to (%d+)")
        or t:match("^increases spell power by (%d+)")
    if n then generic(n) heal(n) return end
    -- "Increases healing done by spells and effects by up to 22." (healing only)
    n = t:match("^increases healing done by spells and effects by up to (%d+)")
        or t:match("^increases healing done by magical spells and effects by up to (%d+)")
    if n then heal(n) return end
    -- "+7 Fire Spell Damage" (the "of Fiery Wrath" kind).
    n, word = t:match("^%+(%d+) (%a+) spell damage")
    if n and SCHOOL[word] then school(word, n) return end
    word, n = t:match("^(%a+) spell damage %+(%d+)")
    if word and SCHOOL[word] then school(word, n) return end
    -- "+7 Spell Damage and Healing", "+7 Damage and Healing Spells".
    n = t:match("^%+(%d+) spell damage and healing") or t:match("^%+(%d+) damage and healing spells")
    if n then generic(n) heal(n) return end
    n = t:match("^%+(%d+) spell damage") or t:match("^spell damage %+(%d+)")
    if n then generic(n) return end
    -- "+13 Healing Spells", "+13 Healing".
    n = t:match("^%+(%d+) healing spells") or t:match("^%+(%d+) healing$")
    if n then heal(n) return end

    -- "+10 Fire Resistance", "+5 All Resistances".
    n = t:match("^%+(%d+) all resistances")
    if n then out.allRes = out.allRes + tonumber(n) return end
    n, word = t:match("^%+(%d+) (%a+) resistance")
    if n and SCHOOL[word] then out.resist[word] = (out.resist[word] or 0) + tonumber(n) end
end

--- What a tooltip's lines say about spell damage and resistances:
--- { school = { fire = 7, ... }, generic = n, resist = { fire = n }, allRes = n },
--- plus complete = false while the item's text is still loading.
--- `lines` as C_TooltipInfo gives them ({ leftText, type }, ...).
function UP.ReadTooltipLines(lines)
    local out = { school = {}, generic = 0, heal = 0, resist = {}, allRes = 0 }
    if type(lines) ~= "table" or #lines == 0 then return out, false end
    local loading = _G.RETRIEVING_ITEM_INFO
    for _, ln in ipairs(lines) do
        local t = type(ln) == "table" and ln.leftText
        if type(t) == "string" and t ~= "" and not (issecretvalue and issecretvalue(t))
            and not SKIP_TYPE[ln.type or -1] then
            if loading and t:find(loading, 1, true) then return out, false end
            tipLine(out, t)
        end
    end
    return out, true
end

local tipCache = {}
local NO_TIP = { school = {}, generic = 0, heal = 0, resist = {}, allRes = 0 }

--- The tooltip stats of a link (see UP.ReadTooltipLines); pending = true
--- while its text is still loading. Nothing to read (no link, an empty
--- slot, a client without C_TooltipInfo) counts as no stats.
local function tipStatsOf(link)
    if not link then return NO_TIP end
    local hit = tipCache[link]
    if hit then return hit end
    local get = C_TooltipInfo and C_TooltipInfo.GetHyperlink
    if type(get) ~= "function" then return NO_TIP end
    local ok, data = pcall(get, link)
    if not ok or type(data) ~= "table" then return NO_TIP end
    local out, complete = UP.ReadTooltipLines(data.lines)
    if not complete then
        -- An empty tooltip has nothing to wait for; "Retrieving item
        -- information" does.
        return out, type(data.lines) == "table" and #data.lines > 0
    end
    tipCache[link] = out
    return out
end

------------------------------------------------- Random-suffix items

-- GetItemStats leaves out a random suffix's stats on this client: every
-- "Mantle of the Whale / of Intellect / of Spirit" in the auction house's
-- Browse list came out with the plain item's numbers until a listing was
-- opened (Tybo, 10-04) - the bags' arrows too. Pawn reads the tooltip on
-- Classic for the same reason. So for a link with a suffix, the main stats
-- also come from its tooltip ("+5 Stamina"), which lists the item's own
-- and the suffix's lines; the larger number wins.

-- GetItemStats key -> the game's "%c%s Stamina" line, as a pattern.
local MAIN_LINES = {
    ITEM_MOD_STAMINA_SHORT = { "ITEM_MOD_STAMINA", "%c%s Stamina" },
    ITEM_MOD_STRENGTH_SHORT = { "ITEM_MOD_STRENGTH", "%c%s Strength" },
    ITEM_MOD_AGILITY_SHORT = { "ITEM_MOD_AGILITY", "%c%s Agility" },
    ITEM_MOD_INTELLECT_SHORT = { "ITEM_MOD_INTELLECT", "%c%s Intellect" },
    ITEM_MOD_SPIRIT_SHORT = { "ITEM_MOD_SPIRIT", "%c%s Spirit" },
}
local mainPatterns
local function patterns()
    if mainPatterns then return mainPatterns end
    mainPatterns = {}
    for key, def in pairs(MAIN_LINES) do
        local fmt = _G[def[1]]
        if type(fmt) ~= "string" or fmt == "" then fmt = def[2] end
        local pat = string.lower(fmt):gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1")
        pat = pat:gsub("%%c", "([%%+%%-])"):gsub("%%[sd]", "(%%d+)")
        mainPatterns[key] = "^" .. pat .. "$"
    end
    return mainPatterns
end

local function secret(v) return issecretvalue and issecretvalue(v) or false end

-- Answers so far, per link (a "?" or a name isn't kept: the ID can be
-- learned later).
local suffixCache = {}

--- A link's random suffix: its ID, or 0 for none. On Forever the link's
--- suffix field ("item:id:enchant:gem1:gem2:gem3:gem4:suffix") is empty -
--- only the auction house's item key carries the suffix - so a link
--- without one is read by its name: the full name less the item's own
--- leaves "of Frozen Wrath". ForeverForge Auction turns that into the ID
--- (ForeverForgeAuction.SuffixOf); without it, or while it can't tell, the
--- answer is that name in lower case. Either way not 0, so the suffix's
--- stats are read (Tybo's fix above) and two rolls tell apart.
local function suffixOf(link)
    if type(link) ~= "string" or secret(link) then return 0 end
    local hit = suffixCache[link]
    if hit ~= nil then return hit end
    local s = tonumber(link:match("item:%-?%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d+)"))
    if s and s ~= 0 then suffixCache[link] = s return s end
    local id = tonumber(link:match("item:(%d+)"))
    local full = link:match("|h%[(.-)%]|h")
    local base
    if id and C_Item and C_Item.GetItemNameByID then
        local ok, n = pcall(C_Item.GetItemNameByID, id)
        if ok and type(n) == "string" and n ~= "" and not secret(n) then base = n end
    end
    -- The name isn't loaded yet: asked again next time.
    if not (base and type(full) == "string" and full ~= "" and not secret(full)) then return 0 end
    local tail = ""
    if #full > #base and full:sub(1, #base) == base then
        tail = string.lower(full:sub(#base + 1):match("^%s*(.-)%s*$") or "")
    end
    -- "Robe of Power" is its own name: only what follows it is a suffix.
    if tail:sub(1, 3) ~= "of " then suffixCache[link] = 0 return 0 end
    local AU = _G.ForeverForgeAuction
    if type(AU) == "table" and type(AU.SuffixOf) == "function" then
        local ok, r = pcall(AU.SuffixOf, id, link)
        if ok and type(r) == "number" and r ~= 0 then suffixCache[link] = r return r end
    end
    return tail
end
UP.SuffixOf = suffixOf

local mainTipCache = {}

--- The main stats a link's tooltip lists: { [GetItemStats key] = n },
--- pending = true while its text is still loading.
local function tipMainStats(link)
    local hit = mainTipCache[link]
    if hit then return hit end
    local get = C_TooltipInfo and C_TooltipInfo.GetHyperlink
    if type(get) ~= "function" then return {} end
    local ok, data = pcall(get, link)
    if not ok or type(data) ~= "table" or type(data.lines) ~= "table" or #data.lines == 0 then return {} end
    local loading = _G.RETRIEVING_ITEM_INFO
    local out, pats = {}, patterns()
    for _, ln in ipairs(data.lines) do
        local t = type(ln) == "table" and ln.leftText
        if type(t) == "string" and t ~= "" and not (issecretvalue and issecretvalue(t))
            and not SKIP_TYPE[ln.type or -1] then
            if loading and t:find(loading, 1, true) then return out, true end
            t = string.lower(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("%s+$", "")
            for key, pat in pairs(pats) do
                local sign, n = t:match(pat)
                if n then out[key] = (out[key] or 0) + (sign == "-" and -1 or 1) * tonumber(n) end
            end
        end
    end
    mainTipCache[link] = out
    return out
end

--- GetItemStats, plus a random suffix's main stats from the tooltip.
--- Second value: pending (the tooltip is still loading - ask again).
local fullCache = {}
local function fullStatsOf(link)
    local stats = statsOf(link)
    if not stats or suffixOf(link) == 0 then return stats end
    local hit = fullCache[link]
    if hit then return hit end
    local tip, pending = tipMainStats(link)
    if pending then return stats, true end
    local out = {}
    for k, v in pairs(stats) do out[k] = v end
    for k, n in pairs(tip) do
        if n > (tonumber(out[k]) or 0) then out[k] = n end
    end
    fullCache[link] = out
    return out
end
UP.FullStatsOf = fullStatsOf   -- (tests)

-- Does this choice need the tooltip read?
local function usesTip(choice)
    return choice.school or choice.resist or choice.tipFallback or choice.tipHeal
end

local function isWeapon(link)
    local _, _, _, _, _, _, _, _, _, _, _, classID = F.API.GetItemInfo(link)
    return classID == WEAPON_CLASS
end

--- Does this character know the spell? C_SpellBook.IsSpellKnown, with
--- IsPlayerSpell as the fallback (either saying yes counts). A client with
--- neither can't tell, so it counts as known.
local function knows(spellID)
    local book = C_SpellBook and C_SpellBook.IsSpellKnown
    local player = _G.IsPlayerSpell
    if not book and not player then return true end
    if book then
        local ok, known = pcall(book, spellID)
        if ok and known then return true end
    end
    if player then
        local ok, known = pcall(player, spellID)
        if ok and known then return true end
        if not ok and not book then return true end
    end
    return false
end
UP.Knows = knows

--------------------------------------------------------------- Profiles

--- You, as a profile: read live (gear, level and skills as they are now).
function UP.Me()
    local _, class = UnitClass("player")
    return { key = F.PlayerKey(), class = class, level = UnitLevel("player"), live = true }
end

local function isLive(profile) return profile == nil or profile.live end

-- "Classes: Mage, Warlock" (ITEM_CLASSES_ALLOWED) as a pattern.
local classesPattern
local function classesLine()
    if classesPattern then return classesPattern end
    local fmt = _G.ITEM_CLASSES_ALLOWED
    if type(fmt) ~= "string" or not fmt:find("%%s") then fmt = "Classes: %s" end
    local pat = fmt:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1"):gsub("%%s", "(.+)")
    classesPattern = "^" .. pat .. "$"
    return classesPattern
end

-- Item ID -> the classes it's for (a set of lower-case names), or false
-- for anyone. By ID: a suffix never changes who can use an item.
local classCache = {}

--- The classes an item is limited to, read from its tooltip: a set of
--- lower-case class names, false for any class, or nil, true while the
--- tooltip text is still loading.
local function classesOf(link)
    local id = tonumber(type(link) == "string" and link:match("item:(%-?%d+)") or link)
    if id and classCache[id] ~= nil then return classCache[id] end
    local get = C_TooltipInfo and C_TooltipInfo.GetHyperlink
    if type(get) ~= "function" then return false end
    local ok, data = pcall(get, link)
    if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return false end
    local loading, pat = _G.RETRIEVING_ITEM_INFO, classesLine()
    local out = false
    for _, ln in ipairs(data.lines) do
        local t = type(ln) == "table" and ln.leftText
        if type(t) == "string" and t ~= "" and not (issecretvalue and issecretvalue(t)) then
            if loading and t:find(loading, 1, true) then return nil, true end
            t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            local list = t:match(pat)
            if list then
                out = {}
                for name in (list .. ","):gmatch("%s*([^,]-)%s*,") do
                    if name ~= "" then out[string.lower(name)] = true end
                end
                break
            end
        end
    end
    if id then classCache[id] = out end
    return out
end
UP.ClassesOf = classesOf   -- (tests)

--- Every name a class goes by: its file name and its localized names.
local function classNames(class)
    local out = { string.lower(class) }
    for _, list in ipairs({ _G.LOCALIZED_CLASS_NAMES_MALE, _G.LOCALIZED_CLASS_NAMES_FEMALE }) do
        local n = type(list) == "table" and list[class]
        if type(n) == "string" then out[#out + 1] = string.lower(n) end
    end
    return out
end

--- Can this character wear (or use) it? `window`: levels above the
--- character's own that still count (gear kept for later). Returns true;
--- false and why ("level", "class", "armor", "weapon"); or nil, "unknown"
--- when it can't be told (the item isn't loaded - third value true - or
--- the character's level or skills were never read). Unknown is never yes.
function UP.CanWearFor(link, profile, window, ...)
    -- Called as UP:CanWearFor(link, profile, window) too: the same thing.
    if link == UP then link, profile, window = profile, window, ... end
    profile = profile or UP.Me()
    if not link then return nil, "unknown" end
    local ok, name, _, _, _, minLevel, _, _, _, _, _, _, classID, subclassID = pcall(F.API.GetItemInfo, link)
    if not ok or not name then
        local id = tonumber(type(link) == "string" and link:match("item:(%-?%d+)") or link)
        if id and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        return nil, "unknown", true
    end
    local level = tonumber(profile.level)
    if not level then return nil, "unknown" end
    if (tonumber(minLevel) or 0) > level + math.max(0, tonumber(window) or 0) then return false, "level" end

    local class = profile.class
    local allowed, loading = classesOf(link)
    if loading then return nil, "unknown", true end
    if allowed then
        if not class then return nil, "unknown" end
        local fits = false
        for _, n in ipairs(classNames(class)) do
            if allowed[n] then fits = true break end
        end
        if not fits then return false, "class" end
    end

    local live = isLive(profile)
    -- Everyone wears cloth: when the client doesn't report that as known,
    -- it can't tell skills at all, and only the level and class count.
    if live and not knows(CLOTH_SPELL) then return true end
    local function has(spell, bitN)
        if live then return knows(spell) end
        if profile.prof == nil then return nil end
        return UP.HasBit(profile.prof, bitN)
    end
    if classID == ARMOR_CLASS then
        if RELIC_CLASS[subclassID] then
            if not class then return nil, "unknown" end
            if class ~= RELIC_CLASS[subclassID] then return false, "class" end
            return true
        end
        local spell = ARMOR_SPELL[subclassID]
        if not spell then return true end
        local known = has(spell, ARMOR_BIT[subclassID])
        if known == nil then return nil, "unknown" end
        if not known then return false, "armor" end
    elseif classID == WEAPON_CLASS then
        local spell = WEAPON_SPELL[subclassID]
        if not spell then return true end
        local known = has(spell, WEAPON_BIT[subclassID])
        if known == nil then return nil, "unknown" end
        if not known then return false, "weapon" end
    end
    return true
end

--- Can this character wear it now? Level, class, armor type and weapon
--- skill. Everyone wears cloth: if the client doesn't report that as known,
--- it can't tell proficiencies at all, and only the level and class count.
function UP.CanWear(link, ...)
    if link == UP then link = ... end
    return UP.CanWearFor(link, UP.Me()) == true
end

-- GetItemStats' spell damage for all spells (no school).
local GENERIC_KEYS = { "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT" }

local function sum(stats, keys)
    local total = 0
    for _, k in ipairs(keys or {}) do total = total + (tonumber(stats[k]) or 0) end
    return total
end

--- The value of one chosen stat on an item. 0 when it doesn't have it.
--- `link` is only read for the tooltip stats.
local function value(stats, choice, weapon, link)
    if not stats then return 0 end
    if choice.school then
        -- Damage for all spells: the tooltip's lines when it has any spell
        -- damage lines. The item data may count a school's line as damage
        -- for all spells, so it's only asked when the tooltip found none
        -- (wording this file doesn't know, or no tooltip to read).
        local tip = tipStatsOf(link)
        local generic = tip.generic
        if generic == 0 and next(tip.school) == nil then generic = sum(stats, GENERIC_KEYS) end
        return (tip.school[choice.school] or 0) + generic
    end
    if choice.resist then
        local fromStats = sum(stats, choice.keys)
        if fromStats > 0 then return fromStats end
        local tip = tipStatsOf(link)
        return (tip.resist[choice.resist] or 0) + tip.allRes
    end
    local keys
    if choice.key == "dpsarmor" then
        keys = weapon and { "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" } or { "RESISTANCE0_NAME" }
    else
        keys = choice.keys
    end
    local total = sum(stats, keys)
    if total == 0 and choice.tipFallback then total = tipStatsOf(link).generic end
    if total == 0 and choice.tipHeal then total = tipStatsOf(link).heal or 0 end
    return total
end

-- The ranked stats, read once and kept until a stat setting changes:
-- Browse asks for every row it draws, the bags for every slot. Yours in
-- `choices`; another character's in `altChoices[key]`.
local choices
local altChoices = {}

local function rankFrom(keys, class)
    local out = {}
    for i = 1, 3 do
        local key = keys[i]
        if key == "main" then key = UP.DefaultMainStat(class) end
        local choice = UP.BY_KEY[key or ""]
        if choice and choice.key ~= "none" then out[#out + 1] = choice end
    end
    return out
end

--- The three stats ranked (Core » Upgrades): yours, or - with a profile -
--- that character's own picks (profile.stats), the defaults with its
--- class's main stat when it has none. Shared: don't change the table.
function UP:Choices(profile)
    if isLive(profile) then
        if choices then return choices end
        local s = store()
        local keys = {}
        for i = 1, 3 do keys[i] = s:Get("upgrades.stat" .. i, DEFAULT_RANK[i]) end
        choices = rankFrom(keys)
        return choices
    end
    local key = profile.key or "?"
    if altChoices[key] then return altChoices[key] end
    local st = type(profile.stats) == "table" and profile.stats or {}
    local keys = {}
    for i = 1, 3 do
        local k = st[i] or st["s" .. i]
        if k == nil then k = DEFAULT_RANK[i] end
        keys[i] = k
    end
    altChoices[key] = rankFrom(keys, profile.class)
    return altChoices[key]
end

--- The link for a saved item string, or nil, true while it isn't loaded
--- (asked for, so a GET_ITEM_INFO_RECEIVED follows).
local function linkOf(itemString)
    if type(itemString) ~= "string" or itemString == "" then return nil end
    if itemString:find("|H", 1, true) then return itemString end
    local ok, name, link = pcall(F.API.GetItemInfo, itemString)
    if ok and name and link then return link end
    local id = tonumber(itemString:match("item:(%-?%d+)"))
    if id and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return nil, true
end

--- Deltas against the item the character wears in that slot, one per
--- chosen stat: { { delta, short }, ... }. Nil when the item doesn't go in
--- a slot; nil, true when its info (or the worn item's) isn't loaded yet
--- (ask again on GET_ITEM_INFO_RECEIVED); nil, false, "unknown" for a
--- character whose gear was never read.
function UP:CompareFor(link, profile)
    if not link then return nil end
    local live = isLive(profile)
    local name, _, _, _, _, _, _, _, equipLoc = F.API.GetItemInfo(link)
    if not name then return nil, true end
    local slots = equipLoc and SLOTS[equipLoc]
    if not slots then return nil end
    if not live and type(profile.equip) ~= "table" then return nil, false, "unknown" end

    local stats, statsPending = fullStatsOf(link)
    if not stats or statsPending then return nil, true end
    local ranked = self:Choices(profile)
    if #ranked == 0 then return nil end
    local weapon = isWeapon(link)

    -- A stat read from tooltip text: wait while either item's text loads,
    -- or the answer would be remembered without it.
    local needTip = false
    for _, choice in ipairs(ranked) do
        if usesTip(choice) then needTip = true break end
    end
    if needTip and select(2, tipStatsOf(link)) then return nil, true end

    -- A one-hand weapon goes in the off hand only with dual wield (known
    -- for a saved character; you are compared as before).
    local dual = live or profile.prof == nil or UP.HasBit(profile.prof, DUAL_WIELD_BIT)

    -- The equipped item to beat: the weaker of the two where there are two,
    -- judged on the first-ranked stat.
    local worstStats, worstScore, worstLink, worstSlot
    for _, slot in ipairs(slots) do
        local eq
        if live then
            eq = GetInventoryItemLink("player", slot)
        else
            local pend
            eq, pend = linkOf(profile.equip[slot])
            if pend then return nil, true end
        end
        local eqStats, eqPending = {}, false
        if eq then eqStats, eqPending = fullStatsOf(eq) end
        if eqPending then return nil, true end
        eqStats = eqStats or {}
        if needTip and eq and select(2, tipStatsOf(eq)) then return nil, true end
        -- A one-hand weapon only compares with the off hand when a weapon
        -- is in it: an empty off hand or a shield isn't the one to beat.
        -- (An empty ring or trinket slot is, so those still count.)
        local skip = slot == 17 and equipLoc == "INVTYPE_WEAPON" and (not (eq and isWeapon(eq)) or not dual)
        if not skip then
            local score = value(eqStats, ranked[1], weapon, eq)
            if not worstScore or score < worstScore then
                worstScore, worstStats, worstLink, worstSlot = score, eqStats, eq, slot
            end
        end
    end
    worstStats = worstStats or {}

    local out = {}
    for i, choice in ipairs(ranked) do
        local d = value(stats, choice, weapon, link) - value(worstStats, choice, weapon, worstLink)
        out[i] = { delta = d, short = (choice.key == "dpsarmor") and (weapon and "DPS" or "Arm") or choice.short }
    end
    -- What it was compared with ("Up for Brandy Mae vs Robe of Power"):
    -- the worn link (nil: an empty slot) and its slot.
    out.vs, out.slot = worstLink, worstSlot or slots[1]
    return out
end

--- The item a character wears where this one would go - the one it is
--- compared with (the weaker of two rings...): link (nil for an empty
--- slot), slot; nil, nil, true while either item is loading.
function UP:WornFor(link, profile)
    local deltas, pending = self:CompareFor(link, profile)
    if pending then return nil, nil, true end
    if type(deltas) ~= "table" then return nil end
    return deltas.vs, deltas.slot
end

--- The weapon skill line a weapon uses (UP.WEAPON_SKILL), or nil (not a
--- weapon, or not loaded yet).
function UP.WeaponSkillFor(link)
    if not link or not (C_Item and C_Item.GetItemInfoInstant) then return nil end
    local ok, _, _, _, _, _, classID, subclassID = pcall(C_Item.GetItemInfoInstant, link)
    if not ok or classID ~= WEAPON_CLASS then return nil end
    return UP.WEAPON_SKILL[subclassID or -1]
end

--- Deltas against what you wear (UP:CompareFor for you).
function UP:Compare(link)
    return self:CompareFor(link, nil)
end

--- Is `a` (a delta list) better than `b`? First stat decides, ties go on.
function UP.Better(a, b)
    for i = 1, math.max(#a, #b) do
        local x, y = a[i] and a[i].delta or 0, b[i] and b[i].delta or 0
        if math.abs(x - y) > 0.001 then return x > y end
    end
    return false
end

-- Verdicts by link, yours in `verdicts` and each other character's in
-- altVerdicts[key][link]: the bags ask for every slot on every redraw.
-- Cleared whenever the answer could change (gear, level, spells,
-- settings; an alt's only when its own data changes).
local verdicts = {}
local altVerdicts = {}
local NONE = {}

--- "up", "down" or nil (not gear, can't wear it, no different) for a
--- character, with pending = true while the item's info is still loading.
--- Third value: the deltas (with a verdict); fourth: why there's none
--- ("unknown", "level", "class", "armor", "weapon"). profile.window: levels
--- above the character's own that still count. Fifth: better - the first
--- stat that differs is a gain, wearable or not ("Better for Brandy -
--- needs Mail"); sixth: the deltas whether or not there's a verdict.
function UP:VerdictFor(link, profile)
    if not link then return nil end
    local cache
    if isLive(profile) then
        cache = verdicts
    else
        local key = profile.key or "?"
        altVerdicts[key] = altVerdicts[key] or {}
        cache = altVerdicts[key]
    end
    local hit = cache[link]
    if hit then return hit.v, false, hit.v and hit.d or nil, hit.why, hit.b, hit.d end
    local deltas, pending, why = self:CompareFor(link, profile)
    if pending then return nil, true end
    local v, better
    if deltas then
        for _, d in ipairs(deltas) do
            if d.delta > 0.001 then better = true break end
            if d.delta < -0.001 then break end
        end
        local wear, reason, wearPending = UP.CanWearFor(link, profile, profile and profile.window)
        if wearPending then return nil, true end
        if wear == true then
            for _, d in ipairs(deltas) do
                if d.delta > 0.001 then v = "up" break end
                if d.delta < -0.001 then v = "down" break end
            end
        else
            why = reason
        end
    end
    cache[link] = (v or why or better) and { v = v, d = deltas, why = why, b = better } or NONE
    return v, false, v and deltas or nil, why, better, deltas
end

--- "up", "down" or nil for you (UP:VerdictFor with UP.Me()).
function UP:Verdict(link)
    if not link then return nil end
    local v, pending, deltas = self:VerdictFor(link, nil)
    return v, pending, deltas
end

--- Forget what was worked out: everything, or (with a key) only that
--- character's verdicts and stat picks.
function UP:Forget(key)
    if key then
        altVerdicts[key] = nil
        altChoices[key] = nil
        return
    end
    wipe(statCache)
    wipe(tipCache)
    wipe(mainTipCache)
    wipe(suffixCache)
    wipe(fullCache)
    wipe(verdicts)
    wipe(altVerdicts)
    wipe(altChoices)
    wipe(classCache)
    choices = nil
end

------------------------------------------------------------- Arrow art

-- The game's green bag arrow (an atlas on this client), turned over and
-- tinted red for worse. Without the atlas, the old micro-stream arrows.
function UP.SetArrow(tex, verdict)
    if verdict ~= "up" and verdict ~= "down" then
        tex:Hide()
        return
    end
    if tex.fgArrow ~= verdict then
        tex.fgArrow = verdict
        local ok, set = false, nil
        if tex.SetAtlas then ok, set = pcall(tex.SetAtlas, tex, "bags-greenarrow") end
        if ok and set ~= false then
            if tex.SetRotation then pcall(tex.SetRotation, tex, verdict == "down" and math.pi or 0) end
            if tex.SetDesaturated then tex:SetDesaturated(verdict == "down") end
            if verdict == "down" then tex:SetVertexColor(1, 0.25, 0.25, 1) else tex:SetVertexColor(1, 1, 1, 1) end
        else
            -- These point down: flipped for up.
            tex:SetTexture(verdict == "down" and "Interface\\Buttons\\UI-MicroStream-Red"
                or "Interface\\Buttons\\UI-MicroStream-Green")
            if verdict == "down" then tex:SetTexCoord(0, 1, 0, 1) else tex:SetTexCoord(0, 1, 1, 0) end
            tex:SetVertexColor(1, 1, 1, 1)
        end
    end
    tex:Show()
end

--- The arrow to show for a link under the core settings: `which` is the
--- setting that turns this place's arrows on ("upgrades.bags" ...).
--- Returns verdict-or-nil, pending.
function UP:ArrowFor(link, which)
    local s = store()
    if not s:Get(which, true) then return nil end
    local verdict, pending = self:Verdict(link)
    if verdict == "down" and not s:Get("upgrades.worse", false) then return nil, pending end
    return verdict, pending
end

---------------------------------------------------------- Quest rewards

-- Arrows on the reward items in the quest window and the quest log.
-- QuestInfo_ShowRewards is kept in Blizzard's element tables by value, so
-- a hook on it never runs; QuestInfo_Display (called by name) is hooked.

local questLinkFn = function(questLog, kind, index)
    local fn = questLog and _G.GetQuestLogItemLink or _G.GetQuestItemLink
    if type(fn) ~= "function" then return nil end
    local ok, link = pcall(fn, kind, index)
    return ok and link or nil
end

local lastRewards
local questPending = false

local function arrowOn(button)
    if button.fgUpArrow then return button.fgUpArrow end
    local icon = button.Icon or (button.GetName and button:GetName() and _G[button:GetName() .. "IconTexture"])
    local tex = button:CreateTexture(nil, "OVERLAY", nil, 7)
    tex:SetSize(16, 16)
    tex:SetPoint("TOPLEFT", icon or button, "TOPLEFT", -2, 2)
    tex:Hide()
    button.fgUpArrow = tex
    return tex
end

local function decorateRewards(rewardsFrame)
    if type(rewardsFrame) ~= "table" or type(rewardsFrame.RewardButtons) ~= "table" then return end
    lastRewards = rewardsFrame
    questPending = false
    local questLog = QuestInfoFrame and QuestInfoFrame.questLog
    for _, button in ipairs(rewardsFrame.RewardButtons) do
        local verdict, pending
        local kind = button.type
        if button:IsShown() and button.objectType == "item" and (kind == "choice" or kind == "reward") then
            verdict, pending = UP:ArrowFor(questLinkFn(questLog, kind, button:GetID()), "upgrades.quests")
            if pending then questPending = true end
        end
        if verdict or button.fgUpArrow then UP.SetArrow(arrowOn(button), verdict) end
    end
end

local function onQuestDisplay(rewards)
    if type(rewards) ~= "table" then rewards = QuestInfoFrame and QuestInfoFrame.rewardsFrame end
    local ok, err = pcall(decorateRewards, rewards)
    if not ok and not UP.questErrored then
        UP.questErrored = true
        F.Errors.Caught("upgrade arrows", err)
    end
end

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_LOGIN", "GET_ITEM_INFO_RECEIVED", "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_LEVEL_UP", "LEARNED_SPELL_IN_TAB", "SPELLS_CHANGED")
ev:SetScript("OnEvent", function(_, event)
    if event ~= "GET_ITEM_INFO_RECEIVED" then wipe(verdicts) end
    if event == "PLAYER_LOGIN" then
        if type(_G.QuestInfo_Display) == "function" then hooksecurefunc("QuestInfo_Display", function() onQuestDisplay() end) end
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        -- A reward still loading: redraw its arrows once it's here.
        if questPending and lastRewards and lastRewards.IsVisible and lastRewards:IsVisible() then
            onQuestDisplay(lastRewards)
        end
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        if lastRewards and lastRewards.IsVisible and lastRewards:IsVisible() then onQuestDisplay(lastRewards) end
    end
end)

-- The ranked stats (Core » Upgrades) change every answer. nil is a reload
-- of every setting (an import, a reset, a late settings file).
F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
    if moduleKey == nil or (moduleKey == "core" and (path == nil or string.find(path, "^upgrades%.stat"))) then
        choices = nil
        wipe(verdicts)
    end
    -- The level window changes every other character's answer.
    if moduleKey == nil or (moduleKey == "core" and (path == nil or string.find(path, "^alts%."))) then
        wipe(altVerdicts)
    end
end)

-- Another character's saved data changed (Core/AltStore.lua): only its
-- answers go. A change to every character (nil) clears them all. Parts
-- that can't change what an alt wears or can use (its mail, bags, auctions,
-- requests...) keep its answers: a letter sent to an alt cleared them all
-- (40-alt stress test, 10-12). Any other part still clears them.
local KEEPS_VERDICTS = {
    pending = true, mail = true, ah = true, cooldowns = true, requests = true, intents = true,
    bags = true, bank = true, keys = true, money = true, gear = true, free = true,
    quests = true, recipes = true, rep = true, played = true, guild = true, taxi = true,
    currency = true, mounts = true, social = true, lockouts = true, missed = true,
}
F.Registry:On("FG_ALTS_CHANGED", function(key, section)
    if key == nil then
        wipe(altVerdicts)
        wipe(altChoices)
    elseif key ~= F.PlayerKey() and not (section and KEEPS_VERDICTS[section]) then
        UP:Forget(key)
    end
end)
F.Registry:On("FG_ALT_SETTINGS_CHANGED", function(key)
    if key then UP:Forget(key) else wipe(altVerdicts) wipe(altChoices) end
end)
