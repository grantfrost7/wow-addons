--[[---------------------------------------------------------------------------
    ForeverForge Auction - Upgrade.lua

    "+5 | +3 | -1.4": how an item compares with what you're wearing in that
    slot, on the three stats you ranked in settings.

    The comparing itself is core's (F.Upgrade, Core/Upgrade.lua), shared
    with the Bags arrows and quest rewards, and so are the three stat
    settings (Core » Upgrades, since core 1.28). This file is the columns'
    look, and the on/off switch for them stays in Auction's settings.

    Shopping for an alt (ForeverForge 2.0, the window's "Shopping for"
    picker): the same columns against what THAT character wears, on its
    own three stats, with its level window. The answers come from core's
    F.Upgrade:CompareFor / CanWearFor with the alt's F.Alts:Profile, all
    nil-checked, so an older core simply has no alt to pick.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

if not ForeverForge then return end   -- no core: CoreCheck.lua says so

local ADDON = ...
local F = ForeverForge
local A = ForeverForgeAuction

local Upgrade = {}
A.Upgrade = Upgrade

-- The math lives in core (Core/Upgrade.lua, F.Upgrade) so the Bags arrows
-- and quest rewards use it too. These keep Auction's names working.
local CU = F.Upgrade

-- An older core has no F.Upgrade: the upgrade columns stay empty, so say
-- why once instead of failing quietly. One from before 1.28 (no
-- DEFAULT_RANK) still compares, but has nowhere to pick the stats.
if not CU or not CU.DEFAULT_RANK then
    local note = CreateFrame("Frame")
    note:RegisterEvent("PLAYER_LOGIN")
    note:SetScript("OnEvent", function()
        DEFAULT_CHAT_FRAME:AddMessage("|cffE06A7AForeverForge Auction|r: the upgrade "
            .. (CU and "stats are picked in Core \194\187 Upgrades, which needs" or "columns need")
            .. " a newer ForeverForge core. Please update ForeverForge (the core addon) too.")
    end)
end

-- The stats are core's settings now: when they change, redraw the columns
-- and their heading the same way an Auction setting change does.
if CU then
    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        -- (A Core reset or reload says no path: everything changed.)
        if (moduleKey == "core" or moduleKey == nil)
            and (path == nil or (type(path) == "string" and string.find(path, "^upgrades%.stat"))) then
            A:Fire("SETTINGS", path)
        end
    end)
end

Upgrade.STATS = CU and CU.STATS or {}
Upgrade.BY_KEY = CU and CU.BY_KEY or {}

--- A sensible first choice for this class's main stat.
function Upgrade.DefaultMainStat()
    return CU and CU.DefaultMainStat() or "int"
end

--- The three stats the player ranked.
function Upgrade:Choices()
    return CU and CU:Choices() or {}
end

------------------------------------------------------------ Enchants
--[[ Enchanted gear (SkullCandyEdit, Discord #suggestions 11-22): gear is
    often listed at the plain price while it carries a permanent enchant,
    an armor kit or spikes. The enchant is in the link's enchant field
    ("item:ID:ENCHANT:..."), non-zero when there is one; its readable text
    ("+7 Agility", "Reinforced (+24 Armor)") comes from the item's tooltip
    data - the enchant line (its own line type, or "Enchanted: ...", or the
    green line under the stats), else plain "Enchanted".

    Comparing: core judges an item bare (GetItemStats, its tooltip less the
    enchant line). Here the listing is compared bare by core, then what
    its enchant adds is put on top - and what the enchant on the item you
    wear adds is taken off, unless the client already counts it in
    GetItemStats (checked per worn link: with and without its enchant).
    Commodities never carry one. ]]

local Enchant = {}
A.Enchant = Enchant

local function secret(v) return issecretvalue and issecretvalue(v) or false end

local LT = Enum and Enum.TooltipDataLineType
local ENCH_LINE = (LT and LT.ItemEnchantmentPermanent) or 15
-- Enchant spikes, kits and the rest: Blizzard's Enchanting icon, sized to the text.
Enchant.GLYPH = "|TInterface\\Icons\\Trade_Engraving:0:0:0:0:64:64:5:59:5:59|t"

--- The enchant ID in a link's enchant field, 0 for none (or no link).
function Enchant.IdOf(link)
    if type(link) ~= "string" or secret(link) then return 0 end
    local e = tonumber(link:match("item:%-?%d+:(%d*)") or "")
    return (e and e > 0) and e or 0
end

--- The same link with its enchant field emptied: the item as it comes.
function Enchant.Bare(link)
    if Enchant.IdOf(link) == 0 then return link end
    return (link:gsub("(item:%-?%d+:)%d*", "%1", 1))
end

local function plainText(t)
    return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- "Enchanted: %s" as the client words it: what comes before the name.
local function enchantedPrefix()
    local f = _G.ENCHANTED_TOOLTIP_LINE
    if type(f) ~= "string" or not f:find("%s", 1, true) then f = "Enchanted: %s" end
    return f:match("^(.-)%%s") or "Enchanted: "
end

-- Green lines that are never the enchant.
local NOT_ENCHANT = { "^equip:", "^use:", "^chance on hit:", "^set:", "^%(%d+%) set:", "^<", "^requires",
    "^durability", "^socket bonus", "^sell price" }

local function isGreen(ln, raw)
    local c = ln.leftColor
    if type(c) == "table" then
        local r, g, b = c.r or c[1], c.g or c[2], c.b or c[3]
        if type(r) == "number" and type(g) == "number" and type(b) == "number" then
            return r < 0.25 and g > 0.75 and b < 0.25
        end
    end
    local r, g, b = raw:match("^|c%x%x(%x%x)(%x%x)(%x%x)")
    if r then
        r, g, b = tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)
        return r < 64 and g > 192 and b < 64
    end
    return false
end

--- The enchant's text from an item's tooltip lines (C_TooltipInfo's
--- { leftText, leftColor, type }): the enchant line's own type, else
--- "Enchanted: ...", else the first green line after the name that isn't
--- an Equip / Use / set / "<Made by>" line. Second value: false while the
--- item's text is still loading ("Retrieving item information").
function Enchant.ReadLines(lines)
    if type(lines) ~= "table" then return nil, true end
    local loading = _G.RETRIEVING_ITEM_INFO
    local prefix = enchantedPrefix()
    local lowPrefix = string.lower(prefix)
    local green
    for i, ln in ipairs(lines) do
        local raw = type(ln) == "table" and ln.leftText
        if type(raw) == "string" and raw ~= "" and not secret(raw) then
            if loading and raw:find(loading, 1, true) then return nil, false end
            local t = plainText(raw)
            local low = string.lower(t)
            local after = (low:sub(1, #lowPrefix) == lowPrefix) and plainText(t:sub(#prefix + 1)) or nil
            if ln.type == ENCH_LINE then return after or t, true end
            if after and after ~= "" then return after, true end
            if not green and i > 1 and isGreen(ln, raw) then
                local skip = false
                for _, p in ipairs(NOT_ENCHANT) do
                    if low:find(p) then skip = true break end
                end
                if not skip then green = t end
            end
        end
    end
    return green, true
end

-- Answers by link: { id, text, label } - text nil when it couldn't be
-- read (label is then "Enchanted"). One still loading is asked again a
-- moment later (retryAt), a few times at most.
local cache = {}
local RETRY, TRIES = 2, 5

--- A link's enchant: nil for none, else { id, text, label, pending }.
--- `pending` while the item's text is still loading (ask again).
function Enchant.Of(link)
    local id = Enchant.IdOf(link)
    if id == 0 then return nil end
    local hit = cache[link]
    if hit and not (hit.retryAt and GetTime() >= hit.retryAt) then return hit end
    local text, complete = nil, true
    local get = C_TooltipInfo and C_TooltipInfo.GetHyperlink
    if type(get) == "function" then
        local ok, data = pcall(get, link)
        if ok and type(data) == "table" then
            text, complete = Enchant.ReadLines(data.lines)
            if complete and text == nil and (type(data.lines) ~= "table" or #data.lines == 0) then
                complete = false   -- an empty tooltip: nothing read yet
            end
        else
            complete = false
        end
    end
    if text == "" then text = nil end
    local tries = (hit and hit.tries or 0) + 1
    local out = { id = id, text = text, label = text or "Enchanted", tries = tries }
    if not complete and tries < TRIES then
        out.pending = true
        out.retryAt = GetTime() + RETRY
    end
    out.stats = Enchant.ParseStats(text)
    cache[link] = out
    return out
end

function Enchant.Forget() wipe(cache) end

-- What each result line's listings were seen to hold, by item key:
-- { n = enchanted listings (not yours), list = { { link, price } },
-- at = when }. Replaced whenever that item's listings come in again.
local groups = {}

--- An item's listings came in (`rows`: { { link, price, mine } }): note
--- which carry an enchant. Returns the entry.
function Enchant.Note(key, rows)
    if not key then return nil end
    -- (total: every listing not yours - more than n when some are plain.)
    local e = { n = 0, list = {}, at = GetTime(), total = 0 }
    for _, r in ipairs(rows or {}) do
        if r.link and not r.mine then e.total = e.total + 1 end
        if r.link and not r.mine and Enchant.IdOf(r.link) ~= 0 then
            e.n = e.n + 1
            e.list[#e.list + 1] = { link = r.link, price = r.price }
        end
    end
    -- Cheapest first (bid-only ones last).
    table.sort(e.list, function(a, b) return (a.price or math.huge) < (b.price or math.huge) end)
    groups[A.KeyId(key)] = e
    return e
end

--- What is known of a result line's enchants: the Note entry, or nil
--- when its listings were never seen.
function Enchant.Group(key)
    return key and groups[A.KeyId(key)] or nil
end

--- The line's enchants in short: each different one once, cheapest
--- listing's first - "+7 Agility", "Defense +3 / Stamina +2", "Defense +3
--- / Stamina +2, 1 more" - or nil for none / not seen. (Before 2.8.15 it
--- was the first one and how many more listings had one: "Defense +3 +8"
--- read as a second bonus - SkullCandyEdit 11-24.)
function Enchant.GroupLabel(key)
    local e = Enchant.Group(key)
    if not e or e.n == 0 then return nil end
    local labels, seen = {}, {}
    for _, l in ipairs(e.list) do
        local x = Enchant.Of(l.link)
        local label = x and x.label or "Enchanted"
        if not seen[label] then
            seen[label] = true
            labels[#labels + 1] = label
        end
    end
    -- "Enchanted" (text not read) only when it's all there is.
    if #labels > 1 and seen["Enchanted"] then
        for i = #labels, 1, -1 do
            if labels[i] == "Enchanted" then table.remove(labels, i) end
        end
    end
    local text = table.concat(labels, " / ", 1, math.min(2, #labels))
    if #labels > 2 then text = text .. ", " .. (#labels - 2) .. " more" end
    return text
end

--- Are enchants counted in the UPGRADE columns (Auction » Upgrades,
--- SkullCandyEdit 11-24)? On by default.
function Enchant.Counts()
    return A.Get("upgrade.countEnchants", true) and true or false
end

-- Stat words -> GetItemStats keys (core's Upgrade.STATS use these).
local MAIN_KEY = {
    agility = "ITEM_MOD_AGILITY_SHORT", strength = "ITEM_MOD_STRENGTH_SHORT",
    stamina = "ITEM_MOD_STAMINA_SHORT", intellect = "ITEM_MOD_INTELLECT_SHORT",
    spirit = "ITEM_MOD_SPIRIT_SHORT",
}
local SCHOOLS = { fire = true, frost = true, arcane = true, shadow = true, nature = true, holy = true }

local function addTo(b, key, n) b.stats[key] = (b.stats[key] or 0) + n end

-- One "+N what" (what in lower case, trimmed).
local function addPhrase(b, n, what)
    what = what:gsub("^to ", ""):gsub("%s+$", "")
    local first = what:match("^(%a+)")
    if what:find("^all stats") or what:find("^all attributes") then
        for _, key in pairs(MAIN_KEY) do addTo(b, key, n) end
    elseif what:find("^all resistances") or what:find("^resist all") or what:find("^all resistance") then
        b.allRes = b.allRes + n
    elseif first and SCHOOLS[first] and what:find("resistance") then
        b.resist[first] = (b.resist[first] or 0) + n
    elseif what:find("^ranged attack power") then
        addTo(b, "ITEM_MOD_RANGED_ATTACK_POWER_SHORT", n)
    elseif what:find("^attack power") then
        addTo(b, "ITEM_MOD_ATTACK_POWER_SHORT", n)
    elseif first and SCHOOLS[first] and (what:find("spell damage") or what:find("^%a+ damage")) then
        b.school[first] = (b.school[first] or 0) + n
    elseif what:find("spell damage") or what:find("spell power") or what:find("damage and healing") then
        b.generic = b.generic + n
        addTo(b, "ITEM_MOD_SPELL_POWER_SHORT", n)
        if what:find("healing") then addTo(b, "ITEM_MOD_SPELL_HEALING_DONE_SHORT", n) end
    elseif what:find("^healing") then
        addTo(b, "ITEM_MOD_SPELL_HEALING_DONE_SHORT", n)
    elseif first and MAIN_KEY[first] then
        addTo(b, MAIN_KEY[first], n)
    elseif what:find("^armor") then
        addTo(b, "RESISTANCE0_NAME", n)
    elseif what:find("^defense") then
        addTo(b, "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", n)
    elseif what:find("^mana per 5") or what:find("^mana every 5") or what:find("^mana regen") or what == "mp5" then
        addTo(b, "ITEM_MOD_MANA_REGENERATION_SHORT", n)
    end
end

--- The stats an enchant's text gives: { stats = { [GetItemStats key] = n },
--- generic = spell damage for all schools, school = { fire = n },
--- resist = { fire = n }, allRes = n, any = true when it found one }.
--- Reads "+7 Agility", "Agility +7", "Reinforced (+24 Armor)", "+3 All
--- Stats", "+30 Spell Damage and Healing", "+8 Fire Resistance",
--- "Mana Regen 4 per 5 sec." and the like; anything else adds nothing
--- (spikes, weapon damage, procs).
function Enchant.ParseStats(text)
    local b = { stats = {}, generic = 0, school = {}, resist = {}, allRes = 0 }
    if type(text) ~= "string" or text == "" or secret(text) then return b end
    local s = string.lower(plainText(text))
    local found = false
    for n, what in s:gmatch("%+%s*(%d+)%s+([%a][%a%s']*)") do
        addPhrase(b, tonumber(n), what)
        found = true
    end
    if not found then
        for what, n in s:gmatch("([%a][%a%s']-)%s*%+%s*(%d+)") do
            addPhrase(b, tonumber(n), (what:gsub("^%s+", "")))
            found = true
        end
    end
    if not found then
        local n = s:match("(%d+) mana every 5") or s:match("mana regen (%d+) per 5")
            or s:match("restores? (%d+) mana per 5") or s:match("(%d+) mana per 5")
        if n then addTo(b, "ITEM_MOD_MANA_REGENERATION_SHORT", tonumber(n)) end
    end
    b.any = next(b.stats) ~= nil or b.generic ~= 0 or next(b.school) ~= nil
        or next(b.resist) ~= nil or b.allRes ~= 0
    return b
end

--- What an enchant (Enchant.ParseStats) adds to one ranked stat (core's
--- Upgrade.STATS entry). `short` is the delta's own label: "DPS" or "Arm"
--- for the DPS / Armor choice.
function Enchant.ValueFor(b, choice, short)
    if type(b) ~= "table" or type(choice) ~= "table" then return 0 end
    if choice.school then return (b.school[choice.school] or 0) + b.generic end
    local total = 0
    local keys = choice.keys
    if choice.key == "dpsarmor" then
        keys = (short == "DPS") and { "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" } or { "RESISTANCE0_NAME" }
    end
    for _, k in ipairs(keys or {}) do total = total + (tonumber(b.stats[k]) or 0) end
    if choice.resist then total = total + (b.resist[choice.resist] or 0) + b.allRes end
    return total
end

-- Does the client already count a worn item's enchant in GetItemStats?
-- Its stats with and without the enchant differ: then core has it.
local counted = {}
local function getStats(link)
    local fn = (C_Item and C_Item.GetItemStats) or _G.GetItemStats
    if type(fn) ~= "function" then return nil end
    local ok, st = pcall(fn, link)
    return ok and type(st) == "table" and st or nil
end
function Enchant.Counted(link)
    if Enchant.IdOf(link) == 0 then return false end
    local hit = counted[link]
    if hit ~= nil then return hit end
    local a, b = getStats(link), getStats(Enchant.Bare(link))
    if not (a and b) then return false end
    local differ = false
    for k, v in pairs(a) do if b[k] ~= v then differ = true break end end
    if not differ then for k, v in pairs(b) do if a[k] ~= v then differ = true break end end end
    counted[link] = differ
    return differ
end

--- Core's deltas with the enchants counted: the listing's (`link`, nil
--- to leave it bare) added, the worn item's (deltas.vs) taken off. A new
--- table when anything changes. Second value: pending (an enchant's text
--- still loading).
function Enchant.Adjust(deltas, link, choices)
    if type(deltas) ~= "table" then return deltas end
    local mine = link and Enchant.Of(link)
    local worn = deltas.vs and Enchant.Of(deltas.vs)
    if worn and Enchant.Counted(deltas.vs) then worn = nil end
    if (mine and mine.pending) or (worn and worn.pending) then return nil, true end
    local plus = mine and mine.stats and mine.stats.any and mine.stats or nil
    local minus = worn and worn.stats and worn.stats.any and worn.stats or nil
    if not (plus or minus) then return deltas end
    local out = { vs = deltas.vs, slot = deltas.slot, enchanted = plus and true or nil }
    for i, d in ipairs(deltas) do
        local c = choices and choices[i]
        local add = (plus and Enchant.ValueFor(plus, c, d.short) or 0) - (minus and Enchant.ValueFor(minus, c, d.short) or 0)
        out[i] = { delta = d.delta + add, short = d.short }
    end
    return out
end

--- Deltas against the equipped item, one per chosen stat, or nil when the
--- item doesn't go in a slot; nil, true while its info (or, for a stat
--- read from the item's text, its tooltip) is still loading.
--- Enchants count (Auction 2.8.13): the listing's own (unless `bare` - a
--- result line stands for every listing, so it is compared as it comes)
--- and the one on what you wear. `force`: even with the columns off (the
--- "Upgrades for me" filter).
function Upgrade:Compare(link, force, bare)
    if not CU or not link or not (force or A.Get("upgrade.enabled", true)) then return nil end
    local deltas, pending = CU:Compare(Enchant.Bare(link))
    if not deltas then return nil, pending and true or nil end
    -- "Count enchants in UPGRADE" off: as it comes, as before 2.8.13.
    if not Enchant.Counts() then return deltas end
    local adj, wait = Enchant.Adjust(deltas, (not bare) and link or nil, self:Choices())
    if wait then return nil, true end
    return adj
end

-- Gains, losses and the rest, in the suite's skin (Blizzard: the game's
-- own green and red). The skin is set before this file runs.
local GREEN, RED, GREY = A.ccRole("green"), A.ccRole("danger"), A.ccRole("textDim")

local function fmt(d)
    if math.abs(d - math.floor(d)) > 0.001 then return string.format("%+.1f", d) end
    return string.format("%+d", d)
end

--- "+5 | +3 | -1.4", coloured. `tight` joins them with single spaces,
--- for a cell that also carries "at 24" (the column is 120 px).
function Upgrade.Format(deltas, tight)
    if not deltas then return "" end
    local parts = {}
    for _, d in ipairs(deltas) do
        local c = d.delta > 0 and GREEN or (d.delta < 0 and RED or GREY)
        parts[#parts + 1] = c .. (d.delta == 0 and "0" or fmt(d.delta)) .. "|r"
    end
    return table.concat(parts, GREY .. (tight and " | |r" or "  |  |r"))
end

--- Several rolls of one item (random suffixes, listings at different
--- levels): each stat's lowest to highest change, "+2~+6 | -1~+3", in
--- the same colors - the lowest decides the color (SkullCandyEdit 11-08:
--- "show a range of the stats" instead of "varies"). One roll: as Format.
function Upgrade.FormatRange(list, tight)
    if type(list) ~= "table" or #list == 0 then return "" end
    if #list == 1 then return Upgrade.Format(list[1], tight) end
    local lo, hi, n = {}, {}, 0
    for _, deltas in ipairs(list) do
        for i, d in ipairs(deltas) do
            local v = tonumber(d.delta) or 0
            lo[i] = lo[i] and math.min(lo[i], v) or v
            hi[i] = hi[i] and math.max(hi[i], v) or v
            if i > n then n = i end
        end
    end
    local parts = {}
    for i = 1, n do
        local a, b = lo[i] or 0, hi[i] or 0
        local c = a > 0 and GREEN or (b < 0 and RED or GREY)
        local text = (math.abs(a - b) < 0.001) and (a == 0 and "0" or fmt(a)) or (fmt(a) .. "~" .. fmt(b))
        parts[#parts + 1] = c .. text .. "|r"
    end
    return table.concat(parts, GREY .. (tight and " | |r" or "  |  |r"))
end

--- The gains only, plain: "+9 Int +4 Sta" (at most `max`, default 2), or
--- nil when nothing goes up. For hover lines ("Upgrade for Brandy Mae
--- (+9 Int)").
function Upgrade.GainText(deltas, max)
    if type(deltas) ~= "table" then return nil end
    local parts = {}
    for _, d in ipairs(deltas) do
        if type(d) == "table" and (tonumber(d.delta) or 0) > 0.001 then
            parts[#parts + 1] = fmt(d.delta) .. (d.short and (" " .. d.short) or "")
            if #parts >= (max or 2) then break end
        end
    end
    if #parts == 0 then return nil end
    return table.concat(parts, " ")
end

--- Column heading, "Sta | Str | DPS/Arm". `active` (1-3) is the stat the
--- list is sorted by: lit like a hovered heading (the accent; white on
--- Blizzard's gold headings).
function Upgrade:Heading(active)
    local lit = A.ccRole(A.BLIZZ and "text" or "accent")
    local parts = {}
    for i, c in ipairs(self:Choices()) do
        parts[#parts + 1] = i == active and (lit .. c.short .. "|r") or c.short
    end
    return table.concat(parts, " | ")
end

function Upgrade:Forget() if CU then CU:Forget() end end

------------------------------------------------------- For another alt

-- Recipes: whether an alt can learn one isn't read yet, so never "no".
local RECIPE_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9

--- Can core compare for another character at all (core 2.0)?
function Upgrade.CanCompareAlts()
    return CU ~= nil and CU.CompareFor ~= nil and CU.CanWearFor ~= nil
        and F.Alts ~= nil and F.Alts.Profile ~= nil
end

--- The profile core compares with for `key` (F.Alts:Profile), or nil.
function Upgrade.ProfileFor(key)
    if not key or not Upgrade.CanCompareAlts() then return nil end
    local ok, p = pcall(F.Alts.Profile, F.Alts, key)
    return ok and p or nil
end

--- The three stats that character ranked (its own picks, else the
--- defaults with its class's main stat).
function Upgrade:ChoicesFor(profile)
    if not CU then return {} end
    if not profile then return self:Choices() end
    return CU:Choices(profile) or {}
end

--- How gear compares for another character. Returns nil when there is
--- nothing to show (not gear, or the columns are off), else a table:
---   pending = true           its info is still loading: ask again later
---   unknown = true           can't tell: the character's gear (or level)
---                            was never read
---   deltas                   one per stat, as Upgrade:Compare
---   wear = true | false | nil  can it wear it within its level window
---                            (nil: can't tell its skills yet)
---   why                      when wear is false: "level", "class",
---                            "armor", "weapon"
---   reqLevel, later          the level it needs, and how many levels
---                            above the character's own that is (0 = now)
---   better = true            the first stat that differs is a gain
---                            (core's rule, UP:VerdictFor), wearable or not
---   up = true                better and wearable: an upgrade
--- `force` compares even with the upgrade columns off (the Upgrades
--- filter while shopping for an alt still needs an answer).
function Upgrade:CompareAlt(link, profile, force, bare)
    if not link or not profile or not (force or A.Get("upgrade.enabled", true)) then return nil end
    if not (CU and CU.CompareFor and CU.CanWearFor) then return nil end
    -- Enchants count as for you (Upgrade:Compare): the listing's own
    -- unless `bare`, and the one on what that character wears.
    local ok, deltas, pending, why = pcall(CU.CompareFor, CU, Enchant.Bare(link), profile)
    if not ok then return nil end
    if pending then return { pending = true } end
    if not deltas then
        if why == "unknown" then return { unknown = true } end
        return nil
    end
    local wait
    if Enchant.Counts() then
        deltas, wait = Enchant.Adjust(deltas, (not bare) and link or nil, self:ChoicesFor(profile))
    end
    if wait or not deltas then return { pending = true } end
    local res = { deltas = deltas }
    -- Core's rule (UP:VerdictFor): the first stat that differs decides.
    for _, d in ipairs(deltas) do
        if d.delta > 0.001 then res.better = true break end
        if d.delta < -0.001 then break end
    end
    local okW, wear, reason, wearPending = pcall(CU.CanWearFor, link, profile, profile.window)
    if not okW then wear, reason = nil, "unknown" end
    if wearPending then return { pending = true } end
    -- Too high a level is checked first; plate for a mage would read
    -- "at 24". Ask again past the level: never wearable is "can't use".
    if wear == false and reason == "level" then
        local okL, ever, whyEver = pcall(CU.CanWearFor, link, profile, 1000)
        if okL and ever == false and whyEver ~= "level" then reason = whyEver end
    end
    local _, _, _, _, minLevel = F.API.GetItemInfo(link)
    res.reqLevel = tonumber(minLevel) or 0
    local level = tonumber(profile.level)
    if level then res.later = math.max(0, res.reqLevel - level) end
    if wear == true then
        res.wear = true
        res.up = res.better
    elseif wear == false then
        res.wear, res.why = false, reason
    elseif not level then
        -- No level read: nothing to go on.
        return { unknown = true }
    end
    return res
end

--- Is any item (gear or not) usable by that character? true, false (and
--- why), or nil when it can't be told. Gear counts within the character's
--- level window; anything else at its level now.
function Upgrade:UsableFor(link, profile, isEquipment)
    if not link or not profile or not (CU and CU.CanWearFor) then return nil end
    local name, _, _, _, _, _, _, _, _, _, _, classID = F.API.GetItemInfo(link)
    if not name then return nil, "pending" end
    if classID == RECIPE_CLASS then return nil end
    local ok, wear, why, pending = pcall(CU.CanWearFor, link, profile, isEquipment and profile.window or 0)
    if not ok or pending then return nil, pending and "pending" or nil end
    if wear == true then return true end
    if wear == false then return false, why end
    return nil
end

--- The cell text for a CompareAlt result: the stats, "at 24" in front of
--- gear for later, "at 24" alone past the level window, "can't use", "?".
function Upgrade.FormatAlt(res)
    if not res or res.pending then return "" end
    if res.unknown then return GREY .. "?|r" end
    if res.wear == false then
        if res.why == "level" and res.reqLevel and res.reqLevel > 0 then
            return GREY .. "at " .. res.reqLevel .. "|r"
        end
        return GREY .. "can't use|r"
    end
    if res.wear == nil then return GREY .. "?|r " .. Upgrade.Format(res.deltas, true) end
    if (res.later or 0) > 0 then return GREY .. "at " .. res.reqLevel .. "|r " .. Upgrade.Format(res.deltas, true) end
    return Upgrade.Format(res.deltas)
end

--- The heading while shopping for an alt: "UPGRADE (Brandy)", or the
--- stat sorted by, lit, with the name: "Sta (Brandy)".
function Upgrade:HeadingFor(profile, active, short)
    local label = short and short ~= "" and (" (" .. short .. ")") or ""
    if active then
        local c = self:ChoicesFor(profile)[active]
        if c then
            local lit = A.ccRole(A.BLIZZ and "text" or "accent")
            return lit .. c.short .. "|r" .. label
        end
    end
    return "UPGRADE" .. label
end
